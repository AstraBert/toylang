import gleam/dict
import gleam/int
import gleam/list
import gleam/result
import toylang/parser
import toylang/types

pub type CheckerError {
  AlreadyDefined(String, Int, Int)
  UnboundVariable(String, Int, Int)
  IsAFunction(String, Int, Int)
  IsAVariable(String, Int, Int)
  IncorrectArity(String, Int, Int)
  IncorrectArgType(String, Int, Int)
  ConflictingParamName(String, Int, Int)
  InvalidBoolOperation(String)
}

pub type Env =
  dict.Dict(String, types.ToyType)

pub type Functions =
  dict.Dict(String, #(List(parser.FunctionParam), types.ToyType))

pub fn get_error_position(error: CheckerError) -> #(Int, Int) {
  case error {
    AlreadyDefined(_, line, col) -> #(line, col)
    UnboundVariable(_, line, col) -> #(line, col)
    IsAVariable(_, line, col) -> #(line, col)
    IsAFunction(_, line, col) -> #(line, col)
    ConflictingParamName(_, line, col) -> #(line, col)
    IncorrectArity(_, line, col) -> #(line, col)
    IncorrectArgType(_, line, col) -> #(line, col)
    InvalidBoolOperation(_) -> #(0, 0)
  }
}

pub fn get_error_message(error: CheckerError) -> String {
  case error {
    AlreadyDefined(message, _, _) -> message
    UnboundVariable(message, _, _) -> message
    IsAVariable(message, _, _) -> message
    IsAFunction(message, _, _) -> message
    ConflictingParamName(message, _, _) -> message
    IncorrectArity(message, _, _) -> message
    IncorrectArgType(message, _, _) -> message
    InvalidBoolOperation(message) -> message
  }
}

pub fn work_type(
  op: parser.BinaryOp,
  left_type: types.ToyType,
  right_type: types.ToyType,
) -> Result(types.ToyType, CheckerError) {
  case op {
    parser.Div -> Ok(types.FloatType)
    parser.Gt | parser.GtEq | parser.Lt | parser.LtEq -> {
      case left_type, right_type {
        types.BoolType, types.BoolType ->
          Error(InvalidBoolOperation(
            "Bool values can't be ordered; use == or !=",
          ))
        types.BoolType, ot | ot, types.BoolType ->
          Error(InvalidBoolOperation(
            "can't compare " <> ot |> types.type_to_string <> " with Bool",
          ))
        _, _ -> Ok(types.BoolType)
      }
    }
    parser.EqEq | parser.NotEq -> {
      case left_type, right_type {
        types.BoolType, types.BoolType -> Ok(types.BoolType)
        types.BoolType, ot | ot, types.BoolType ->
          Error(InvalidBoolOperation(
            "can't compare Bool with " <> ot |> types.type_to_string,
          ))
        _, _ -> Ok(types.BoolType)
      }
    }
    _ -> {
      case left_type, right_type {
        types.IntType, types.IntType -> Ok(types.IntType)
        types.BoolType, _ | _, types.BoolType ->
          Error(InvalidBoolOperation("can't use a Bool in arithmetic"))
        _, _ -> Ok(types.FloatType)
      }
    }
  }
}

pub fn check_expr(
  expr: parser.Expr,
  env: Env,
  funcs: Functions,
) -> Result(types.ToyType, CheckerError) {
  case expr {
    parser.IntLit(_) -> Ok(types.IntType)
    parser.FloatLit(_) -> Ok(types.FloatType)
    parser.BoolLit(_) -> Ok(types.BoolType)
    parser.Neg(e) -> {
      case e {
        parser.BoolLit(_) -> Error(InvalidBoolOperation("can't negate a Bool"))
        _ -> check_expr(e, env, funcs)
      }
    }
    parser.BinOp(op, l, r) -> {
      use lt <- result.try(check_expr(l, env, funcs))
      use rt <- result.try(check_expr(r, env, funcs))
      use tp <- result.try(work_type(op, lt, rt))
      Ok(tp)
    }
    parser.Var(name, line, col) -> {
      case dict.get(env, name) {
        Ok(t) -> Ok(t)
        Error(_) -> {
          case dict.get(funcs, name) {
            Ok(_) ->
              Error(IsAFunction(
                name <> " is a function, it cannot be used without being called",
                line,
                col,
              ))
            Error(_) ->
              Error(UnboundVariable("Unbound variable " <> name, line, col))
          }
        }
      }
    }
    parser.Call(name, args, line, col) -> {
      case dict.get(funcs, name) {
        Ok(#(param_types, return_type)) -> {
          case list.length(args) == list.length(param_types) {
            True -> {
              let res =
                args
                |> list.zip(param_types)
                |> list.try_each(fn(x) {
                  use t <- result.try(check_expr(x.0, env, funcs))
                  case t, x.1.annotation |> parser.type_annotation_to_type {
                    types.FloatType, types.IntType ->
                      Error(IncorrectArgType(
                        "Incorrect argument type for "
                          <> x.1.name
                          <> ": expected "
                          <> x.1.annotation |> parser.type_annotation_to_string
                          <> ", got "
                          <> t |> types.type_to_string,
                        line,
                        col,
                      ))
                    types.BoolType, types.BoolType -> Ok(Nil)
                    _, types.BoolType ->
                      Error(IncorrectArgType(
                        "Incorrect argument type for "
                          <> x.1.name
                          <> ": expected "
                          <> x.1.annotation |> parser.type_annotation_to_string
                          <> ", got "
                          <> t |> types.type_to_string,
                        line,
                        col,
                      ))
                    _, _ -> Ok(Nil)
                  }
                })
              case res {
                Ok(_) -> Ok(return_type)
                Error(e) -> Error(e)
              }
            }
            False ->
              Error(IncorrectArity(
                "Incorrect arity when calling "
                  <> name
                  <> ": expected "
                  <> int.to_string(list.length(param_types))
                  <> " arguments, got "
                  <> int.to_string(list.length(args)),
                line,
                col,
              ))
          }
        }
        Error(_) -> {
          case dict.get(env, name) {
            Ok(_) ->
              Error(IsAVariable(
                name <> " is a variable, it cannot be called",
                line,
                col,
              ))
            Error(_) ->
              Error(UnboundVariable("Unbound function: " <> name, line, col))
          }
        }
      }
    }
  }
}

