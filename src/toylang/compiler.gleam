import gleam/dict
import gleam/float
import gleam/int
import gleam/list
import gleam/result
import gleam/string
import toylang/parser
import toylang/types

/// Variable Name -> (Temporary Name, Type)
pub type VarEnv =
  dict.Dict(String, #(String, types.ToyType))

pub type FuncEnv =
  dict.Dict(String, #(List(parser.FunctionParam), types.Option(types.ToyType)))

pub fn to_qbe_type(ct: types.ToyType) -> String {
  case ct {
    types.IntType -> "l"
    types.FloatType -> "d"
    types.BoolType -> "w"
  }
}

fn to_qbe_bool(b: Bool) -> String {
  case b {
    True -> "1"
    False -> "0"
  }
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
    parser.Div -> Ok(#(types.FloatType, types.FloatType))
    parser.Gt | parser.GtEq | parser.Lt | parser.LtEq -> {
      case left_type, right_type {
        types.BoolType, _ | _, types.BoolType ->
          Error(CompileError("Cannot order booleans, use != or == instead"))
        types.IntType, types.IntType -> Ok(#(types.IntType, types.BoolType))
        _, _ -> Ok(#(types.FloatType, types.BoolType))
      }
    }
    parser.EqEq | parser.NotEq -> {
      case left_type, right_type {
        types.BoolType, types.BoolType -> Ok(#(types.BoolType, types.BoolType))
        types.BoolType, _ | _, types.BoolType ->
          Error(CompileError("Cannot compare booleans with numeric values"))
        types.IntType, types.IntType -> Ok(#(types.IntType, types.BoolType))
        _, _ -> Ok(#(types.FloatType, types.BoolType))
      }
    }
    _ -> {
      case left_type, right_type {
        types.IntType, types.IntType -> Ok(#(types.IntType, types.IntType))
        types.BoolType, _ | _, types.BoolType ->
          Error(CompileError("Cannot perform arithmetic operations on booleans"))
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
    _, types.BoolType -> {
      case is_fn {
        True ->
          panic as "Attempting to use a numeric value as boolean argument in function call"
        False -> #([], t, n)
      }
    }
    types.BoolType, _ ->
      panic as "Attempting to use a boolean as numeric argument in function call"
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
      }
    parser.NotEq ->
      case wtype {
        types.IntType -> "cnel"
        types.BoolType -> "cnew"
        types.FloatType -> "cned"
      }
    parser.Lt ->
      case wtype {
        types.IntType -> "csltl"
        types.BoolType -> panic as "Cannot compare two booleans with <"
        types.FloatType -> "cltd"
      }
    parser.LtEq ->
      case wtype {
        types.IntType -> "cslel"
        types.BoolType -> panic as "Cannot compare two booleans with <="
        types.FloatType -> "cled"
      }
    parser.Gt ->
      case wtype {
        types.IntType -> "csgtl"
        types.BoolType -> panic as "Cannot compare two booleans with >"
        types.FloatType -> "cgtd"
      }
    parser.GtEq ->
      case wtype {
        types.IntType -> "csgel"
        types.BoolType -> panic as "Cannot compare two booleans with >="
        types.FloatType -> "cged"
      }
    _ -> panic as "Should never reach this branch"
  }
}

pub fn emit_op(
  op: parser.BinaryOp,
  wtype: types.ToyType,
  result: String,
  a: String,
  b: String,
) -> String {
  let q = to_qbe_type(wtype)
  case op {
    parser.EqEq
    | parser.NotEq
    | parser.Lt
    | parser.LtEq
    | parser.Gt
    | parser.GtEq -> {
      let instr = get_comparison_instruction(op, wtype)
      result <> " =w " <> instr <> " " <> a <> ", " <> b
    }
    parser.Add -> {
      result <> " =" <> q <> " add " <> a <> ", " <> b
    }
    parser.Mul -> {
      result <> " =" <> q <> " mul " <> a <> ", " <> b
    }
    parser.Sub -> {
      result <> " =" <> q <> " sub " <> a <> ", " <> b
    }
    parser.Div -> {
      result <> " =d call $tl_div(d " <> a <> ", d " <> b <> ")"
    }
    parser.FloorDiv -> {
      let floor_div_tp = case wtype {
        types.IntType -> "int"
        types.FloatType -> "float"
        types.BoolType ->
          panic as "Booleans are not allowed in floor division expressions"
      }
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
      <> ")"
    }
    parser.Mod -> {
      let mod_tp = case wtype {
        types.IntType -> "int"
        types.FloatType -> "float"
        types.BoolType ->
          panic as "Booleans are not allowed in modulo expressions"
      }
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
      <> ")"
    }
    parser.Pow -> {
      let pow_tp = case wtype {
        types.IntType -> "int"
        types.FloatType -> "float"
        types.BoolType ->
          panic as "Booleans are not allowed in power expressions"
      }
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
      <> ")"
    }
  }
}

pub fn compile_fn_args(
  args: List(parser.Expr),
  n: Int,
  lines: List(String),
  ret_types: List(types.ToyType),
  temps: List(String),
  var_env: VarEnv,
  funcs_env: FuncEnv,
) -> Result(
  #(List(String), List(String), List(types.ToyType), Int),
  CompileError,
) {
  case args {
    [] -> Ok(#(lines, temps, ret_types, n))
    [first, ..rest] -> {
      use #(comp_lines, comp_temp, comp_type, comp_n) <- result.try(
        compile_expr(first, n, var_env, funcs_env),
      )
      let n = comp_n
      let lines = lines |> list.append(comp_lines)
      let temps = temps |> list.append([comp_temp])
      let ret_types = ret_types |> list.append([comp_type])
      compile_fn_args(rest, n, lines, ret_types, temps, var_env, funcs_env)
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
  var_env: VarEnv,
  funcs_env: FuncEnv,
) -> Result(#(List(String), String, types.ToyType, Int), CompileError) {
  case expr {
    parser.Call(name, args, line, col) -> {
      case funcs_env |> dict.get(name) {
        Ok(#(params, ret_type_opt)) -> {
          // this should be guaranteed by the checker
          let assert types.Some(ret_type) = ret_type_opt
            as "Recursion in function requires type annotations"
          use #(comp_lines, comp_temps, comp_ret_types, comp_n) <- result.try(
            compile_fn_args(args, n, [], [], [], var_env, funcs_env),
          )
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
            r,
            ret_type,
            n_1,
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
    parser.Var(name, line, col) -> {
      case dict.get(var_env, name) {
        Ok(#(temp, tp)) -> {
          Ok(#([], temp, tp, n))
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
      Ok(#(lines, t, types.IntType, n1))
    }
    parser.FloatLit(k) -> {
      let n1 = n + 1
      let t = "%t" <> int.to_string(n1)
      let lines = [t <> " =d copy d_" <> float.to_string(k)]
      Ok(#(lines, t, types.FloatType, n1))
    }
    parser.BoolLit(k) -> {
      let n1 = n + 1
      let t = "%t" <> int.to_string(n1)
      let lines = [t <> " =w copy " <> to_qbe_bool(k)]
      Ok(#(lines, t, types.BoolType, n1))
    }
    parser.Neg(inner) -> {
      use #(lines, t, ty, n1) <- result.try(compile_expr(
        inner,
        n,
        var_env,
        funcs_env,
      ))
      let n2 = n1 + 1
      let t1 = "%t" <> int.to_string(n2)
      let line = t1 <> " =" <> to_qbe_type(ty) <> " neg " <> t
      Ok(#(lines |> list.append([line]), t1, ty, n2))
    }
    parser.BinOp(op, left, right) -> {
      use #(l_lines, lt, lty, n1) <- result.try(compile_expr(
        left,
        n,
        var_env,
        funcs_env,
      ))
      use #(r_lines, rt, rty, n2) <- result.try(compile_expr(
        right,
        n1,
        var_env,
        funcs_env,
      ))
      use #(wt, res_t) <- result.try(work_type(op, lty, rty))
      let #(l_conv, lt2, n3) = convert(lt, lty, wt, n2, False)
      let #(r_conv, rt2, n4) = convert(rt, rty, wt, n3, False)
      let n5 = n4 + 1
      let r = "%t" <> int.to_string(n5)
      let op_line = emit_op(op, wt, r, lt2, rt2)
      let lines =
        l_lines
        |> list.append(r_lines)
        |> list.append(l_conv)
        |> list.append(r_conv)
        |> list.append([op_line])
      Ok(#(lines, r, res_t, n5))
    }
    parser.Case(subject, clauses, _, _) ->
      compile_case(subject, clauses, var_env, funcs_env, n)
  }
}

fn compile_clauses(
  clauses: List(parser.Clause),
  lines: List(String),
  phi_pairs: List(#(String, String, types.ToyType)),
  env: VarEnv,
  funcs: FuncEnv,
  s: String,
  s_type: types.ToyType,
  k: Int,
  i: Int,
  n: Int,
) -> Result(
  #(List(String), List(#(String, String, types.ToyType)), Int),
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
          use #(arm_lines, new_n, a_s, a_types) <- result.try(compile_block(
            first.body.lets,
            first.body.final,
            n,
            [],
            [],
            [],
            env_arm,
            funcs,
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
          Ok(#(lines, phi_pairs, new_n))
        }
        False -> {
          let arm = "@case" <> int.to_string(k) <> "_arm" <> int.to_string(i)
          let next = "@case" <> int.to_string(k) <> "_next" <> int.to_string(i)
          let lines = []
          let #(c, yes, no, n, lines) = case first.pattern {
            parser.IntPat(v) -> {
              let n1 = n + 1
              let c = "%t" <> int.to_string(n1)
              #(
                c,
                arm,
                next,
                n1,
                lines
                  |> list.append([
                    c <> " =w ceql " <> s <> ", " <> int.to_string(v),
                  ]),
              )
            }
            parser.BoolPat(True) -> {
              #(s, arm, next, n, lines)
            }
            parser.BoolPat(False) -> {
              #(s, next, arm, n, lines)
            }
            _ ->
              panic as "The checker should ensure that this branch is never reached for a non-last clause"
          }
          let lines =
            lines
            |> list.append(["jnz " <> c <> ", " <> yes <> ", " <> no, arm])
          use #(arm_lines, new_n, a_s, a_types) <- result.try(compile_block(
            first.body.lets,
            first.body.final,
            n,
            [],
            [],
            [],
            env,
            funcs,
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
            phi_pairs,
            env,
            funcs,
            s,
            s_type,
            k,
            i + 1,
            new_n,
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
) -> Result(#(List(String), String, types.ToyType, Int), CompileError) {
  use #(lines, s, s_type, n) <- result.try(compile_expr(subject, n, env, funcs))
  let k = n + 1
  let n = k
  use #(more_lines, phi_pairs, n) <- result.try(compile_clauses(
    clauses,
    [],
    [],
    env,
    funcs,
    s,
    s_type,
    k,
    1,
    n,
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
  Ok(#(lines, r, a_type, n))
}

fn compile_program_to_lines(
  exprs: List(parser.Stmt),
  lines: List(String),
  function_lines: List(String),
  n: Int,
  var_env: VarEnv,
  func_env: FuncEnv,
) -> Result(#(List(String), List(String)), CompileError) {
  case exprs {
    [] -> {
      Ok(#(lines |> list.append(["ret 0", "}", "\n"]), function_lines))
    }
    [first, ..rest] -> {
      case first {
        parser.ExprStmt(e) -> {
          use #(expr_lines, t, ty, n1) <- result.try(compile_expr(
            e,
            n,
            var_env,
            func_env,
          ))
          let print_tp = case ty {
            types.IntType -> "int"
            types.FloatType -> "float"
            types.BoolType -> "bool"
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
          compile_program_to_lines(
            rest,
            lines,
            function_lines,
            n1,
            var_env,
            func_env,
          )
        }
        parser.Let(name, e, _, _) -> {
          // no print line for variable declarations
          use #(expr_lines, t, ty, n1) <- result.try(compile_expr(
            e,
            n,
            var_env,
            func_env,
          ))
          let lines = lines |> list.append(expr_lines)
          let var_env = dict.insert(var_env, name, #(t, ty))
          compile_program_to_lines(
            rest,
            lines,
            function_lines,
            n1,
            var_env,
            func_env,
          )
        }
        parser.FuncDef(name, params, body, annotation, _, _) -> {
          let inner_funcs = func_env |> dict.insert(name, #(params, annotation))
          use #(func_lines, ret_type) <- result.try(compile_func(
            name,
            params,
            body,
            inner_funcs,
          ))
          let function_lines = function_lines |> list.append(func_lines)
          let func_env =
            dict.insert(func_env, name, #(params, types.Some(ret_type)))
          compile_program_to_lines(
            rest,
            lines,
            function_lines,
            n,
            var_env,
            func_env,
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
  temps: List(String),
  lines: List(String),
  ret_types: List(types.ToyType),
  env: VarEnv,
  funcs: FuncEnv,
) -> Result(
  #(List(String), Int, List(String), List(types.ToyType)),
  CompileError,
) {
  case lets {
    [] -> {
      use #(final_lines, final_temp, final_ret_type, final_n) <- result.try(
        compile_expr(final, n, env, funcs),
      )
      let lines = lines |> list.append(final_lines)
      let temps = temps |> list.append([final_temp])
      let ret_types = ret_types |> list.append([final_ret_type])
      Ok(#(lines, final_n, temps, ret_types))
    }
    [first, ..rest] -> {
      let assert parser.Let(name, expr, _, _) = first
      use #(new_lines, new_temp, new_ret_type, new_n) <- result.try(
        compile_expr(expr, n, env, funcs),
      )
      let env = dict.insert(env, name, #(new_temp, new_ret_type))
      let lines = lines |> list.append(new_lines)
      let ret_types = ret_types |> list.append([new_ret_type])
      let temps = temps |> list.append([new_temp])
      compile_block(rest, final, new_n, temps, lines, ret_types, env, funcs)
    }
  }
}

pub fn compile_func(
  name: String,
  params: List(parser.FunctionParam),
  body: parser.FunctionBody,
  funcs: FuncEnv,
) -> Result(#(List(String), types.ToyType), CompileError) {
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
  use #(all_lines, _, all_temps, all_ret_types) <- result.try(compile_block(
    body.lets,
    body.final,
    n,
    [],
    [],
    [],
    env,
    funcs,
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
  Ok(#(lines, final_type))
}

pub fn compile_program(
  stmts: List(parser.Stmt),
) -> Result(String, CompileError) {
  let var_env: VarEnv = dict.new()
  let func_env: FuncEnv = dict.new()
  use #(lines, functions) <- result.try(compile_program_to_lines(
    stmts,
    ["export function w $main() {", "@start"],
    [],
    0,
    var_env,
    func_env,
  ))
  Ok(functions |> list.append(["", ..lines]) |> string.join("\n"))
}
