import gleam/dict
import gleam/list
import gleam/string
import toylang/checker
import toylang/compiler
import toylang/lexer
import toylang/module
import toylang/parser
import toylang/types

// ---------- helpers (the only place that knows your function names) ----------

// Lex + parse + check + compile a whole program to QBE text.
// (The checker runs first, as it will in the real pipeline, so every test
// program is also known to be valid. Delete that line if you prefer.)
fn compile(source: String) -> String {
  let assert Ok(tokens) = lexer.lex(source)
  let assert Ok(stmts) = parser.parse_program(tokens, [])
  let env: checker.Env = dict.new()
  let funcs: checker.Functions = dict.new()
  let id = module.Path("test")
  let cur_mod: module.Module =
    module.Module(
      id: id,
      contents: module.SourceMod(dict.new(), #([], [])),
      imports: dict.new(),
      digest: module.get_module_digest("test"),
    )
  let modules: checker.Modules = dict.from_list([#(id, cur_mod)])
  let compiler_modules: compiler.Modules =
    dict.from_list([#(id, #(cur_mod, False))])
  let assert Ok(_) = checker.check_program(stmts, env, funcs, cur_mod, modules)
  let assert Ok(compiled) =
    compiler.compile_program(stmts, cur_mod, compiler_modules)
  compiled
}

fn int_function(
  params: List(parser.FunctionParam),
) -> #(
  List(parser.FunctionParam),
  parser.FunctionBody,
  types.Option(types.ToyType),
) {
  #(
    params,
    parser.FunctionBody([], parser.IntLit(1)),
    types.Some(types.IntType),
  )
}

fn compiler_import_context() -> #(
  module.Module,
  compiler.Modules,
  module.ModuleId,
  module.ModuleId,
) {
  let entry_id = module.Path("test/main.toy")
  let first_id = module.Path("test/first.toy")
  let second_id = module.Path("test/second.toy")
  let first_defs =
    dict.from_list([
      #("wrap", int_function([parser.FunctionParam("value", parser.IntAnn)])),
      #("left", int_function([])),
      #("right", int_function([])),
    ])
  let second_defs = dict.from_list([#("get", int_function([]))])
  let first_module =
    module.Module(
      id: first_id,
      contents: module.SourceMod(
        first_defs,
        #(["data $first_module = { b 1 }"], ["function w $first_module() {}"]),
      ),
      imports: dict.new(),
      digest: module.get_module_digest("test/first.toy"),
    )
  let second_module =
    module.Module(
      id: second_id,
      contents: module.SourceMod(
        second_defs,
        #(["data $second_module = { b 2 }"], ["function w $second_module() {}"]),
      ),
      imports: dict.new(),
      digest: module.get_module_digest("test/second.toy"),
    )
  let entry_module =
    module.Module(
      id: entry_id,
      contents: module.EntryMod([]),
      imports: dict.from_list([#("first", first_id), #("second", second_id)]),
      digest: module.get_module_digest("test/main.toy"),
    )
  let modules: compiler.Modules =
    dict.from_list([
      #(entry_id, #(entry_module, False)),
      #(first_id, #(first_module, False)),
      #(second_id, #(second_module, False)),
    ])
  #(entry_module, modules, first_id, second_id)
}

pub fn qualified_call_returns_updated_modules_after_compiling_arguments_test() {
  let #(cur_mod, modules, first_id, second_id) = compiler_import_context()
  let expr =
    parser.QualifiedCall(
      "first",
      "wrap",
      [parser.QualifiedCall("second", "get", [], 1, 1)],
      1,
      1,
    )
  let assert Ok(#(_, data_lines, function_lines, _, _, _, _, updated_modules)) =
    compiler.compile_expr(expr, 0, 0, dict.new(), dict.new(), cur_mod, modules)
  assert data_lines
    == [
      "data $second_module = { b 2 }",
      "data $first_module = { b 1 }",
    ]
  assert function_lines
    == [
      "function w $second_module() {}",
      "function w $first_module() {}",
    ]
  let assert Ok(#(_, True)) = dict.get(updated_modules, first_id)
  let assert Ok(#(_, True)) = dict.get(updated_modules, second_id)
}

pub fn repeated_calls_emit_a_module_only_once_test() {
  let #(cur_mod, modules, first_id, _) = compiler_import_context()
  let expr =
    parser.BinOp(
      parser.Add,
      parser.QualifiedCall("first", "left", [], 1, 1),
      parser.QualifiedCall("first", "right", [], 1, 1),
    )
  let assert Ok(#(_, data_lines, function_lines, _, _, _, _, updated_modules)) =
    compiler.compile_expr(expr, 0, 0, dict.new(), dict.new(), cur_mod, modules)
  assert data_lines == ["data $first_module = { b 1 }"]
  assert function_lines == ["function w $first_module() {}"]
  let assert Ok(#(_, True)) = dict.get(updated_modules, first_id)
}

// Split into lines, trim each one and drop blank lines, so the tests don't
// care about indentation or a trailing newline.
fn lines(source: String) -> List(String) {
  compile(source)
  |> string.split("\n")
  |> list.map(string.trim)
  |> list.filter(fn(line) { line != "" })
}

// Only the instructions between "@start" and "ret 0".
// This also checks the frame (header, label, ret, closing brace) on every call.
fn body(source: String) -> List(String) {
  let #(_, main_lines) =
    lines(source)
    |> list.split_while(fn(line) { line != "export function w $main() {" })
  let assert ["export function w $main() {", "@start", ..rest] = main_lines
  let assert ["}", "ret 0", ..reversed_body] = list.reverse(rest)
  list.reverse(reversed_body)
}

// The name of every temporary that gets defined (the part before " =").
fn defined_temps(source: String) -> List(String) {
  body(source)
  |> list.filter_map(fn(line) {
    case string.split_once(line, " =") {
      Ok(#(name, _)) -> Ok(name)
      Error(Nil) -> Error(Nil)
    }
  })
}

// ======================= v0: programs without variables =======================

// ---------- program frame ----------

pub fn empty_program_test() {
  assert body("") == []
}

// ---------- literals ----------

pub fn int_literal_test() {
  assert body("1")
    == [
      "%t1 =l copy 1",
      "call $tl_print_int(l %t1)",
    ]
}

pub fn float_literal_test() {
  assert body("2.5")
    == [
      "%t1 =d copy d_2.5",
      "call $tl_print_float(d %t1)",
    ]
}

// ---------- negation ----------

pub fn negated_int_test() {
  assert body("-5")
    == [
      "%t1 =l copy 5",
      "%t2 =l neg %t1",
      "call $tl_print_int(l %t2)",
    ]
}

pub fn double_negation_test() {
  assert body("--5")
    == [
      "%t1 =l copy 5",
      "%t2 =l neg %t1",
      "%t3 =l neg %t2",
      "call $tl_print_int(l %t3)",
    ]
}

pub fn negated_float_test() {
  assert body("-2.5")
    == [
      "%t1 =d copy d_2.5",
      "%t2 =d neg %t1",
      "call $tl_print_float(d %t2)",
    ]
}

// ---------- int arithmetic ----------

pub fn precedence_test() {
  assert body("1 + 2 * 3")
    == [
      "%t1 =l copy 1",
      "%t2 =l copy 2",
      "%t3 =l copy 3",
      "%t4 =l mul %t2, %t3",
      "%t5 =l add %t1, %t4",
      "call $tl_print_int(l %t5)",
    ]
}

pub fn subtraction_test() {
  assert body("5 - 3")
    == [
      "%t1 =l copy 5",
      "%t2 =l copy 3",
      "%t3 =l sub %t1, %t2",
      "call $tl_print_int(l %t3)",
    ]
}

pub fn parentheses_test() {
  assert body("(1 + 2) * 3")
    == [
      "%t1 =l copy 1",
      "%t2 =l copy 2",
      "%t3 =l add %t1, %t2",
      "%t4 =l copy 3",
      "%t5 =l mul %t3, %t4",
      "call $tl_print_int(l %t5)",
    ]
}

// ---------- float arithmetic and conversions ----------

pub fn two_floats_need_no_conversion_test() {
  assert body("1.5 + 2.5")
    == [
      "%t1 =d copy d_1.5",
      "%t2 =d copy d_2.5",
      "%t3 =d add %t1, %t2",
      "call $tl_print_float(d %t3)",
    ]
}

pub fn int_on_the_left_is_converted_test() {
  assert body("1 + 2.5")
    == [
      "%t1 =l copy 1",
      "%t2 =d copy d_2.5",
      "%t3 =d sltof %t1",
      "%t4 =d add %t3, %t2",
      "call $tl_print_float(d %t4)",
    ]
}

pub fn int_on_the_right_is_converted_test() {
  assert body("2.5 * 2")
    == [
      "%t1 =d copy d_2.5",
      "%t2 =l copy 2",
      "%t3 =d sltof %t2",
      "%t4 =d mul %t1, %t3",
      "call $tl_print_float(d %t4)",
    ]
}

pub fn negated_int_plus_float_test() {
  assert body("-5 + 3.5")
    == [
      "%t1 =l copy 5",
      "%t2 =l neg %t1",
      "%t3 =d copy d_3.5",
      "%t4 =d sltof %t2",
      "%t5 =d add %t4, %t3",
      "call $tl_print_float(d %t5)",
    ]
}

// ---------- true division ----------

pub fn int_division_converts_both_sides_test() {
  assert body("7 / 2")
    == [
      "%t1 =l copy 7",
      "%t2 =l copy 2",
      "%t3 =d sltof %t1",
      "%t4 =d sltof %t2",
      "%t5 =d call $tl_div(d %t3, d %t4)",
      "call $tl_print_float(d %t5)",
    ]
}

pub fn float_division_test() {
  assert body("7.0 / 2.0")
    == [
      "%t1 =d copy d_7.0",
      "%t2 =d copy d_2.0",
      "%t3 =d call $tl_div(d %t1, d %t2)",
      "call $tl_print_float(d %t3)",
    ]
}

// ---------- floor division and modulo ----------

pub fn int_floor_division_test() {
  assert body("7 // 2")
    == [
      "%t1 =l copy 7",
      "%t2 =l copy 2",
      "%t3 =l call $tl_floordiv_int(l %t1, l %t2)",
      "call $tl_print_int(l %t3)",
    ]
}

pub fn mixed_floor_division_test() {
  assert body("7.0 // 2")
    == [
      "%t1 =d copy d_7.0",
      "%t2 =l copy 2",
      "%t3 =d sltof %t2",
      "%t4 =d call $tl_floordiv_float(d %t1, d %t3)",
      "call $tl_print_float(d %t4)",
    ]
}

pub fn int_modulo_test() {
  assert body("7 % 2")
    == [
      "%t1 =l copy 7",
      "%t2 =l copy 2",
      "%t3 =l call $tl_mod_int(l %t1, l %t2)",
      "call $tl_print_int(l %t3)",
    ]
}

pub fn mixed_modulo_test() {
  assert body("7.5 % 2")
    == [
      "%t1 =d copy d_7.5",
      "%t2 =l copy 2",
      "%t3 =d sltof %t2",
      "%t4 =d call $tl_mod_float(d %t1, d %t3)",
      "call $tl_print_float(d %t4)",
    ]
}

// ---------- power ----------

pub fn int_power_test() {
  assert body("2 ** 10")
    == [
      "%t1 =l copy 2",
      "%t2 =l copy 10",
      "%t3 =l call $tl_pow_int(l %t1, l %t2)",
      "call $tl_print_int(l %t3)",
    ]
}

pub fn mixed_power_test() {
  assert body("2 ** 0.5")
    == [
      "%t1 =l copy 2",
      "%t2 =d copy d_0.5",
      "%t3 =d sltof %t1",
      "%t4 =d call $tl_pow_float(d %t3, d %t2)",
      "call $tl_print_float(d %t4)",
    ]
}

pub fn power_is_right_associative_test() {
  // 2 ** (3 ** 2): the inner power is computed first
  assert body("2 ** 3 ** 2")
    == [
      "%t1 =l copy 2",
      "%t2 =l copy 3",
      "%t3 =l copy 2",
      "%t4 =l call $tl_pow_int(l %t2, l %t3)",
      "%t5 =l call $tl_pow_int(l %t1, l %t4)",
      "call $tl_print_int(l %t5)",
    ]
}

// ---------- which print function is chosen ----------

pub fn float_result_uses_float_print_test() {
  assert list.last(body("8 / 4")) == Ok("call $tl_print_float(d %t5)")
}

pub fn int_result_uses_int_print_test() {
  assert list.last(body("8 // 4")) == Ok("call $tl_print_int(l %t3)")
}

// ---------- several lines of expressions ----------

pub fn counter_continues_across_lines_test() {
  assert body("1\n2.5")
    == [
      "%t1 =l copy 1",
      "call $tl_print_int(l %t1)",
      "%t2 =d copy d_2.5",
      "call $tl_print_float(d %t2)",
    ]
}

pub fn second_line_temps_are_fresh_test() {
  assert body("1 + 2\n3 + 4")
    == [
      "%t1 =l copy 1",
      "%t2 =l copy 2",
      "%t3 =l add %t1, %t2",
      "call $tl_print_int(l %t3)",
      "%t4 =l copy 3",
      "%t5 =l copy 4",
      "%t6 =l add %t4, %t5",
      "call $tl_print_int(l %t6)",
    ]
}

pub fn blank_lines_are_skipped_test() {
  assert body("\n1\n\n2\n")
    == [
      "%t1 =l copy 1",
      "call $tl_print_int(l %t1)",
      "%t2 =l copy 2",
      "call $tl_print_int(l %t2)",
    ]
}

// ---------- property: every temporary is defined exactly once ----------

pub fn temps_are_unique_test() {
  // QBE temporaries can be assigned only once, so a repeated name is a bug.
  // This test doesn't depend on how you number them.
  let source = "1 + 2.5 * (3 ** 2) - 7 // 2 % 3 / 2\n-4 ** 2\n1 + 1\n2.5 - 1"
  let temps = defined_temps(source)
  assert list.length(list.unique(temps)) == list.length(temps)
}

// ======================= slice A: variables =======================

// ---------- let emits only its expression, and prints nothing ----------

pub fn let_alone_emits_only_its_expression_test() {
  assert body("let x = 5") == ["%t1 =l copy 5"]
}

pub fn two_lets_print_nothing_test() {
  assert body("let a = 1\nlet b = 2") == ["%t1 =l copy 1", "%t2 =l copy 2"]
}

pub fn let_with_a_float_test() {
  assert body("let f = 2.5") == ["%t1 =d copy d_2.5"]
}

// ---------- a variable is the temporary that holds it (no code) ----------

pub fn variable_alone_reuses_the_temp_test() {
  assert body("let x = 5\nx")
    == [
      "%t1 =l copy 5",
      "call $tl_print_int(l %t1)",
    ]
}

pub fn float_variable_prints_as_float_test() {
  assert body("let f = 2.5\nf")
    == [
      "%t1 =d copy d_2.5",
      "call $tl_print_float(d %t1)",
    ]
}

pub fn alias_shares_the_temp_test() {
  // "let b = a" needs no instruction: b is just a's temporary
  assert body("let a = 5\nlet b = a\nb")
    == [
      "%t1 =l copy 5",
      "call $tl_print_int(l %t1)",
    ]
}

pub fn variable_used_twice_test() {
  assert body("let x = 3\nx * x")
    == [
      "%t1 =l copy 3",
      "%t2 =l mul %t1, %t1",
      "call $tl_print_int(l %t2)",
    ]
}

// ---------- variables in expressions ----------

pub fn variable_in_arithmetic_test() {
  assert body("let x = 5\nx * 2")
    == [
      "%t1 =l copy 5",
      "%t2 =l copy 2",
      "%t3 =l mul %t1, %t2",
      "call $tl_print_int(l %t3)",
    ]
}

pub fn let_using_an_earlier_let_test() {
  assert body("let a = 1\nlet b = a + 1\nb")
    == [
      "%t1 =l copy 1",
      "%t2 =l copy 1",
      "%t3 =l add %t1, %t2",
      "call $tl_print_int(l %t3)",
    ]
}

pub fn counter_continues_across_lets_test() {
  assert body("let x = 1\nlet y = 2\nx + y")
    == [
      "%t1 =l copy 1",
      "%t2 =l copy 2",
      "%t3 =l add %t1, %t2",
      "call $tl_print_int(l %t3)",
    ]
}

pub fn negated_variable_test() {
  assert body("let n = 5\n-n")
    == [
      "%t1 =l copy 5",
      "%t2 =l neg %t1",
      "call $tl_print_int(l %t2)",
    ]
}

// ---------- the type of a variable follows its expression ----------

pub fn int_variable_is_converted_next_to_a_float_test() {
  assert body("let x = 5\nlet y = x * 2.5\nx + y")
    == [
      "%t1 =l copy 5",
      "%t2 =d copy d_2.5",
      "%t3 =d sltof %t1",
      "%t4 =d mul %t3, %t2",
      "%t5 =d sltof %t1",
      "%t6 =d add %t5, %t4",
      "call $tl_print_float(d %t6)",
    ]
}

pub fn int_variable_in_true_division_test() {
  assert body("let x = 7\nx / 2")
    == [
      "%t1 =l copy 7",
      "%t2 =l copy 2",
      "%t3 =d sltof %t1",
      "%t4 =d sltof %t2",
      "%t5 =d call $tl_div(d %t3, d %t4)",
      "call $tl_print_float(d %t5)",
    ]
}

pub fn float_variable_stays_a_float_test() {
  // the variable is already a float: no conversion for it, only for the 2
  assert body("let f = 2.5\nf * 2")
    == [
      "%t1 =d copy d_2.5",
      "%t2 =l copy 2",
      "%t3 =d sltof %t2",
      "%t4 =d mul %t1, %t3",
      "call $tl_print_float(d %t4)",
    ]
}

pub fn variable_from_a_division_is_a_float_test() {
  // h = 7 / 2 is a float, so printing h uses the float print function
  assert list.last(body("let h = 7 / 2\nh"))
    == Ok("call $tl_print_float(d %t5)")
}

pub fn variable_from_a_floor_division_is_an_int_test() {
  assert list.last(body("let q = 7 // 2\nq")) == Ok("call $tl_print_int(l %t3)")
}

// ---------- mixing statements ----------

pub fn expressions_and_lets_interleaved_test() {
  assert body("1\nlet x = 2\nx\n3")
    == [
      "%t1 =l copy 1",
      "call $tl_print_int(l %t1)",
      "%t2 =l copy 2",
      "call $tl_print_int(l %t2)",
      "%t3 =l copy 3",
      "call $tl_print_int(l %t3)",
    ]
}

pub fn comments_and_blank_lines_with_a_let_test() {
  assert body("let x = 5 # five\n\nx")
    == [
      "%t1 =l copy 5",
      "call $tl_print_int(l %t1)",
    ]
}

// ---------- property: every temporary is defined exactly once ----------

pub fn temps_are_unique_with_variables_test() {
  let source =
    "let a = 1\nlet b = a + 2.5\nlet c = b * a - 7 // 2\nc + a\nb / a\n-c ** 2"
  let temps = defined_temps(source)
  assert list.length(list.unique(temps)) == list.length(temps)
}

// ======================= slice B: functions =======================

pub fn function_definition_and_call_test() {
  assert lines("let double = fn[n: Int] { n * 2 }\ndouble[21]")
    == [
      "function l $f_double(l %p_n){",
      "@start",
      "%t1 =l copy 2",
      "%t2 =l mul %p_n, %t1",
      "ret %t2",
      "}",
      "export function w $main() {",
      "@start",
      "%t1 =l copy 21",
      "%t2 =l call $f_double(l %t1)",
      "call $tl_print_int(l %t2)",
      "ret 0",
      "}",
    ]
}

pub fn function_definition_alone_has_no_main_instructions_test() {
  assert body("let one = fn[] { 1 }") == []
  assert lines("let one = fn[] { 1 }")
    == [
      "function l $f_one(){",
      "@start",
      "%t1 =l copy 1",
      "ret %t1",
      "}",
      "export function w $main() {",
      "@start",
      "ret 0",
      "}",
    ]
}

pub fn zero_argument_function_call_test() {
  assert lines("let one = fn[] { 1 }\none[]")
    == [
      "function l $f_one(){",
      "@start",
      "%t1 =l copy 1",
      "ret %t1",
      "}",
      "export function w $main() {",
      "@start",
      "%t1 =l call $f_one()",
      "call $tl_print_int(l %t1)",
      "ret 0",
      "}",
    ]
}

pub fn function_body_uses_parameter_and_local_test() {
  assert lines(
      "let increment = fn[n: Int] {\nlet next = n + 1\nnext\n}\nincrement[4]",
    )
    == [
      "function l $f_increment(l %p_n){",
      "@start",
      "%t1 =l copy 1",
      "%t2 =l add %p_n, %t1",
      "ret %t2",
      "}",
      "export function w $main() {",
      "@start",
      "%t1 =l copy 4",
      "%t2 =l call $f_increment(l %t1)",
      "call $tl_print_int(l %t2)",
      "ret 0",
      "}",
    ]
}

pub fn multiple_parameters_and_int_to_float_call_conversion_test() {
  assert lines("let area = fn[w: Int, h: Float] { w * h }\narea[5, 2]")
    == [
      "function d $f_area(l %p_w, d %p_h){",
      "@start",
      "%t1 =d sltof %p_w",
      "%t2 =d mul %t1, %p_h",
      "ret %t2",
      "}",
      "export function w $main() {",
      "@start",
      "%t1 =l copy 5",
      "%t2 =l copy 2",
      "%t3 =d sltof %t2",
      "%t4 =d call $f_area(l %t1, d %t3)",
      "call $tl_print_float(d %t4)",
      "ret 0",
      "}",
    ]
}

pub fn nested_function_calls_test() {
  assert lines("let double = fn[n: Int] { n * 2 }\ndouble[double[2]]")
    == [
      "function l $f_double(l %p_n){",
      "@start",
      "%t1 =l copy 2",
      "%t2 =l mul %p_n, %t1",
      "ret %t2",
      "}",
      "export function w $main() {",
      "@start",
      "%t1 =l copy 2",
      "%t2 =l call $f_double(l %t1)",
      "%t3 =l call $f_double(l %t2)",
      "call $tl_print_int(l %t3)",
      "ret 0",
      "}",
    ]
}

pub fn function_call_inside_binary_expression_test() {
  assert body(
      "let increment = fn[n: Int] { n + 1 }\nincrement[1] * increment[2]",
    )
    == [
      "%t1 =l copy 1",
      "%t2 =l call $f_increment(l %t1)",
      "%t3 =l copy 2",
      "%t4 =l call $f_increment(l %t3)",
      "%t5 =l mul %t2, %t4",
      "call $tl_print_int(l %t5)",
    ]
}

pub fn each_function_starts_temporary_numbering_at_one_test() {
  assert lines(
      "let double = fn[n: Int] { n * 2 }\nlet triple = fn[n: Int] { n * 3 }\ntriple[double[2]]",
    )
    |> list.filter(fn(line) { string.starts_with(line, "function ") })
    == [
      "function l $f_double(l %p_n){",
      "function l $f_triple(l %p_n){",
    ]
  assert lines(
      "let double = fn[n: Int] { n * 2 }\nlet triple = fn[n: Int] { n * 3 }\ntriple[double[2]]",
    )
    |> list.filter(fn(line) { string.starts_with(line, "%t1 =") })
    |> list.length
    == 3
}

// ======================= slice A: booleans and comparisons =======================

pub fn bool_literal_true_test() {
  assert body("True") == ["%t1 =w copy 1", "call $tl_print_bool(w %t1)"]
}

pub fn bool_literal_false_test() {
  assert body("False") == ["%t1 =w copy 0", "call $tl_print_bool(w %t1)"]
}

pub fn bool_variable_print_test() {
  assert body("let flag = True\nflag")
    == [
      "%t1 =w copy 1",
      "call $tl_print_bool(w %t1)",
    ]
}

pub fn int_comparison_test() {
  assert body("3 < 5")
    == [
      "%t1 =l copy 3",
      "%t2 =l copy 5",
      "%t3 =w csltl %t1, %t2",
      "call $tl_print_bool(w %t3)",
    ]
}

pub fn int_comparison_not_equal_test() {
  assert body("1 != 2")
    == [
      "%t1 =l copy 1",
      "%t2 =l copy 2",
      "%t3 =w cnel %t1, %t2",
      "call $tl_print_bool(w %t3)",
    ]
}

pub fn mixed_comparison_converts_int_to_float_test() {
  assert body("1 < 2.5")
    == [
      "%t1 =l copy 1",
      "%t2 =d copy d_2.5",
      "%t3 =d sltof %t1",
      "%t4 =w cltd %t3, %t2",
      "call $tl_print_bool(w %t4)",
    ]
}

pub fn bool_equality_test() {
  assert body("True == False")
    == [
      "%t1 =w copy 1",
      "%t2 =w copy 0",
      "%t3 =w ceqw %t1, %t2",
      "call $tl_print_bool(w %t3)",
    ]
}

// ======================= slice B: case expressions =======================

pub fn abs_case_compiles_to_branches_and_phi_test() {
  assert lines(
      "let abs = fn[n: Int] {\ncase n < 0 {\nTrue -> -n\nFalse -> n\n}\n}\nabs[-5]",
    )
    == [
      "function l $f_abs(l %p_n){",
      "@start",
      "%t1 =l copy 0",
      "%t2 =w csltl %p_n, %t1",
      "jnz %t2, @case3_arm1, @case3_next1",
      "@case3_arm1",
      "%t4 =l neg %p_n",
      "jmp @case3_done1",
      "@case3_done1",
      "jmp @case3_end",
      "@case3_next1",
      "jmp @case3_done2",
      "@case3_done2",
      "jmp @case3_end",
      "@case3_end",
      "%t5 =l phi @case3_done1 %t4, @case3_done2 %p_n",
      "ret %t5",
      "}",
      "export function w $main() {",
      "@start",
      "%t1 =l copy 5",
      "%t2 =l neg %t1",
      "%t3 =l call $f_abs(l %t2)",
      "call $tl_print_int(l %t3)",
      "ret 0",
      "}",
    ]
}

pub fn integer_case_compiles_literal_test_and_phi_test() {
  assert body("case 0 {\n0 -> 10\n_ -> 20\n}")
    == [
      "%t1 =l copy 0",
      "%t3 =w ceql %t1, 0",
      "jnz %t3, @case2_arm1, @case2_next1",
      "@case2_arm1",
      "%t4 =l copy 10",
      "jmp @case2_done1",
      "@case2_done1",
      "jmp @case2_end",
      "@case2_next1",
      "%t5 =l copy 20",
      "jmp @case2_done2",
      "@case2_done2",
      "jmp @case2_end",
      "@case2_end",
      "%t6 =l phi @case2_done1 %t4, @case2_done2 %t5",
      "call $tl_print_int(l %t6)",
    ]
}

pub fn case_name_pattern_uses_subject_temporary_test() {
  assert body("case 41 {\n0 -> 0\nn -> n + 1\n}")
    == [
      "%t1 =l copy 41",
      "%t3 =w ceql %t1, 0",
      "jnz %t3, @case2_arm1, @case2_next1",
      "@case2_arm1",
      "%t4 =l copy 0",
      "jmp @case2_done1",
      "@case2_done1",
      "jmp @case2_end",
      "@case2_next1",
      "%t5 =l copy 1",
      "%t6 =l add %t1, %t5",
      "jmp @case2_done2",
      "@case2_done2",
      "jmp @case2_end",
      "@case2_end",
      "%t7 =l phi @case2_done1 %t4, @case2_done2 %t6",
      "call $tl_print_int(l %t7)",
    ]
}

pub fn bool_case_compiles_boolean_condition_test() {
  assert body("case True {\nTrue -> 5\nFalse -> 0\n}")
    == [
      "%t1 =w copy 1",
      "jnz %t1, @case2_arm1, @case2_next1",
      "@case2_arm1",
      "%t3 =l copy 5",
      "jmp @case2_done1",
      "@case2_done1",
      "jmp @case2_end",
      "@case2_next1",
      "%t4 =l copy 0",
      "jmp @case2_done2",
      "@case2_done2",
      "jmp @case2_end",
      "@case2_end",
      "%t5 =l phi @case2_done1 %t3, @case2_done2 %t4",
      "call $tl_print_int(l %t5)",
    ]
}

// ======================= slice C: recursion =======================

pub fn factorial_recursion_compiles_with_annotated_signature_test() {
  assert lines(
      "let fact = fn[n: Int] -> Int {\ncase n {\n0 -> 1\n_ -> n * fact[n - 1]\n}\n}\nfact[5]",
    )
    == [
      "function l $f_fact(l %p_n){",
      "@start",
      "%t2 =w ceql %p_n, 0",
      "jnz %t2, @case1_arm1, @case1_next1",
      "@case1_arm1",
      "%t3 =l copy 1",
      "jmp @case1_done1",
      "@case1_done1",
      "jmp @case1_end",
      "@case1_next1",
      "%t4 =l copy 1",
      "%t5 =l sub %p_n, %t4",
      "%t6 =l call $f_fact(l %t5)",
      "%t7 =l mul %p_n, %t6",
      "jmp @case1_done2",
      "@case1_done2",
      "jmp @case1_end",
      "@case1_end",
      "%t8 =l phi @case1_done1 %t3, @case1_done2 %t7",
      "ret %t8",
      "}",
      "export function w $main() {",
      "@start",
      "%t1 =l copy 5",
      "%t2 =l call $f_fact(l %t1)",
      "call $tl_print_int(l %t2)",
      "ret 0",
      "}",
    ]
}

pub fn recursive_bool_function_uses_word_return_and_call_types_test() {
  let generated =
    lines(
      "let is_zero = fn[n: Int] -> Bool {\ncase n {\n0 -> True\n_ -> is_zero[n - 1] == True\n}\n}\nis_zero[3]",
    )
  assert list.contains(generated, "function w $f_is_zero(l %p_n){")
  assert list.contains(generated, "%t6 =w call $f_is_zero(l %t5)")
  assert list.contains(generated, "call $tl_print_bool(w %t2)")
}

// ======================= slice D: strings =======================

pub fn string_literal_compiles_to_utf8_static_data_and_print_test() {
  assert lines("\"é\"")
    == [
      "data $string1 = { b 195, b 169, b 0 }",
      "export function w $main() {",
      "@start",
      "%t2 =l copy $string1",
      "call $tl_print_string(l %t2)",
      "ret 0",
      "}",
    ]
}

pub fn string_concatenation_compiles_to_runtime_call_test() {
  assert body("\"a\" + \"b\"")
    == [
      "%t2 =l copy $string1",
      "%t4 =l copy $string2",
      "%t5 =l call $tl_concat(l %t2, l %t4)",
      "call $tl_print_string(l %t5)",
    ]
}

pub fn string_equality_and_inequality_compile_to_runtime_calls_test() {
  assert body("\"a\" == \"b\"")
    == [
      "%t2 =l copy $string1",
      "%t4 =l copy $string2",
      "%t5 =w  call $tl_string_eq(l %t2, l %t4)",
      "call $tl_print_bool(w %t5)",
    ]
  assert body("\"a\" != \"b\"")
    == [
      "%t2 =l copy $string1",
      "%t4 =l copy $string2",
      "%t5 =w  call $tl_string_eq(l %t2, l %t4)",
      "%t6 =w xor %t5, 1",
      "call $tl_print_bool(w %t6)",
    ]
}

pub fn string_function_parameters_and_return_use_qbe_l_test() {
  let generated =
    lines("let echo = fn[text: String] -> String { text }\necho[\"hello\"]")
  assert list.contains(generated, "function l $f_echo(l %p_text){")
  assert list.contains(generated, "ret %p_text")
  assert list.contains(generated, "%t3 =l call $f_echo(l %t2)")
  assert list.contains(generated, "call $tl_print_string(l %t3)")
}

pub fn string_literals_in_different_functions_have_unique_data_labels_test() {
  let generated =
    lines(
      "let first = fn[] -> String { \"first\" }\nlet second = fn[] -> String { \"second\" }\nfirst[] + second[]",
    )
  assert list.contains(
    generated,
    "data $string1 = { b 102, b 105, b 114, b 115, b 116, b 0 }",
  )
  assert list.contains(
    generated,
    "data $string2 = { b 115, b 101, b 99, b 111, b 110, b 100, b 0 }",
  )
  assert list.contains(generated, "%t2 =l copy $string1")
  assert list.contains(generated, "%t2 =l copy $string2")
}

pub fn three_string_case_clauses_compile_all_branches_test() {
  let generated =
    lines(
      "case \"x\" {\n\"\" -> \"empty\"\n\"x\" -> \"matched\"\n_ -> \"other\"\n}",
    )
  assert list.contains(generated, "@case3_arm1")
  assert list.contains(generated, "@case3_arm2")
  assert list.contains(generated, "@case3_done1")
  assert list.contains(generated, "@case3_done2")
  assert list.filter(generated, fn(line) {
      string.contains(line, "call $tl_string_eq")
    })
    |> list.length
    == 2
}
