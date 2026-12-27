import gleam/bit_array
import gleam/dict
import gleam/float
import gleam/int
import gleam/list
import gleam/result
import gleam/string
import toylang/module
import toylang/parser
import toylang/std
import toylang/types

/// Variable Name -> (Temporary Name, Type)
pub type VarEnv =
  dict.Dict(String, #(String, types.ToyType))

pub type FuncEnv =
  dict.Dict(String, #(List(parser.FunctionParam), types.Option(types.ToyType)))

pub type Modules =
  dict.Dict(module.ModuleId, #(module.Module, Bool))

pub fn to_qbe_type(ct: types.ToyType) -> String {
  case ct {
    types.IntType -> "l"
    types.FloatType -> "d"
    types.BoolType -> "w"
    types.StringType -> "l"
  }
}

fn to_qbe_bool(b: Bool) -> String {
  case b {
    True -> "1"
    False -> "0"
  }
}

fn bit_array_to_qbe_bytes(
  arr: BitArray,
  qbe_bytes: List(String),
) -> List(String) {
  case arr {
    <<first, rest:bits>> -> {
      let qbe_bytes = qbe_bytes |> list.append(["b " <> int.to_string(first)])
      bit_array_to_qbe_bytes(rest, qbe_bytes)
    }
    _ -> qbe_bytes |> list.append(["b 0"])
  }
}

fn to_qbe_string(
  s: String,
  n: Int,
  data_n: Int,
) -> #(String, String, String, Int, Int) {
  let qbe_bytes = bit_array_to_qbe_bytes(s |> bit_array.from_string, [])
  let data_string =
    "data $string"
    <> int.to_string(data_n + 1)
    <> " = { "
    <> qbe_bytes |> string.join(", ")
    <> " }"
  let t = "%t" <> int.to_string(n + 2)
  let temp_assignment = t <> " =l copy $string" <> int.to_string(data_n + 1)
  #(data_string, t, temp_assignment, n + 2, data_n + 1)
}

pub type CompileError {
  CompileError(message: String)
}

pub fn work_type(
  op: parser.BinaryOp,
  left_type: types.ToyType,
  right_type: types.ToyType,
) -> Result(#(types.ToyType, types.ToyType), CompileError) {
  case op {
    parser.Div -> {
      case left_type, right_type {
        types.BoolType, _ | _, types.BoolType ->
          Error(CompileError("Cannot perform division with booleans"))
        types.StringType, _ | _, types.StringType ->
          Error(CompileError("Cannot perform division with strings"))
        _, _ -> Ok(#(types.FloatType, types.FloatType))
      }
    }
    parser.Add -> {
      case left_type, right_type {
        types.BoolType, _ | _, types.BoolType ->
          Error(CompileError("Cannot perform sum with booleans"))
        types.StringType, types.StringType ->
          Ok(#(types.StringType, types.StringType))
        types.StringType, _ | _, types.StringType ->
          Error(CompileError("Cannot concatenate strings with non-string type"))
        types.IntType, types.IntType -> Ok(#(types.IntType, types.IntType))
        _, _ -> Ok(#(types.FloatType, types.FloatType))
      }
    }
    parser.Gt | parser.GtEq | parser.Lt | parser.LtEq -> {
      case left_type, right_type {
        types.BoolType, _ | _, types.BoolType ->
          Error(CompileError("Cannot order booleans, use != or == instead"))
        types.StringType, _ | _, types.StringType ->
          Error(CompileError("Cannot order strings, use != or == instead"))
        types.IntType, types.IntType -> Ok(#(types.IntType, types.BoolType))
        _, _ -> Ok(#(types.FloatType, types.BoolType))
      }
    }
    parser.EqEq | parser.NotEq -> {
      case left_type, right_type {
        types.BoolType, types.BoolType -> Ok(#(types.BoolType, types.BoolType))
        types.BoolType, _ | _, types.BoolType ->
          Error(CompileError("Cannot compare booleans with non-boolean values"))
        types.StringType, types.StringType ->
          Ok(#(types.StringType, types.BoolType))
        types.StringType, _ | _, types.StringType ->
          Error(CompileError("Cannot compare strings with non-string values"))
        types.IntType, types.IntType -> Ok(#(types.IntType, types.BoolType))
        _, _ -> Ok(#(types.FloatType, types.BoolType))
      }
    }
    _ -> {
      case left_type, right_type {
        types.IntType, types.IntType -> Ok(#(types.IntType, types.IntType))
        types.BoolType, _ | _, types.BoolType ->
          Error(CompileError("Cannot perform arithmetic operations on booleans"))
        types.StringType, _ | _, types.StringType ->
          Error(CompileError(
            "Cannot perform arithmetic operations (except for concatenation) on strings",
          ))
        _, _ -> Ok(#(types.FloatType, types.FloatType))
      }
    }
  }
}

pub fn convert(
  t: String,
  from_type: types.ToyType,
  to_type: types.ToyType,
  n: Int,
  is_fn: Bool,
) -> #(List(String), String, Int) {
  case from_type, to_type {
    types.IntType, types.IntType -> #([], t, n)
    types.FloatType, types.FloatType -> #([], t, n)
    types.BoolType, types.BoolType -> #([], t, n)
    types.StringType, types.StringType -> #([], t, n)
    _, types.BoolType -> {
      case is_fn {
        True ->
          panic as "Attempting to use a numeric value as boolean argument in function call"
        False -> #([], t, n)
      }
    }
    types.BoolType, _ ->
      panic as "Attempting to convert a boolean to a non-boolean value"
    types.StringType, _ | _, types.StringType ->
      panic as "Attempting to convert a non-string type to string or viceversa"
    _, _ -> {
      let n1 = n + 1
      let r = "%t" <> int.to_string(n1)
      // Conversion can only happen one way (Int -> Float),
      // hence the default use of 'd' here
      let line = r <> " =d sltof " <> t
      #([line], r, n1)
    }
  }
}

pub fn get_comparison_instruction(
  op: parser.BinaryOp,
  wtype: types.ToyType,
) -> String {
  case op {
    parser.EqEq ->
      case wtype {
        types.IntType -> "ceql"
        types.BoolType -> "ceqw"
        types.FloatType -> "ceqd"
        types.StringType ->
          panic as "string comparison handled one level above in the call stack"
      }
    parser.NotEq ->
      case wtype {
        types.IntType -> "cnel"
        types.BoolType -> "cnew"
        types.FloatType -> "cned"
        types.StringType ->
          panic as "string comparison handled one level above in the call stack"
      }
    parser.Lt ->
      case wtype {
        types.IntType -> "csltl"
        types.BoolType -> panic as "Cannot compare two booleans with <"
        types.StringType -> panic as "Cannot compare two strings with <"
        types.FloatType -> "cltd"
      }
    parser.LtEq ->
      case wtype {
        types.IntType -> "cslel"
        types.BoolType -> panic as "Cannot compare two booleans with <="
        types.StringType -> panic as "Cannot compare two strings with <="
        types.FloatType -> "cled"
      }
    parser.Gt ->
      case wtype {
        types.IntType -> "csgtl"
        types.BoolType -> panic as "Cannot compare two booleans with >"
        types.StringType -> panic as "Cannot compare two strings with >"
        types.FloatType -> "cgtd"
      }
    parser.GtEq ->
      case wtype {
        types.IntType -> "csgel"
        types.BoolType -> panic as "Cannot compare two booleans with >="
        types.StringType -> panic as "Cannot compare two strings with >="
        types.FloatType -> "cged"
      }
    _ -> panic as "Should never reach this branch"
  }
}

pub fn emit_op(
  op: parser.BinaryOp,
  wtype: types.ToyType,
  result: String,
  n: Int,
  a: String,
  b: String,
) -> #(String, Int) {
  let q = to_qbe_type(wtype)
  case op {
    parser.Lt | parser.LtEq | parser.Gt | parser.GtEq -> {
      let instr = get_comparison_instruction(op, wtype)
      #(result <> " =w " <> instr <> " " <> a <> ", " <> b, n)
    }
    parser.EqEq -> {
      case wtype {
        types.StringType -> #(
          result
            <> " =w "
            <> " call $tl_string_eq(l "
            <> a
            <> ", l "
            <> b
            <> ")",
          n,
        )
        _ -> {
          let instr = get_comparison_instruction(op, wtype)
          #(result <> " =w " <> instr <> " " <> a <> ", " <> b, n)
        }
      }
    }
    parser.NotEq -> {
      case wtype {
        types.StringType -> {
          let eq_s =
            result
            <> " =w "
            <> " call $tl_string_eq(l "
            <> a
            <> ", l "
            <> b
            <> ")"
          let ne_s =
            "%t" <> int.to_string(n + 1) <> " =w xor " <> result <> ", 1"
          #(eq_s <> "\n" <> ne_s, n + 1)
        }
        _ -> {
          let instr = get_comparison_instruction(op, wtype)
          #(result <> " =w " <> instr <> " " <> a <> ", " <> b, n)
        }
      }
    }
    parser.Add -> {
      case wtype {
        types.FloatType | types.IntType -> #(
          result <> " =" <> q <> " add " <> a <> ", " <> b,
          n,
        )
        types.StringType -> #(
          result <> " =l call $tl_concat(l " <> a <> ", l " <> b <> ")",
          n,
        )
        types.BoolType -> panic as "Booleans are not allowed in sum expressions"
      }
    }
    parser.Mul -> {
      #(result <> " =" <> q <> " mul " <> a <> ", " <> b, n)
    }
    parser.Sub -> {
      #(result <> " =" <> q <> " sub " <> a <> ", " <> b, n)
    }
    parser.Div -> {
      #(result <> " =d call $tl_div(d " <> a <> ", d " <> b <> ")", n)
    }
    parser.FloorDiv -> {
      let floor_div_tp = case wtype {
        types.IntType -> "int"
        types.FloatType -> "float"
        types.BoolType ->
          panic as "Booleans are not allowed in floor division expressions"
        types.StringType ->
          panic as "Strings are not allowed in floor division expressions"
      }
      #(
        result
          <> " ="
          <> q
          <> " call $tl_floordiv_"
          <> floor_div_tp
          <> "("
          <> q
          <> " "
          <> a
          <> ", "
          <> q
          <> " "
          <> b
          <> ")",
        n,
      )
    }
    parser.Mod -> {
      let mod_tp = case wtype {
        types.IntType -> "int"
        types.FloatType -> "float"
        types.BoolType ->
          panic as "Booleans are not allowed in modulo expressions"
        types.StringType ->
          panic as "Strings are not allowed in modulo expressions"
      }
      #(
        result
          <> " ="
          <> q
          <> " call $tl_mod_"
          <> mod_tp
          <> "("
          <> q
          <> " "
          <> a
          <> ", "
          <> q
          <> " "
          <> b
          <> ")",
        n,
      )
    }
    parser.Pow -> {
      let pow_tp = case wtype {
        types.IntType -> "int"
        types.FloatType -> "float"
        types.BoolType ->
          panic as "Booleans are not allowed in power expressions"
        types.StringType ->
          panic as "Strings are not allowed in power expressions"
      }
      #(
        result
          <> " ="
          <> q
          <> " call $tl_pow_"
          <> pow_tp
          <> "("
          <> q
          <> " "
          <> a
          <> ", "
          <> q
          <> " "
          <> b
          <> ")",
        n,
      )
    }
  }
}

pub fn compile_fn_args(
  args: List(parser.Expr),
  n: Int,
  data_n: Int,
  lines: List(String),
  ret_types: List(types.ToyType),
  temps: List(String),
  data_lines: List(String),
  fn_lines: List(String),
  var_env: VarEnv,
  funcs_env: FuncEnv,
  cur_mod: module.Module,
  modules: Modules,
) -> Result(
  #(
    List(String),
    List(String),
    List(String),
    List(String),
    List(types.ToyType),
    Int,
    Int,
    Modules,
  ),
  CompileError,
) {
  case args {
    [] ->
      Ok(#(lines, temps, data_lines, fn_lines, ret_types, n, data_n, modules))
    [first, ..rest] -> {
      use
        #(
          comp_lines,
          comp_data_lines,
          comp_fn_lines,
          comp_temp,
          comp_type,
          comp_n,
          comp_data_n,
          comp_modules,
        )
      <- result.try(compile_expr(
        first,
        n,
        data_n,
        var_env,
        funcs_env,
        cur_mod,
        modules,
      ))
      let n = comp_n
      let lines = lines |> list.append(comp_lines)
      let temps = temps |> list.append([comp_temp])
      let ret_types = ret_types |> list.append([comp_type])
      let data_lines = data_lines |> list.append(comp_data_lines)
      let fn_lines = fn_lines |> list.append(comp_fn_lines)
      compile_fn_args(
        rest,
        n,
        comp_data_n,
        lines,
        ret_types,
        temps,
        data_lines,
        fn_lines,
        var_env,
        funcs_env,
        cur_mod,
        comp_modules,
      )
    }
  }
}

pub fn to_typed_fn_args(
  temps: List(String),
  temp_types: List(types.ToyType),
  params: List(parser.FunctionParam),
  n: Int,
  lines: List(String),
  typed_temps: List(String),
) -> Result(#(List(String), List(String), Int), CompileError) {
  case temps, temp_types, params {
    [], [], [] -> {
      Ok(#(lines, typed_temps, n))
    }
    [first_temp, ..rest_temps],
      [first_type, ..rest_types],
      [first_par, ..rest_pars]
    -> {
      let desired_type = first_par.annotation |> parser.type_annotation_to_type
      let #(conv_lines, conv_temp, conv_n) =
        convert(first_temp, first_type, desired_type, n, True)
      let typed_temps =
        typed_temps
        |> list.append([to_qbe_type(desired_type) <> " " <> conv_temp])
      let lines = lines |> list.append(conv_lines)
      let n = conv_n
      to_typed_fn_args(rest_temps, rest_types, rest_pars, n, lines, typed_temps)
    }
    _, _, _ ->
      Error(CompileError(
        "Provided function arguments are a different number from the required function parameters",
      ))
  }
}

pub fn compile_expr(
  expr: parser.Expr,
  n: Int,
  data_n: Int,
  var_env: VarEnv,
  funcs_env: FuncEnv,
  cur_mod: module.Module,
  modules: Modules,
) -> Result(
  #(
    List(String),
    List(String),
    List(String),
    String,
    types.ToyType,
    Int,
    Int,
    Modules,
  ),
  CompileError,
) {
  case expr {
    parser.Call(name, args, line, col) -> {
      case funcs_env |> dict.get(name) {
        Ok(#(params, ret_type_opt)) -> {
          // this should be guaranteed by the checker
          let assert types.Some(ret_type) = ret_type_opt
            as "Recursion in function requires type annotations"
          use
            #(
              comp_lines,
              comp_temps,
              comp_data_lines,
              comp_fn_lines,
              comp_ret_types,
              comp_n,
              comp_data_n,
              comp_modules,
            )
          <- result.try(compile_fn_args(
            args,
            n,
            data_n,
            [],
            [],
            [],
            [],
            [],
            var_env,
            funcs_env,
            cur_mod,
            modules,
          ))
          use #(conv_lines, typed_temps, new_n) <- result.try(
            to_typed_fn_args(comp_temps, comp_ret_types, params, comp_n, [], []),
          )
          let n_1 = new_n + 1
          let r = "%t" <> int.to_string(n_1)
          let typed_args =
            typed_temps
            |> string.join(", ")
          let line =
            r
            <> " ="
            <> to_qbe_type(ret_type)
            <> " call $f_"
            <> name
            <> "("
            <> typed_args
            <> ")"
          Ok(#(
            comp_lines |> list.append(conv_lines) |> list.append([line]),
            comp_data_lines,
            comp_fn_lines,
            r,
            ret_type,
            n_1,
            comp_data_n,
            comp_modules,
          ))
        }
        Error(_) ->
          Error(CompileError(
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
    parser.QualifiedCall(alias, fn_name, args, line, col) -> {
      case dict.get(cur_mod.imports, alias) {
        Ok(m) -> {
          case modules |> dict.get(m) {
            Ok(mod) -> {
              case mod.0.contents {
                module.EntryMod(_) ->
                  panic as "This branch should be guaranteed unreachable by the checker"
                module.SourceMod(defs, compiled) -> {
                  case defs |> dict.get(fn_name) {
                    Ok(#(params, _, ret_type_opt)) -> {
                      // this should be guaranteed by the checker
                      let assert types.Some(ret_type) = ret_type_opt
                        as "Recursion in function requires type annotations"
                      use
                        #(
                          comp_lines,
                          comp_temps,
                          comp_data_lines,
                          comp_fn_lines,
                          comp_ret_types,
                          comp_n,
                          comp_data_n,
                          comp_modules,
                        )
                      <- result.try(compile_fn_args(
                        args,
                        n,
                        data_n,
                        [],
                        [],
                        [],
                        [],
                        [],
                        var_env,
                        funcs_env,
                        cur_mod,
                        modules,
                      ))
                      use #(conv_lines, typed_temps, new_n) <- result.try(
                        to_typed_fn_args(
                          comp_temps,
                          comp_ret_types,
                          params,
                          comp_n,
                          [],
                          [],
                        ),
                      )
                      let n_1 = new_n + 1
                      let r = "%t" <> int.to_string(n_1)
                      let typed_args =
                        typed_temps
                        |> string.join(", ")
                      let module_digest =
                        module.get_module_digest(module.into_inner(m))
                      let line =
                        r
                        <> " ="
                        <> to_qbe_type(ret_type)
                        <> " call $f_"
                        <> module_digest
                        <> "_"
                        <> fn_name
                        <> "("
                        <> typed_args
                        <> ")"
                      case dict.get(comp_modules, m) {
                        Ok(current_mod) ->
                          case current_mod.1 {
                            True ->
                              Ok(#(
                                comp_lines
                                  |> list.append(conv_lines)
                                  |> list.append([line]),
                                comp_data_lines,
                                comp_fn_lines,
                                r,
                                ret_type,
                                n_1,
                                comp_data_n,
                                comp_modules,
                              ))
                            False -> {
                              let updated_modules =
                                comp_modules
                                |> dict.insert(m, #(current_mod.0, True))
                              Ok(#(
                                comp_lines
                                  |> list.append(conv_lines)
                                  |> list.append([line]),
                                comp_data_lines |> list.append(compiled.0),
                                comp_fn_lines |> list.append(compiled.1),
                                r,
                                ret_type,
                                n_1,
                                comp_data_n,
                                updated_modules,
                              ))
                            }
                          }
                        Error(_) ->
                          Error(CompileError(
                            "Module alias: "
                            <> alias
                            <> " does not have any exported members",
                          ))
                      }
                    }
                    Error(_) ->
                      Error(CompileError(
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
                        Error(_) ->
                          Error(CompileError(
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
                        Ok(f) -> {
                          let #(params, ret_type_opt) = f.definition
                          // this should be guaranteed by the checker
                          let assert types.Some(ret_type) = ret_type_opt
                            as "Recursion in function requires type annotations"
                          use
                            #(
                              comp_lines,
                              comp_temps,
                              comp_data_lines,
                              comp_fn_lines,
                              comp_ret_types,
                              comp_n,
                              comp_data_n,
                              comp_modules,
                            )
                          <- result.try(compile_fn_args(
                            args,
                            n,
                            data_n,
                            [],
                            [],
                            [],
                            [],
                            [],
                            var_env,
                            funcs_env,
                            cur_mod,
                            modules,
                          ))
                          use #(conv_lines, typed_temps, new_n) <- result.try(
                            to_typed_fn_args(
                              comp_temps,
                              comp_ret_types,
                              params,
                              comp_n,
                              [],
                              [],
                            ),
                          )
                          let n_1 = new_n + 1
                          let r = "%t" <> int.to_string(n_1)
                          let typed_args =
                            typed_temps
                            |> string.join(", ")
                          let line =
                            r
                            <> " ="
                            <> to_qbe_type(ret_type)
                            <> " call $"
                            <> f.compiled
                            <> "("
                            <> typed_args
                            <> ")"
                          Ok(#(
                            comp_lines
                              |> list.append(conv_lines)
                              |> list.append([line]),
                            comp_data_lines,
                            comp_fn_lines,
                            r,
                            ret_type,
                            n_1,
                            comp_data_n,
                            comp_modules,
                          ))
                        }
                      }
                    }
                  }
                }
              }
            }
            Error(_) ->
              Error(CompileError(
                "Module alias: "
                <> alias
                <> " does not have any exported members",
              ))
          }
        }
        Error(_) ->
          Error(CompileError(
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
    parser.Var(name, line, col) -> {
      case dict.get(var_env, name) {
        Ok(#(temp, tp)) -> {
          Ok(#([], [], [], temp, tp, n, data_n, modules))
        }
        Error(_) ->
          Error(CompileError(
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
    parser.IntLit(k) -> {
      let n1 = n + 1
      let t = "%t" <> int.to_string(n1)
      let lines = [t <> " =l copy " <> int.to_string(k)]
      Ok(#(lines, [], [], t, types.IntType, n1, data_n, modules))
    }
    parser.FloatLit(k) -> {
      let n1 = n + 1
      let t = "%t" <> int.to_string(n1)
      let lines = [t <> " =d copy d_" <> float.to_string(k)]
      Ok(#(lines, [], [], t, types.FloatType, n1, data_n, modules))
    }
    parser.BoolLit(k) -> {
      let n1 = n + 1
      let t = "%t" <> int.to_string(n1)
      let lines = [t <> " =w copy " <> to_qbe_bool(k)]
      Ok(#(lines, [], [], t, types.BoolType, n1, data_n, modules))
    }
    parser.StringLit(s) -> {
      let #(data_string, t, temp_line, new_n, new_data_n) =
        to_qbe_string(s, n, data_n)
      Ok(#(
        [temp_line],
        [data_string],
        [],
        t,
        types.StringType,
        new_n,
        new_data_n,
        modules,
      ))
    }
    parser.Neg(inner) -> {
      use #(lines, data_lines, fn_lines, t, ty, n1, data_n1, new_modules) <- result.try(
        compile_expr(inner, n, data_n, var_env, funcs_env, cur_mod, modules),
      )
      let n2 = n1 + 1
      let t1 = "%t" <> int.to_string(n2)
      let line = t1 <> " =" <> to_qbe_type(ty) <> " neg " <> t
      Ok(#(
        lines |> list.append([line]),
        data_lines,
        fn_lines,
        t1,
        ty,
        n2,
        data_n1,
        new_modules,
      ))
    }
    parser.BinOp(op, left, right) -> {
      use
        #(
          l_lines,
          l_data_lines,
          l_func_lines,
          lt,
          lty,
          n1,
          data_n1,
          left_modules,
        )
      <- result.try(compile_expr(
        left,
        n,
        data_n,
        var_env,
        funcs_env,
        cur_mod,
        modules,
      ))
      use
        #(
          r_lines,
          r_data_lines,
          r_func_lines,
          rt,
          rty,
          n2,
          data_n2,
          right_modules,
        )
      <- result.try(compile_expr(
        right,
        n1,
        data_n1,
        var_env,
        funcs_env,
        cur_mod,
        left_modules,
      ))
      use #(wt, res_t) <- result.try(work_type(op, lty, rty))
      let #(l_conv, lt2, n3) = convert(lt, lty, wt, n2, False)
      let #(r_conv, rt2, n4) = convert(rt, rty, wt, n3, False)
      let n5 = n4 + 1
      let r = "%t" <> int.to_string(n5)
      let #(op_line, n6) = emit_op(op, wt, r, n5, lt2, rt2)
      let lines =
        l_lines
        |> list.append(r_lines)
        |> list.append(l_conv)
        |> list.append(r_conv)
        |> list.append([op_line])
      let new_r = case n5 != n6 {
        True -> "%t" <> int.to_string(n6)
        False -> r
      }
      Ok(#(
        lines,
        l_data_lines |> list.append(r_data_lines),
        l_func_lines |> list.append(r_func_lines),
        new_r,
        res_t,
        n6,
        data_n2,
        right_modules,
      ))
    }
    parser.Case(subject, clauses, _, _) ->
      compile_case(
        subject,
        clauses,
        var_env,
        funcs_env,
        n,
        data_n,
        cur_mod,
        modules,
      )
  }
}

fn compile_clauses(
  clauses: List(parser.Clause),
  lines: List(String),
  data_lines: List(String),
  function_lines: List(String),
  phi_pairs: List(#(String, String, types.ToyType)),
  env: VarEnv,
  funcs: FuncEnv,
  cur_mod: module.Module,
  modules: Modules,
  s: String,
  s_type: types.ToyType,
  k: Int,
  i: Int,
  n: Int,
  data_n: Int,
) -> Result(
  #(
    List(String),
    List(String),
    List(String),
    List(#(String, String, types.ToyType)),
    Int,
    Int,
    Modules,
  ),
  CompileError,
) {
  case clauses {
    [] -> Error(CompileError("No clauses associated with case expression"))
    [first, ..rest] -> {
      let is_last = rest |> list.is_empty
      case is_last {
        True -> {
          let env_arm = case first.pattern {
            parser.WildPat -> env
            parser.NamePat(n) -> {
              env |> dict.insert(n, #(s, s_type))
            }
            parser.BoolPat(_) -> env
            _ ->
              panic as "Checker should ensure that this branch is never reached"
          }
          use
            #(
              arm_lines,
              arm_data_lines,
              arm_fn_lines,
              new_n,
              new_data_n,
              a_s,
              a_types,
              arm_modules,
            )
          <- result.try(compile_block(
            first.body.lets,
            first.body.final,
            n,
            data_n,
            [],
            [],
            [],
            [],
            [],
            env_arm,
            funcs,
            cur_mod,
            modules,
          ))
          let lines = lines |> list.append(arm_lines)
          let lines =
            lines
            |> list.append([
              "jmp @case" <> int.to_string(k) <> "_done" <> int.to_string(i),
              "@case" <> int.to_string(k) <> "_done" <> int.to_string(i),
              "jmp @case" <> int.to_string(k) <> "_end",
            ])
          let assert Ok(a) = a_s |> list.last
          let assert Ok(a_type) = a_types |> list.last
          let phi_pairs =
            phi_pairs
            |> list.append([
              #(
                "@case" <> int.to_string(k) <> "_done" <> int.to_string(i),
                a,
                a_type,
              ),
            ])
          let data_lines = data_lines |> list.append(arm_data_lines)
          Ok(#(
            lines,
            data_lines,
            function_lines |> list.append(arm_fn_lines),
            phi_pairs,
            new_n,
            new_data_n,
            arm_modules,
          ))
        }
        False -> {
          let arm = "@case" <> int.to_string(k) <> "_arm" <> int.to_string(i)
          let next = "@case" <> int.to_string(k) <> "_next" <> int.to_string(i)
          let #(c, yes, no, n, new_data_n, new_lines, new_data_lines) = case
            first.pattern
          {
            parser.IntPat(v) -> {
              let n1 = n + 1
              let c = "%t" <> int.to_string(n1)
              #(
                c,
                arm,
                next,
                n1,
                data_n,
                lines
                  |> list.append([
                    c <> " =w ceql " <> s <> ", " <> int.to_string(v),
                  ]),
                [],
              )
            }
            parser.StringPat(j) -> {
              let #(data_string, t, line, n1, data_n1) =
                to_qbe_string(j, n, data_n)
              let n2 = n1 + 1
              let c = "%t" <> int.to_string(n2)
              #(
                c,
                arm,
                next,
                n2,
                data_n1,
                lines
                  |> list.append([
                    line,
                    c <> " =w call $tl_string_eq(l " <> s <> ", l " <> t <> ")",
                  ]),
                [data_string],
              )
            }
            parser.BoolPat(True) -> {
              #(s, arm, next, n, data_n, lines, [])
            }
            parser.BoolPat(False) -> {
              #(s, next, arm, n, data_n, lines, [])
            }
            _ ->
              panic as "The checker should ensure that this branch is never reached for a non-last clause"
          }
          let lines =
            new_lines
            |> list.append(["jnz " <> c <> ", " <> yes <> ", " <> no, arm])
          let data_lines = data_lines |> list.append(new_data_lines)
          use
            #(
              arm_lines,
              arm_data_lines,
              arm_fn_lines,
              new_n,
              new_data_n1,
              a_s,
              a_types,
              arm_modules,
            )
          <- result.try(compile_block(
            first.body.lets,
            first.body.final,
            n,
            new_data_n,
            [],
            [],
            [],
            [],
            [],
            env,
            funcs,
            cur_mod,
            modules,
          ))
          let lines = lines |> list.append(arm_lines)
          let lines =
            lines
            |> list.append([
              "jmp @case" <> int.to_string(k) <> "_done" <> int.to_string(i),
              "@case" <> int.to_string(k) <> "_done" <> int.to_string(i),
              "jmp @case" <> int.to_string(k) <> "_end",
              "@case" <> int.to_string(k) <> "_next" <> int.to_string(i),
            ])
          let assert Ok(a) = a_s |> list.last
          let assert Ok(a_type) = a_types |> list.last
          let phi_pairs =
            phi_pairs
            |> list.append([
              #(
                "@case" <> int.to_string(k) <> "_done" <> int.to_string(i),
                a,
                a_type,
              ),
            ])
          compile_clauses(
            rest,
            lines,
            data_lines |> list.append(arm_data_lines),
            function_lines |> list.append(arm_fn_lines),
            phi_pairs,
            env,
            funcs,
            cur_mod,
            arm_modules,
            s,
            s_type,
            k,
            i + 1,
            new_n,
            new_data_n1,
          )
        }
      }
    }
  }
}

fn compile_case(
  subject: parser.Expr,
  clauses: List(parser.Clause),
  env: VarEnv,
  funcs: FuncEnv,
  n: Int,
  data_n: Int,
  cur_mod: module.Module,
  modules: Modules,
) -> Result(
  #(
    List(String),
    List(String),
    List(String),
    String,
    types.ToyType,
    Int,
    Int,
    Modules,
  ),
  CompileError,
) {
  use #(lines, data_lines, fn_lines, s, s_type, n, new_data_n, subject_modules) <- result.try(
    compile_expr(subject, n, data_n, env, funcs, cur_mod, modules),
  )
  let k = n + 1
  let n = k
  use
    #(
      more_lines,
      new_data_lines,
      new_function_lines,
      phi_pairs,
      n,
      newer_data_n,
      new_modules,
    )
  <- result.try(compile_clauses(
    clauses,
    [],
    [],
    [],
    [],
    env,
    funcs,
    cur_mod,
    subject_modules,
    s,
    s_type,
    k,
    1,
    n,
    new_data_n,
  ))
  let assert Ok(a_type) = phi_pairs |> list.map(fn(x) { x.2 }) |> list.first
  let lines = lines |> list.append(more_lines)
  let n = n + 1
  let r = "%t" <> int.to_string(n)
  let labelled_temps =
    phi_pairs |> list.map(fn(x) { x.0 <> " " <> x.1 }) |> string.join(", ")
  let lines =
    lines
    |> list.append([
      "@case" <> int.to_string(k) <> "_end",
      r <> " =" <> to_qbe_type(a_type) <> " phi " <> labelled_temps,
    ])
  let data_lines = data_lines |> list.append(new_data_lines)
  Ok(#(
    lines,
    data_lines,
    fn_lines |> list.append(new_function_lines),
    r,
    a_type,
    n,
    newer_data_n,
    new_modules,
  ))
}

