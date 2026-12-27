import gleam/dict
import gleam/int
import gleam/list
import gleam/result
import gleam/set
import toylang/module
import toylang/parser
import toylang/std
import toylang/types

pub type CheckerError {
  AlreadyDefined(String, Int, Int)
  UnboundVariable(String, Int, Int)
  IsAFunction(String, Int, Int)
  IsAVariable(String, Int, Int)
  IncorrectArity(String, Int, Int)
  IncorrectArgType(String, Int, Int)
  ConflictingReturnType(String, Int, Int)
  RecursionNeedsReturnType(String, Int, Int)
  ConflictingParamName(String, Int, Int)
  InvalidBoolOperation(String)
  InvalidStringOperation(String)
  InvalidCaseExpression(String, Int, Int)
  ModuleNotFound(String, Int, Int)
  EntryModAsLib(String, Int, Int)
}

pub type Env =
  dict.Dict(String, types.ToyType)

pub type Functions =
  dict.Dict(String, #(List(parser.FunctionParam), types.Option(types.ToyType)))

pub type Modules =
  dict.Dict(module.ModuleId, module.Module)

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
    InvalidStringOperation(_) -> #(0, 0)
    InvalidCaseExpression(_, line, col) -> #(line, col)
    ConflictingReturnType(_, line, col) -> #(line, col)
    RecursionNeedsReturnType(_, line, col) -> #(line, col)
    ModuleNotFound(_, line, col) -> #(line, col)
    EntryModAsLib(_, line, col) -> #(line, col)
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
    InvalidCaseExpression(message, _, _) -> message
    ConflictingReturnType(message, _, _) -> message
    RecursionNeedsReturnType(message, _, _) -> message
    InvalidStringOperation(message) -> message
    ModuleNotFound(message, _, _) -> message
    EntryModAsLib(message, _, _) -> message
  }
}

pub fn work_type(
  op: parser.BinaryOp,
  left_type: types.ToyType,
  right_type: types.ToyType,
) -> Result(types.ToyType, CheckerError) {
  case op {
    parser.Div -> {
      case left_type, right_type {
        types.BoolType, _ | _, types.BoolType ->
          Error(InvalidBoolOperation("can't use a Bool in arithmetic"))
        types.StringType, _ | _, types.StringType ->
          Error(InvalidStringOperation("can't use a String in arithmetic"))
        _, _ -> Ok(types.FloatType)
      }
    }
    parser.Add -> {
      case left_type, right_type {
        types.BoolType, _ | _, types.BoolType ->
          Error(InvalidBoolOperation("can't use a Bool in arithmetic"))
        types.StringType, types.StringType -> Ok(types.StringType)
        types.StringType, _ | _, types.StringType ->
          Error(InvalidStringOperation(
            "can't concatenate a String with a non-String value",
          ))
        types.IntType, types.IntType -> Ok(types.IntType)
        _, _ -> Ok(types.FloatType)
      }
    }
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
        types.StringType, types.StringType ->
          Error(InvalidStringOperation(
            "String values can't be ordered; use == or !=",
          ))
        types.StringType, ot | ot, types.StringType ->
          Error(InvalidStringOperation(
            "can't compare " <> ot |> types.type_to_string <> " with String",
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
        types.StringType, types.StringType -> Ok(types.BoolType)
        types.StringType, ot | ot, types.StringType ->
          Error(InvalidStringOperation(
            "can't compare String with " <> ot |> types.type_to_string,
          ))
        _, _ -> Ok(types.BoolType)
      }
    }
    _ -> {
      case left_type, right_type {
        types.IntType, types.IntType -> Ok(types.IntType)
        types.BoolType, _ | _, types.BoolType ->
          Error(InvalidBoolOperation("can't use a Bool in arithmetic"))
        types.StringType, _ | _, types.StringType ->
          Error(InvalidStringOperation("can't use a String in arithmetic"))
        _, _ -> Ok(types.FloatType)
      }
    }
  }
}

