import gleam/bool
import gleam/dict
import gleam/float
import gleam/int
import gleam/list
import gleam/order
import gleam/result
import toylang/module
import toylang/parser
import toylang/std
import toylang/types

/// Value of a ToyLang expression,
/// determined at runtime
pub type RunValue {
  IntValue(Int)
  FloatValue(Float)
  BoolValue(Bool)
  StringValue(String)
}

pub type Env =
  dict.Dict(String, RunValue)

pub type Functions =
  dict.Dict(String, #(List(parser.FunctionParam), parser.FunctionBody))

pub type Modules =
  dict.Dict(module.ModuleId, module.Module)

pub type EvalError {
  EvalError(message: String)
}

pub fn to_type(val: RunValue) -> types.ToyType {
  case val {
    IntValue(_) -> types.IntType
    FloatValue(_) -> types.FloatType
    BoolValue(_) -> types.BoolType
    StringValue(_) -> types.StringType
  }
}

pub fn to_string(val: RunValue) -> String {
  case val {
    IntValue(v) -> int.to_string(v)
    FloatValue(f) -> float.to_string(f)
    BoolValue(b) -> bool.to_string(b)
    StringValue(s) -> s
  }
}

pub fn to_std_value(val: RunValue) -> std.StdValue {
  case val {
    IntValue(v) -> std.NumInt(v)
    FloatValue(v) -> std.NumFloat(v)
    BoolValue(v) -> std.Boolean(v)
    StringValue(v) -> std.Str(v)
  }
}

pub fn from_std_value(val: std.StdValue) -> RunValue {
  case val {
    std.NumInt(v) -> IntValue(v)
    std.NumFloat(v) -> FloatValue(v)
    std.Boolean(v) -> BoolValue(v)
    std.Str(v) -> StringValue(v)
  }
}

fn to_float(val: RunValue) -> Float {
  case val {
    IntValue(v) -> int.to_float(v)
    FloatValue(f) -> f
    BoolValue(_) -> panic as "Should never reach conversion from bool to float"
    StringValue(_) ->
      panic as "Should never reach conversion from string to float"
  }
}

fn cast_to_float(val: RunValue) -> RunValue {
  case val {
    IntValue(v) -> FloatValue(int.to_float(v))
    BoolValue(_) -> panic as "Should never reach casting bool to float"
    StringValue(_) -> panic as "Should never reach casting string to float"
    _ -> val
  }
}

fn arithmetic(
  l: RunValue,
  r: RunValue,
  int_fn: fn(Int, Int) -> Result(Int, EvalError),
  float_fn: fn(Float, Float) -> Result(Float, EvalError),
  str_fn: fn(String, String) -> Result(String, EvalError),
) -> Result(RunValue, EvalError) {
  case l, r {
    IntValue(a), IntValue(b) -> {
      use num <- result.try(int_fn(a, b))
      Ok(IntValue(num))
    }
    BoolValue(_), _ | _, BoolValue(_) ->
      panic as "Should never reach code that uses boolean values for arithmetic"
    StringValue(k), StringValue(j) -> {
      use s <- result.try(str_fn(k, j))
      Ok(StringValue(s))
    }
    StringValue(_), _ | _, StringValue(_) ->
      panic as "Should never reach code that uses string values for arithmetic beyond concatenation"
    _, _ -> {
      let fl = to_float(l)
      let fr = to_float(r)
      use num <- result.try(float_fn(fl, fr))
      Ok(FloatValue(num))
    }
  }
}

fn comparison(
  l: RunValue,
  r: RunValue,
  int_fn: fn(Int, Int) -> Result(Bool, EvalError),
  float_fn: fn(Float, Float) -> Result(Bool, EvalError),
  bool_fn: fn(Bool, Bool) -> Result(Bool, EvalError),
  str_fn: fn(String, String) -> Result(Bool, EvalError),
) -> Result(RunValue, EvalError) {
  case l, r {
    IntValue(a), IntValue(b) -> {
      use c <- result.try(int_fn(a, b))
      Ok(BoolValue(c))
    }
    BoolValue(a), BoolValue(b) -> {
      use b <- result.try(bool_fn(a, b))
      Ok(BoolValue(b))
    }
    BoolValue(_), _ | _, BoolValue(_) ->
      Error(EvalError("Cannot compare a boolean to a non-boolean value"))
    StringValue(a), StringValue(b) -> {
      use b <- result.try(str_fn(a, b))
      Ok(BoolValue(b))
    }
    StringValue(_), _ | _, StringValue(_) ->
      Error(EvalError("Cannot compare a string to a non-string value"))
    _, _ -> {
      let fl = to_float(l)
      let fr = to_float(r)
      use b <- result.try(float_fn(fl, fr))
      Ok(BoolValue(b))
    }
  }
}

// assumes exp >= 0
fn integer_power(base: Int, exp: Int) -> Int {
  case exp == 0 {
    True -> 1
    False -> base * integer_power(base, exp - 1)
  }
}

pub fn apply(
  op: parser.BinaryOp,
  left: RunValue,
  right: RunValue,
) -> Result(RunValue, EvalError) {
  case op {
    parser.EqEq ->
      comparison(
        left,
        right,
        fn(a, b) { Ok(a == b) },
        fn(a, b) { Ok(float.compare(a, b) == order.Eq) },
        fn(a, b) { Ok(a == b) },
        fn(a, b) { Ok(a == b) },
      )
    parser.NotEq ->
      comparison(
        left,
        right,
        fn(a, b) { Ok(a != b) },
        fn(a, b) { Ok(float.compare(a, b) != order.Eq) },
        fn(a, b) { Ok(a != b) },
        fn(a, b) { Ok(a != b) },
      )
    parser.GtEq ->
      comparison(
        left,
        right,
        fn(a, b) { Ok(a >= b) },
        fn(a, b) {
          let comp = float.compare(a, b)
          Ok(comp == order.Eq || comp == order.Gt)
        },
        fn(_, _) { Error(EvalError("Cannot compare two booleans with >=")) },
        fn(_, _) { Error(EvalError("Cannot compare two strings with >=")) },
      )
    parser.LtEq ->
      comparison(
        left,
        right,
        fn(a, b) { Ok(a <= b) },
        fn(a, b) {
          let comp = float.compare(a, b)
          Ok(comp == order.Eq || comp == order.Lt)
        },
        fn(_, _) { Error(EvalError("Cannot compare two booleans with <=")) },
        fn(_, _) { Error(EvalError("Cannot compare two strings with <=")) },
      )
    parser.Lt ->
      comparison(
        left,
        right,
        fn(a, b) { Ok(a < b) },
        fn(a, b) {
          let comp = float.compare(a, b)
          Ok(comp == order.Lt)
        },
        fn(_, _) { Error(EvalError("Cannot compare two booleans with <")) },
        fn(_, _) { Error(EvalError("Cannot compare two strings with <")) },
      )
    parser.Gt ->
      comparison(
        left,
        right,
        fn(a, b) { Ok(a > b) },
        fn(a, b) {
          let comp = float.compare(a, b)
          Ok(comp == order.Gt)
        },
        fn(_, _) { Error(EvalError("Cannot compare two booleans with >")) },
        fn(_, _) { Error(EvalError("Cannot compare two strings with >")) },
      )
    parser.Add ->
      arithmetic(
        left,
        right,
        fn(a, b) { Ok(a + b) },
        fn(a, b) { Ok(float.add(a, b)) },
        fn(a, b) { Ok(a <> b) },
      )
    parser.Sub ->
      arithmetic(
        left,
        right,
        fn(a, b) { Ok(a - b) },
        fn(a, b) { Ok(float.subtract(a, b)) },
        fn(_, _) { Error(EvalError("Cannot perform subtractions on strings")) },
      )
    parser.Mul ->
      arithmetic(
        left,
        right,
        fn(a, b) { Ok(a * b) },
        fn(a, b) { Ok(float.multiply(a, b)) },
        fn(_, _) {
          Error(EvalError("Cannot perform multiplications on strings"))
        },
      )
    parser.Div ->
      arithmetic(
        cast_to_float(left),
        cast_to_float(right),
        fn(a, b) {
          int.divide(a, b)
          |> result.replace_error(EvalError("Division by zero error"))
        },
        fn(a, b) {
          float.divide(a, b)
          |> result.replace_error(EvalError("Division by zero error"))
        },
        fn(_, _) { Error(EvalError("Cannot perform divisions on strings")) },
      )
    parser.FloorDiv ->
      arithmetic(
        left,
        right,
        fn(a, b) {
          int.floor_divide(a, b)
          |> result.replace_error(EvalError("Floor division by zero error"))
        },
        fn(a, b) {
          use res <- result.try(
            float.divide(a, b)
            |> result.replace_error(EvalError("Floor division by zero error")),
          )
          Ok(float.floor(res))
        },
        fn(_, _) {
          Error(EvalError("Cannot perform floor divisions on strings"))
        },
      )
    parser.Mod ->
      arithmetic(
        left,
        right,
        fn(a, b) {
          int.modulo(a, b)
          |> result.replace_error(EvalError("Modulo by zero error"))
        },
        fn(a, b) {
          float.modulo(a, b)
          |> result.replace_error(EvalError("Modulo by zero error"))
        },
        fn(_, _) { Error(EvalError("Cannot perform modulo on strings")) },
      )
    parser.Pow -> {
      case left, right {
        IntValue(base), IntValue(exp) -> {
          case exp >= 0 {
            True -> Ok(IntValue(integer_power(base, exp)))
            False -> {
              use res <- result.try(
                float.power(int.to_float(base), int.to_float(exp))
                |> result.replace_error(EvalError(
                  "Attempted to use negative exponent with base 0",
                )),
              )
              Ok(FloatValue(res))
            }
          }
        }
        _, _ -> {
          let fl = to_float(left)
          let fr = to_float(right)
          use res <- result.try(
            float.power(fl, fr)
            |> result.replace_error(EvalError(
              "Attempted to use negative exponent with base 0",
            )),
          )
          Ok(FloatValue(res))
        }
      }
    }
  }
}

pub fn match_clause_and_return_value(
  clauses: List(parser.Clause),
  value: RunValue,
  env: Env,
  funcs: Functions,
  cur_mod: module.Module,
  modules: Modules,
) -> Result(RunValue, EvalError) {
  case clauses {
    [] ->
      Error(EvalError("No clause matches with the value of the case expression"))
    [first, ..rest] -> {
      case first.pattern {
        parser.StringPat(s) -> {
          case StringValue(s) == value {
            True -> {
              use val <- result.try(eval_block(
                first.body.lets,
                first.body.final,
                env,
                funcs,
                cur_mod,
                modules,
              ))
              Ok(val)
            }
            False ->
              match_clause_and_return_value(
                rest,
                value,
                env,
                funcs,
                cur_mod,
                modules,
              )
          }
        }
        parser.IntPat(p) -> {
          case IntValue(p) == value {
            True -> {
              use val <- result.try(eval_block(
                first.body.lets,
                first.body.final,
                env,
                funcs,
                cur_mod,
                modules,
              ))
              Ok(val)
            }
            False ->
              match_clause_and_return_value(
                rest,
                value,
                env,
                funcs,
                cur_mod,
                modules,
              )
          }
        }
        parser.BoolPat(p) -> {
          case BoolValue(p) == value {
            True -> {
              use val <- result.try(eval_block(
                first.body.lets,
                first.body.final,
                env,
                funcs,
                cur_mod,
                modules,
              ))
              Ok(val)
            }
            False ->
              match_clause_and_return_value(
                rest,
                value,
                env,
                funcs,
                cur_mod,
                modules,
              )
          }
        }
        parser.WildPat -> {
          use val <- result.try(eval_block(
            first.body.lets,
            first.body.final,
            env,
            funcs,
            cur_mod,
            modules,
          ))
          Ok(val)
        }
        parser.NamePat(n) -> {
          let arm_env = env |> dict.insert(n, value)
          use val <- result.try(eval_block(
            first.body.lets,
            first.body.final,
            arm_env,
            funcs,
            cur_mod,
            modules,
          ))
          Ok(val)
        }
      }
    }
  }
}

pub fn eval(
  expr: parser.Expr,
  env: Env,
  funcs: Functions,
  cur_mod: module.Module,
  modules: Modules,
) -> Result(RunValue, EvalError) {
  case expr {
    parser.Var(name, line, col) -> {
      case dict.get(env, name) {
        Ok(v) -> Ok(v)
        Error(_) ->
          Error(EvalError(
            "Undefined variable "
            <> name
            <> " at line "
            <> int.to_string(line)
            <> " (col "
            <> int.to_string(col)
            <> ")",
          ))
      }
    }
    parser.IntLit(i) -> Ok(IntValue(i))
    parser.FloatLit(f) -> Ok(FloatValue(f))
    parser.BoolLit(b) -> Ok(BoolValue(b))
    parser.StringLit(s) -> Ok(StringValue(s))
    parser.Neg(inner) -> {
      use v <- result.try(eval(inner, env, funcs, cur_mod, modules))
      case v {
        IntValue(n) -> Ok(IntValue(-n))
        FloatValue(f) -> Ok(FloatValue(float.negate(f)))
        BoolValue(_) ->
          Error(EvalError("The result of a negation should never be a boolean"))
        StringValue(_) ->
          Error(EvalError("The result of a negation should never be a string"))
      }
    }
    parser.BinOp(op, left, right) -> {
      use l <- result.try(eval(left, env, funcs, cur_mod, modules))
      use r <- result.try(eval(right, env, funcs, cur_mod, modules))
      apply(op, l, r)
    }
    parser.Case(subject, clauses, _, _) -> {
      use sval <- result.try(eval(subject, env, funcs, cur_mod, modules))
      use val <- result.try(match_clause_and_return_value(
        clauses,
        sval,
        env,
        funcs,
        cur_mod,
        modules,
      ))
      Ok(val)
    }
    parser.QualifiedCall(alias, fn_name, args, line, col) -> {
      case cur_mod.imports |> dict.get(alias) {
        Ok(mod) -> {
          case modules |> dict.get(mod) {
            Ok(d) -> {
              case d.contents {
                module.EntryMod(_) ->
                  panic as "This code path should be guaranteed unreachable by the checker"
                module.SourceMod(defs: fns, compiled: _) -> {
                  case fns |> dict.get(fn_name) {
                    Ok(#(params, fn_body, _)) -> {
                      use evaluated <- result.try(
                        args
                        |> list.try_map(fn(x) {
                          eval(x, env, funcs, cur_mod, modules)
                        }),
                      )
                      use converted <- result.try(
                        evaluated
                        |> list.zip(params)
                        |> list.try_map(fn(x) {
                          case
                            x.0 |> to_type,
                            x.1.annotation |> parser.type_annotation_to_type
                          {
                            types.IntType, types.FloatType ->
                              Ok(cast_to_float(x.0))
                            types.BoolType, types.BoolType -> Ok(x.0)
                            types.BoolType, _ | _, types.BoolType ->
                              Error(EvalError(
                                "Expected "
                                <> x.1.name
                                <> " to be a Bool, found "
                                <> x.0 |> to_type |> types.type_to_string,
                              ))
                            _, _ -> Ok(x.0)
                          }
                        }),
                      )
                      let inner_env: Env =
                        dict.from_list(
                          converted
                          |> list.zip(params)
                          |> list.map(fn(x) { #(x.1.name, x.0) }),
                        )
                      let module_funcs =
                        fns
                        |> dict.map_values(fn(_, def) {
                          let #(params, body, _) = def
                          #(params, body)
                        })
                      eval_block(
                        fn_body.lets,
                        fn_body.final,
                        inner_env,
                        module_funcs,
                        d,
                        modules,
                      )
                    }
                    Error(_) ->
                      Error(EvalError(
                        "Undefined function "
                        <> alias
                        <> "."
                        <> fn_name
                        <> " at line "
                        <> int.to_string(line)
                        <> " (col "
                        <> int.to_string(col)
                        <> ")",
                      ))
                  }
                }
                module.StdMod(builtin) -> {
                  case builtin {
                    std.StdString(fns) -> {
                      case fns |> dict.get(fn_name) {
                        Ok(f) -> {
                          let #(params, _) = f.definition
                          let fun = f.interpreted
                          use evaluated <- result.try(
                            args
                            |> list.try_map(fn(x) {
                              eval(x, env, funcs, cur_mod, modules)
                            }),
                          )
                          use converted <- result.try(
                            evaluated
                            |> list.zip(params)
                            |> list.try_map(fn(x) {
                              case
                                x.0 |> to_type,
                                x.1.annotation |> parser.type_annotation_to_type
                              {
                                types.IntType, types.FloatType ->
                                  Ok(cast_to_float(x.0))
                                types.BoolType, types.BoolType -> Ok(x.0)
                                types.BoolType, _ | _, types.BoolType ->
                                  Error(EvalError(
                                    "Expected "
                                    <> x.1.name
                                    <> " to be a Bool, found "
                                    <> x.0 |> to_type |> types.type_to_string,
                                  ))
                                _, _ -> Ok(x.0)
                              }
                            }),
                          )
                          use res <- result.try(
                            fun(converted |> list.map(to_std_value))
                            |> result.map_error(fn(x) {
                              EvalError(message: x.message)
                            }),
                          )
                          Ok(res |> from_std_value)
                        }
                        Error(_) ->
                          Error(EvalError(
                            "Undefined function "
                            <> alias
                            <> "."
                            <> fn_name
                            <> " at line "
                            <> int.to_string(line)
                            <> " (col "
                            <> int.to_string(col)
                            <> ")",
                          ))
                      }
                    }
                  }
                }
              }
            }
            Error(_) ->
              Error(EvalError(
                "Module alias: "
                <> alias
                <> " does not have any exported members",
              ))
          }
        }
        Error(_) -> Error(EvalError("Unknown module alias: " <> alias))
      }
    }
    parser.Call(name, args, line, col) -> {
      case dict.get(funcs, name) {
        Ok(#(params, fn_body)) -> {
          use evaluated <- result.try(
            args
            |> list.try_map(fn(x) { eval(x, env, funcs, cur_mod, modules) }),
          )
          use converted <- result.try(
            evaluated
            |> list.zip(params)
            |> list.try_map(fn(x) {
              case
                x.0 |> to_type,
                x.1.annotation |> parser.type_annotation_to_type
              {
                types.IntType, types.FloatType -> Ok(cast_to_float(x.0))
                types.BoolType, types.BoolType -> Ok(x.0)
                types.BoolType, _ | _, types.BoolType ->
                  Error(EvalError(
                    "Expected "
                    <> x.1.name
                    <> " to be a Bool, found "
                    <> x.0 |> to_type |> types.type_to_string,
                  ))
                _, _ -> Ok(x.0)
              }
            }),
          )
          let inner_env: Env =
            dict.from_list(
              converted
              |> list.zip(params)
              |> list.map(fn(x) { #(x.1.name, x.0) }),
            )
          eval_block(
            fn_body.lets,
            fn_body.final,
            inner_env,
            funcs,
            cur_mod,
            modules,
          )
        }
        Error(_) ->
          Error(EvalError(
            "Undefined function "
            <> name
            <> " at line "
            <> int.to_string(line)
            <> " (col "
            <> int.to_string(col)
            <> ")",
          ))
      }
    }
  }
}

fn eval_block(
  lets: List(parser.Stmt),
  final: parser.Expr,
  env: Env,
  funcs: Functions,
  cur_mod: module.Module,
  modules: Modules,
) -> Result(RunValue, EvalError) {
  case lets {
    [] -> eval(final, env, funcs, cur_mod, modules)
    [first, ..rest] -> {
      let assert parser.Let(name, expr, _, _) = first
      use v <- result.try(eval(expr, env, funcs, cur_mod, modules))
      let env = dict.insert(env, name, v)
      eval_block(rest, final, env, funcs, cur_mod, modules)
    }
  }
}

pub fn eval_program(
  exprs: List(parser.Stmt),
  env: Env,
  funcs: Functions,
  cur_mod: module.Module,
  modules: Modules,
  values: List(RunValue),
) -> Result(List(RunValue), EvalError) {
  case exprs {
    [] -> Ok(list.reverse(values))
    [first, ..rest] -> {
      case first {
        parser.ExprStmt(e) -> {
          use val <- result.try(eval(e, env, funcs, cur_mod, modules))
          let values = [val, ..values]
          eval_program(rest, env, funcs, cur_mod, modules, values)
        }
        parser.Let(name, e, _, _) -> {
          use val <- result.try(eval(e, env, funcs, cur_mod, modules))
          let env = dict.insert(env, name, val)
          eval_program(rest, env, funcs, cur_mod, modules, values)
        }
        parser.FuncDef(name, params, body, _, _, _) -> {
          let funcs = dict.insert(funcs, name, #(params, body))
          eval_program(rest, env, funcs, cur_mod, modules, values)
        }
        parser.ImportDecl(_, _, _, _) -> {
          eval_program(rest, env, funcs, cur_mod, modules, values)
        }
      }
    }
  }
}