pub fn compile_program_to_lines(
  exprs: List(parser.Stmt),
  lines: List(String),
  function_lines: List(String),
  data_lines: List(String),
  n: Int,
  data_n: Int,
  var_env: VarEnv,
  func_env: FuncEnv,
  cur_mod: module.Module,
  modules: Modules,
) -> Result(#(List(String), List(String), List(String), Modules), CompileError) {
  case exprs {
    [] -> {
      Ok(#(
        lines |> list.append(["ret 0", "}", "\n"]),
        function_lines,
        data_lines,
        modules,
      ))
    }
    [first, ..rest] -> {
      case first {
        parser.ExprStmt(e) -> {
          use
            #(expr_lines, dt_lines, fn_lines, t, ty, n1, data_n1, new_modules)
          <- result.try(compile_expr(
            e,
            n,
            data_n,
            var_env,
            func_env,
            cur_mod,
            modules,
          ))
          let print_tp = case ty {
            types.IntType -> "int"
            types.FloatType -> "float"
            types.BoolType -> "bool"
            types.StringType -> "string"
          }
          let print_line =
            "call $tl_print_"
            <> print_tp
            <> "("
            <> to_qbe_type(ty)
            <> " "
            <> t
            <> ")"
          let lines =
            lines |> list.append(expr_lines) |> list.append([print_line])
          let function_lines = function_lines |> list.append(fn_lines)
          compile_program_to_lines(
            rest,
            lines,
            function_lines,
            data_lines |> list.append(dt_lines),
            n1,
            data_n1,
            var_env,
            func_env,
            cur_mod,
            new_modules,
          )
        }
        parser.ImportDecl(_, _, _, _) -> {
          compile_program_to_lines(
            rest,
            lines,
            function_lines,
            data_lines,
            n,
            data_n,
            var_env,
            func_env,
            cur_mod,
            modules,
          )
        }
        parser.Let(name, e, _, _) -> {
          // no print line for variable declarations
          use
            #(expr_lines, dt_lines, fn_lines, t, ty, n1, data_n1, new_modules)
          <- result.try(compile_expr(
            e,
            n,
            data_n,
            var_env,
            func_env,
            cur_mod,
            modules,
          ))
          let lines = lines |> list.append(expr_lines)
          let function_lines = function_lines |> list.append(fn_lines)
          let var_env = dict.insert(var_env, name, #(t, ty))
          compile_program_to_lines(
            rest,
            lines,
            function_lines,
            data_lines |> list.append(dt_lines),
            n1,
            data_n1,
            var_env,
            func_env,
            cur_mod,
            new_modules,
          )
        }
        parser.FuncDef(name, params, body, annotation, _, _) -> {
          let inner_funcs = func_env |> dict.insert(name, #(params, annotation))
          use
            #(
              func_lines,
              new_data_lines,
              other_fn_lines,
              ret_type,
              data_n1,
              new_modules,
            )
          <- result.try(compile_func(
            name,
            params,
            body,
            inner_funcs,
            data_n,
            cur_mod,
            modules,
          ))
          let function_lines =
            function_lines
            |> list.append(func_lines)
            |> list.append(other_fn_lines)
          let func_env =
            dict.insert(func_env, name, #(params, types.Some(ret_type)))
          compile_program_to_lines(
            rest,
            lines,
            function_lines,
            data_lines |> list.append(new_data_lines),
            n,
            data_n1,
            var_env,
            func_env,
            cur_mod,
            new_modules,
          )
        }
      }
    }
  }
}

pub fn compile_block(
  lets: List(parser.Stmt),
  final: parser.Expr,
  n: Int,
  data_n: Int,
  temps: List(String),
  lines: List(String),
  data_lines: List(String),
  function_lines: List(String),
  ret_types: List(types.ToyType),
  env: VarEnv,
  funcs: FuncEnv,
  cur_mod: module.Module,
  modules: Modules,
) -> Result(
  #(
    List(String),
    List(String),
    List(String),
    Int,
    Int,
    List(String),
    List(types.ToyType),
    Modules,
  ),
  CompileError,
) {
  case lets {
    [] -> {
      use
        #(
          final_lines,
          final_data_lines,
          final_func_lines,
          final_temp,
          final_ret_type,
          final_n,
          final_data_n,
          final_modules,
        )
      <- result.try(compile_expr(final, n, data_n, env, funcs, cur_mod, modules))
      let lines = lines |> list.append(final_lines)
      let temps = temps |> list.append([final_temp])
      let ret_types = ret_types |> list.append([final_ret_type])
      let data_lines = data_lines |> list.append(final_data_lines)
      let func_lines = function_lines |> list.append(final_func_lines)
      Ok(#(
        lines,
        data_lines,
        func_lines,
        final_n,
        final_data_n,
        temps,
        ret_types,
        final_modules,
      ))
    }
    [first, ..rest] -> {
      let assert parser.Let(name, expr, _, _) = first
      use
        #(
          new_lines,
          new_data_lines,
          new_func_lines,
          new_temp,
          new_ret_type,
          new_n,
          new_data_n,
          new_modules,
        )
      <- result.try(compile_expr(expr, n, data_n, env, funcs, cur_mod, modules))
      let env = dict.insert(env, name, #(new_temp, new_ret_type))
      let lines = lines |> list.append(new_lines)
      let ret_types = ret_types |> list.append([new_ret_type])
      let temps = temps |> list.append([new_temp])
      let data_lines = data_lines |> list.append(new_data_lines)
      let func_lines = function_lines |> list.append(new_func_lines)
      compile_block(
        rest,
        final,
        new_n,
        new_data_n,
        temps,
        lines,
        data_lines,
        func_lines,
        ret_types,
        env,
        funcs,
        cur_mod,
        new_modules,
      )
    }
  }
}