fn check_pattern(
  pattern: parser.Pattern,
  og_type: types.ToyType,
  ints: set.Set(Int),
  strs: set.Set(String),
  catch_all: Bool,
  true_seen: Bool,
  false_seen: Bool,
  line: Int,
  col: Int,
) -> Result(
  #(set.Set(Int), set.Set(String), Bool, Bool, Bool, types.Option(String)),
  CheckerError,
) {
  case pattern {
    parser.StringPat(s) -> {
      case og_type != types.StringType {
        True ->
          Error(InvalidCaseExpression(
            "Expecting "
              <> og_type |> types.type_to_string
              <> " pattern, found String",
            line,
            col,
          ))
        False -> {
          case catch_all {
            True ->
              Error(InvalidCaseExpression("Unreachable case pattern", line, col))
            False -> {
              case strs |> set.contains(s) {
                True ->
                  Error(InvalidCaseExpression(
                    "Duplicate string pattern: " <> s,
                    line,
                    col,
                  ))
                False -> {
                  let strs = strs |> set.insert(s)
                  Ok(#(ints, strs, true_seen, false_seen, False, types.None))
                }
              }
            }
          }
        }
      }
    }
    parser.IntPat(v) -> {
      case og_type != types.IntType {
        True ->
          Error(InvalidCaseExpression(
            "Expecting "
              <> og_type |> types.type_to_string
              <> " pattern, found Int",
            line,
            col,
          ))
        False -> {
          case catch_all {
            True ->
              Error(InvalidCaseExpression("Unreachable case pattern", line, col))
            False -> {
              case ints |> set.contains(v) {
                True ->
                  Error(InvalidCaseExpression(
                    "Duplicate integer pattern: " <> int.to_string(v),
                    line,
                    col,
                  ))
                False -> {
                  let ints = ints |> set.insert(v)
                  Ok(#(ints, strs, true_seen, false_seen, False, types.None))
                }
              }
            }
          }
        }
      }
    }
    parser.BoolPat(b) -> {
      case og_type != types.BoolType {
        True ->
          Error(InvalidCaseExpression(
            "Expecting "
              <> og_type |> types.type_to_string
              <> " pattern, found Bool",
            line,
            col,
          ))
        False -> {
          case false_seen && true_seen {
            True ->
              Error(InvalidCaseExpression("Unreachable case pattern", line, col))
            False -> {
              case b {
                True -> {
                  case true_seen {
                    True ->
                      Error(InvalidCaseExpression(
                        "Duplicate pattern: True",
                        line,
                        col,
                      ))
                    False -> {
                      Ok(#(ints, strs, True, false_seen, False, types.None))
                    }
                  }
                }
                False -> {
                  case false_seen {
                    True ->
                      Error(InvalidCaseExpression(
                        "Duplicate pattern: False",
                        line,
                        col,
                      ))
                    False -> {
                      Ok(#(ints, strs, true_seen, True, False, types.None))
                    }
                  }
                }
              }
            }
          }
        }
      }
    }
    parser.WildPat -> Ok(#(ints, strs, True, True, True, types.None))
    parser.NamePat(n) -> Ok(#(ints, strs, True, True, True, types.Some(n)))
  }
}

fn check_case_clauses(
  clauses: List(parser.Clause),
  og_type: types.ToyType,
  catch_all: Bool,
  true_seen: Bool,
  false_seen: Bool,
  ints: set.Set(Int),
  strs: set.Set(String),
  result: types.Option(types.ToyType),
  env: Env,
  funcs: Functions,
  cur_mod: module.Module,
  modules: Modules,
  line: Int,
  col: Int,
) -> Result(types.Option(types.ToyType), CheckerError) {
  case clauses {
    [] -> {
      case catch_all, og_type == types.BoolType && true_seen && false_seen {
        True, _ -> Ok(result)
        _, True -> Ok(result)
        _, _ ->
          Error(InvalidCaseExpression(
            "Case expression is not exhaustive: please add a wildcard (`_`) or name pattern at the end",
            line,
            col,
          ))
      }
    }
    [first, ..rest] -> {
      use #(pints, pstrs, ptrue_seen, pfalse_seen, pcatch_all, p_varname) <- result.try(
        check_pattern(
          first.pattern,
          og_type,
          ints,
          strs,
          catch_all,
          true_seen,
          false_seen,
          line,
          col,
        ),
      )
      let arm_env = case p_varname {
        types.None -> env
        types.Some(s) -> env |> dict.insert(s, og_type)
      }
      use t <- result.try(check_block(
        first.body.lets,
        first.body.final,
        arm_env,
        funcs,
        cur_mod,
        modules,
      ))
      case result {
        types.None -> {
          let result = types.Some(t)
          check_case_clauses(
            rest,
            og_type,
            pcatch_all,
            ptrue_seen,
            pfalse_seen,
            pints,
            pstrs,
            result,
            env,
            funcs,
            cur_mod,
            modules,
            line,
            col,
          )
        }
        types.Some(s) -> {
          case s != t {
            True ->
              Error(InvalidCaseExpression(
                "Clauses have different result types, expecting "
                  <> s |> types.type_to_string
                  <> ", found "
                  <> t |> types.type_to_string,
                line,
                col,
              ))
            False ->
              check_case_clauses(
                rest,
                og_type,
                pcatch_all,
                ptrue_seen,
                pfalse_seen,
                pints,
                pstrs,
                result,
                env,
                funcs,
                cur_mod,
                modules,
                line,
                col,
              )
          }
        }
      }
    }
  }
}

pub fn check_expr(
  expr: parser.Expr,
  env: Env,
  funcs: Functions,
  cur_mod: module.Module,
  modules: Modules,
) -> Result(types.ToyType, CheckerError) {
  case expr {
    parser.IntLit(_) -> Ok(types.IntType)
    parser.FloatLit(_) -> Ok(types.FloatType)
    parser.BoolLit(_) -> Ok(types.BoolType)
    parser.StringLit(_) -> Ok(types.StringType)
    parser.Neg(e) -> {
      case e {
        parser.BoolLit(_) -> Error(InvalidBoolOperation("can't negate a Bool"))
        _ -> check_expr(e, env, funcs, cur_mod, modules)
      }
    }
    parser.BinOp(op, l, r) -> {
      use lt <- result.try(check_expr(l, env, funcs, cur_mod, modules))
      use rt <- result.try(check_expr(r, env, funcs, cur_mod, modules))
      use tp <- result.try(work_type(op, lt, rt))
      Ok(tp)
    }
    parser.Case(subject, clauses, l, r) -> {
      use st <- result.try(check_expr(subject, env, funcs, cur_mod, modules))
      use result <- result.try(check_case_clauses(
        clauses,
        st,
        False,
        False,
        False,
        set.new(),
        set.new(),
        types.None,
        env,
        funcs,
        cur_mod,
        modules,
        l,
        r,
      ))
      Ok(types.unsafe_unwrap_option(result))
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
    parser.QualifiedCall(alias, fn_name, args, line, col) -> {
      case cur_mod.imports |> dict.get(alias) {
        Ok(mod) -> {
          case modules |> dict.get(mod) {
            Ok(m) -> {
              case m.contents {
                module.EntryMod(_) ->
                  Error(EntryModAsLib(
                    "Attempting to use an entry module as library",
                    line,
                    col,
                  ))
                module.SourceMod(defs: fns, compiled: _) -> {
                  case fns |> dict.get(fn_name) {
                    Ok(#(param_types, _, return_type)) -> {
                      let name = alias <> "." <> fn_name
                      case list.length(args) == list.length(param_types) {
                        True -> {
                          let res =
                            args
                            |> list.zip(param_types)
                            |> list.try_each(fn(x) {
                              use t <- result.try(check_expr(
                                x.0,
                                env,
                                funcs,
                                cur_mod,
                                modules,
                              ))
                              case
                                t,
                                x.1.annotation |> parser.type_annotation_to_type
                              {
                                types.FloatType, types.IntType ->
                                  Error(IncorrectArgType(
                                    "Incorrect argument type for "
                                      <> x.1.name
                                      <> ": expected "
                                      <> x.1.annotation
                                    |> parser.type_annotation_to_string
                                      <> ", got "
                                      <> t |> types.type_to_string,
                                    line,
                                    col,
                                  ))
                                types.BoolType, types.BoolType -> Ok(Nil)
                                types.StringType, types.StringType -> Ok(Nil)
                                _, types.StringType ->
                                  Error(IncorrectArgType(
                                    "Incorrect argument type for "
                                      <> x.1.name
                                      <> ": expected "
                                      <> x.1.annotation
                                    |> parser.type_annotation_to_string
                                      <> ", got "
                                      <> t |> types.type_to_string,
                                    line,
                                    col,
                                  ))
                                _, types.BoolType ->
                                  Error(IncorrectArgType(
                                    "Incorrect argument type for "
                                      <> x.1.name
                                      <> ": expected "
                                      <> x.1.annotation
                                    |> parser.type_annotation_to_string
                                      <> ", got "
                                      <> t |> types.type_to_string,
                                    line,
                                    col,
                                  ))
                                _, _ -> Ok(Nil)
                              }
                            })
                          case res {
                            Ok(_) -> {
                              case return_type {
                                types.None ->
                                  Error(RecursionNeedsReturnType(
                                    "Function "
                                      <> name
                                      <> " calls itself, so it needs to be annotated with a return type (fn[...] -> Type)",
                                    line,
                                    col,
                                  ))
                                types.Some(tp) -> Ok(tp)
                              }
                            }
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
                    Error(_) ->
                      Error(UnboundVariable(
                        "Unbound function: " <> alias <> "." <> fn_name,
                        line,
                        col,
                      ))
                  }
                }
                module.StdMod(builtin) -> {
                  case builtin {
                    std.StdString(fns) -> {
                      case fns |> dict.get(fn_name) {
                        Ok(f) -> {
                          let #(param_types, return_type) = f.definition
                          let name = alias <> "." <> fn_name
                          case list.length(args) == list.length(param_types) {
                            True -> {
                              let res =
                                args
                                |> list.zip(param_types)
                                |> list.try_each(fn(x) {
                                  use t <- result.try(check_expr(
                                    x.0,
                                    env,
                                    funcs,
                                    cur_mod,
                                    modules,
                                  ))
                                  case
                                    t,
                                    x.1.annotation
                                    |> parser.type_annotation_to_type
                                  {
                                    types.FloatType, types.IntType ->
                                      Error(IncorrectArgType(
                                        "Incorrect argument type for "
                                          <> x.1.name
                                          <> ": expected "
                                          <> x.1.annotation
                                        |> parser.type_annotation_to_string
                                          <> ", got "
                                          <> t |> types.type_to_string,
                                        line,
                                        col,
                                      ))
                                    types.BoolType, types.BoolType -> Ok(Nil)
                                    types.StringType, types.StringType ->
                                      Ok(Nil)
                                    _, types.StringType ->
                                      Error(IncorrectArgType(
                                        "Incorrect argument type for "
                                          <> x.1.name
                                          <> ": expected "
                                          <> x.1.annotation
                                        |> parser.type_annotation_to_string
                                          <> ", got "
                                          <> t |> types.type_to_string,
                                        line,
                                        col,
                                      ))
                                    _, types.BoolType ->
                                      Error(IncorrectArgType(
                                        "Incorrect argument type for "
                                          <> x.1.name
                                          <> ": expected "
                                          <> x.1.annotation
                                        |> parser.type_annotation_to_string
                                          <> ", got "
                                          <> t |> types.type_to_string,
                                        line,
                                        col,
                                      ))
                                    _, _ -> Ok(Nil)
                                  }
                                })
                              case res {
                                Ok(_) -> {
                                  case return_type {
                                    types.None ->
                                      Error(RecursionNeedsReturnType(
                                        "Function "
                                          <> name
                                          <> " calls itself, so it needs to be annotated with a return type (fn[...] -> Type)",
                                        line,
                                        col,
                                      ))
                                    types.Some(tp) -> Ok(tp)
                                  }
                                }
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
                        Error(_) ->
                          Error(UnboundVariable(
                            "Unbound function: " <> alias <> "." <> fn_name,
                            line,
                            col,
                          ))
                      }
                    }
                  }
                }
              }
            }
            Error(_) ->
              Error(ModuleNotFound(
                "The module related to "
                  <> alias
                  <> " has not been found among the dependencies of the current program",
                line,
                col,
              ))
          }
        }
        Error(_) ->
          Error(ModuleNotFound(
            "Module "
              <> alias
              <> " is not currently imported or not aliased correctly",
            line,
            col,
          ))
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
                  use t <- result.try(check_expr(
                    x.0,
                    env,
                    funcs,
                    cur_mod,
                    modules,
                  ))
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
                    types.StringType, types.StringType -> Ok(Nil)
                    _, types.StringType ->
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
                Ok(_) -> {
                  case return_type {
                    types.None ->
                      Error(RecursionNeedsReturnType(
                        "Function "
                          <> name
                          <> " calls itself, so it needs to be annotated with a return type (fn[...] -> Type)",
                        line,
                        col,
                      ))
                    types.Some(tp) -> Ok(tp)
                  }
                }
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
  cur_mod: module.Module,
  modules: Modules,
) -> Result(types.ToyType, CheckerError) {
  case lets {
    [] -> check_expr(final, env, funcs, cur_mod, modules)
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
          use t <- result.try(check_expr(expr, env, funcs, cur_mod, modules))
          let env = dict.insert(env, name, t)
          check_block(rest, final, env, funcs, cur_mod, modules)
        }
      }
    }
  }
}

pub fn check_stmt(
  stmt: parser.Stmt,
  env: Env,
  funcs: Functions,
  cur_mod: module.Module,
  modules: Modules,
) -> Result(#(Env, Functions), CheckerError) {
  case stmt {
    parser.ExprStmt(e) -> {
      use _ <- result.try(check_expr(e, env, funcs, cur_mod, modules))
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
              use t <- result.try(check_expr(e, env, funcs, cur_mod, modules))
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
    parser.ImportDecl(_, _, _, _) -> Ok(#(env, funcs))
    parser.FuncDef(name, params, body, annotation, line, col) -> {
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
              let inner_funcs: Functions =
                funcs |> dict.insert(name, #(params, annotation))
              use return_type <- result.try(check_block(
                body.lets,
                body.final,
                inner_env,
                inner_funcs,
                cur_mod,
                modules,
              ))
              case
                types.is_some(annotation)
                && types.unsafe_unwrap_option(annotation) != return_type
              {
                True ->
                  Error(ConflictingReturnType(
                    "Function "
                      <> name
                      <> " is annotated as returning "
                      <> annotation
                    |> types.unsafe_unwrap_option
                    |> types.type_to_string
                      <> ", but is inferred as returning "
                      <> return_type |> types.type_to_string,
                    line,
                    col,
                  ))
                False -> {
                  let funcs =
                    dict.insert(funcs, name, #(params, types.Some(return_type)))
                  Ok(#(env, funcs))
                }
              }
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
  cur_mod: module.Module,
  modules: Modules,
) -> Result(Nil, CheckerError) {
  case stmts {
    [] -> Ok(Nil)
    [first, ..rest] -> {
      use #(env, funcs) <- result.try(check_stmt(
        first,
        env,
        funcs,
        cur_mod,
        modules,
      ))
      check_program(rest, env, funcs, cur_mod, modules)
    }
  }
}
