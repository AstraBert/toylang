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
  dict.Dict(String, #(List(parser.FunctionParam), types.ToyType))

pub fn to_qbe_type(ct: types.ToyType) -> String {
  case ct {
    types.IntType -> "l"
    types.FloatType -> "d"
  }
}

pub type CompileError {
  CompileError(message: String)
}

pub fn work_type(
  op: parser.BinaryOp,
  left_type: types.ToyType,
  right_type: types.ToyType,
) -> types.ToyType {
  case op {
    parser.Div -> types.FloatType
    _ -> {
      case left_type, right_type {
        types.IntType, types.IntType -> types.IntType
        _, _ -> types.FloatType
      }
    }
  }
}

pub fn convert(
  t: String,
  from_type: types.ToyType,
  to_type: types.ToyType,
  n: Int,
) -> #(List(String), String, Int) {
  case from_type, to_type {
    types.IntType, types.IntType -> #([], t, n)
    types.FloatType, types.FloatType -> #([], t, n)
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

pub fn emit_op(
  op: parser.BinaryOp,
  wtype: types.ToyType,
  result: String,
  a: String,
  b: String,
) -> String {
  let q = to_qbe_type(wtype)
  case op {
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
        convert(first_temp, first_type, desired_type, n)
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
        Ok(#(params, ret_type)) -> {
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
      let wt = work_type(op, lty, rty)
      let #(l_conv, lt2, n3) = convert(lt, lty, wt, n2)
      let #(r_conv, rt2, n4) = convert(rt, rty, wt, n3)
      let n5 = n4 + 1
      let r = "%t" <> int.to_string(n5)
      let op_line = emit_op(op, wt, r, lt2, rt2)
      let lines =
        l_lines
        |> list.append(r_lines)
        |> list.append(l_conv)
        |> list.append(r_conv)
        |> list.append([op_line])
      Ok(#(lines, r, wt, n5))
    }
  }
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
        parser.FuncDef(name, params, body, _, _) -> {
          use #(func_lines, ret_type) <- result.try(compile_func(
            name,
            params,
            body,
            func_env,
          ))
          let function_lines = function_lines |> list.append(func_lines)
          let func_env = dict.insert(func_env, name, #(params, ret_type))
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