pub fn compile_func(
  name: String,
  params: List(parser.FunctionParam),
  body: parser.FunctionBody,
  funcs: FuncEnv,
  data_n: Int,
  cur_mod: module.Module,
  modules: Modules,
) -> Result(
  #(List(String), List(String), List(String), types.ToyType, Int, Modules),
  CompileError,
) {
  let env: VarEnv =
    dict.from_list(
      params
      |> list.map(fn(x) {
        #(
          x.name,
          #("%p_" <> x.name, x.annotation |> parser.type_annotation_to_type),
        )
      }),
    )
  let n = 0
  use
    #(
      all_lines,
      all_data_lines,
      all_fn_lines,
      _,
      new_data_n,
      all_temps,
      all_ret_types,
      new_modules,
    )
  <- result.try(compile_block(
    body.lets,
    body.final,
    n,
    data_n,
    [],
    [],
    [],
    [],
    [],
    env,
    funcs,
    cur_mod,
    modules,
  ))
  let assert Ok(final_type) = all_ret_types |> list.last
  let assert Ok(final_temp) = all_temps |> list.last
  let header =
    "function "
    <> to_qbe_type(final_type)
    <> " $f_"
    <> name
    <> "("
    <> params
    |> list.map(fn(x) {
      to_qbe_type(x.annotation |> parser.type_annotation_to_type)
      <> " %p_"
      <> x.name
    })
    |> string.join(", ")
    <> ")"
    <> "{"
  let lines =
    [header, "@start", ..all_lines] |> list.append(["ret " <> final_temp, "}"])
  Ok(#(lines, all_data_lines, all_fn_lines, final_type, new_data_n, new_modules))
}

pub fn compile_program(
  stmts: List(parser.Stmt),
  cur_mod: module.Module,
  modules: Modules,
) -> Result(String, CompileError) {
  let var_env: VarEnv = dict.new()
  let func_env: FuncEnv = dict.new()
  use #(lines, functions, data_lines, _) <- result.try(compile_program_to_lines(
    stmts,
    ["export function w $main() {", "@start"],
    [],
    [],
    0,
    0,
    var_env,
    func_env,
    cur_mod,
    modules,
  ))
  Ok(
    data_lines
    |> list.append(["", ..functions])
    |> list.append(["", ..lines])
    |> string.join("\n"),
  )
}