pub fn check_block(
  lets: List(parser.Stmt),
  final: parser.Expr,
  env: Env,
  funcs: Functions,
) -> Result(types.ToyType, CheckerError) {
  case lets {
    [] -> check_expr(final, env, funcs)
    [first, ..rest] -> {
      let assert parser.Let(name, expr, line, col) = first
        as "Function body can only contain variable declarations, not function definitions"
      case result.is_ok(dict.get(env, name)) {
        True ->
          Error(AlreadyDefined(
            "Variable " <> name <> " has already been defined",
            line,
            col,
          ))
        False -> {
          use t <- result.try(check_expr(expr, env, funcs))
          let env = dict.insert(env, name, t)
          check_block(rest, final, env, funcs)
        }
      }
    }
  }
}

pub fn check_stmt(
  stmt: parser.Stmt,
  env: Env,
  funcs: Functions,
) -> Result(#(Env, Functions), CheckerError) {
  case stmt {
    parser.ExprStmt(e) -> {
      use _ <- result.try(check_expr(e, env, funcs))
      Ok(#(env, funcs))
    }
    parser.Let(name, e, line, col) -> {
      case dict.get(env, name) {
        Ok(_) ->
          Error(AlreadyDefined(
            "Variable "
              <> name
              <> " has already been defined (variables are immutable, re-assignment is illegal)",
            line,
            col,
          ))
        Error(_) -> {
          case dict.get(funcs, name) {
            Error(_) -> {
              use t <- result.try(check_expr(e, env, funcs))
              let env = env |> dict.insert(name, t)
              Ok(#(env, funcs))
            }
            Ok(_) ->
              Error(AlreadyDefined(
                "Variable "
                  <> name
                  <> " has already been defined as a function (variables are immutable, re-assignment is illegal)",
                line,
                col,
              ))
          }
        }
      }
    }
    parser.FuncDef(name, params, body, line, col) -> {
      case
        result.is_ok(dict.get(funcs, name)) || result.is_ok(dict.get(env, name))
      {
        True ->
          Error(AlreadyDefined(
            "Function " <> name <> " has already been defined",
            line,
            col,
          ))
        False -> {
          case
            params
            |> list.combination_pairs
            |> list.any(fn(x) { x.0.name == x.1.name })
          {
            True ->
              Error(ConflictingParamName(
                "Function " <> name <> " contains parameters with the same name",
                line,
                col,
              ))
            False -> {
              let inner_env: Env =
                dict.from_list(
                  params
                  |> list.map(fn(x) {
                    #(x.name, x.annotation |> parser.type_annotation_to_type)
                  }),
                )
              let inner_funcs: Functions = funcs
              use return_type <- result.try(check_block(
                body.lets,
                body.final,
                inner_env,
                inner_funcs,
              ))
              let funcs = dict.insert(funcs, name, #(params, return_type))
              Ok(#(env, funcs))
            }
          }
        }
      }
    }
  }
}

pub fn check_program(
  stmts: List(parser.Stmt),
  env: Env,
  funcs: Functions,
) -> Result(Nil, CheckerError) {
  case stmts {
    [] -> Ok(Nil)
    [first, ..rest] -> {
      use #(env, funcs) <- result.try(check_stmt(first, env, funcs))
      check_program(rest, env, funcs)
    }
  }
}
