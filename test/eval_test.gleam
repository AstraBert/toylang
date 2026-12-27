import gleam/dict
import gleam/float
import simplifile
import toylang/checker
import toylang/importer
import toylang/interpreter.{BoolValue, FloatValue, IntValue, StringValue}
import toylang/lexer
import toylang/module
import toylang/parser

// ---------- helpers (the only place that knows your function names) ----------

// Lex + parse + check + eval a whole program, expecting success.
// (The checker runs first, as it will in the real pipeline, so every test
// program is also known to be valid. Delete that line if you prefer.)
fn run(source: String) -> List(interpreter.RunValue) {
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
  let assert Ok(_) = checker.check_program(stmts, env, funcs, cur_mod, modules)
  let var_env: interpreter.Env = dict.new()
  let vals: List(interpreter.RunValue) = []
  let func_env: interpreter.Functions = dict.new()
  let assert Ok(values) =
    interpreter.eval_program(stmts, var_env, func_env, cur_mod, modules, vals)
  values
}

// Run a program that must produce exactly one value.
fn value(source: String) -> interpreter.RunValue {
  let assert [v] = run(source)
  v
}

// True when evaluating the program fails (lexing, parsing and checking must succeed).
fn is_error(source: String) -> Bool {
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
  let assert Ok(_) = checker.check_program(stmts, env, funcs, cur_mod, modules)
  let var_env: interpreter.Env = dict.new()
  let vals: List(interpreter.RunValue) = []
  let func_env: interpreter.Functions = dict.new()
  case
    interpreter.eval_program(stmts, var_env, func_env, cur_mod, modules, vals)
  {
    Ok(_) -> False
    Error(_) -> True
  }
}

fn run_imported_file(path: String) -> List(interpreter.RunValue) {
  let assert Ok(source) = simplifile.read(path)
  let assert Ok(tokens) = lexer.lex(source)
  let assert Ok(stmts) = parser.parse_program(tokens, [])
  let assert Ok(program) = importer.load_program(path, False)
  let assert Ok(cur_mod) = dict.get(program.modules, program.entry_id)
  let env: checker.Env = dict.new()
  let funcs: checker.Functions = dict.new()
  let assert Ok(_) =
    checker.check_program(stmts, env, funcs, cur_mod, program.modules)
  let var_env: interpreter.Env = dict.new()
  let func_env: interpreter.Functions = dict.new()
  let values: List(interpreter.RunValue) = []
  let assert Ok(result) =
    interpreter.eval_program(
      stmts,
      var_env,
      func_env,
      cur_mod,
      program.modules,
      values,
    )
  result
}

// For floats that can't be compared exactly.
fn assert_close(source: String, expected: Float) -> Nil {
  let assert FloatValue(actual) = value(source)
  assert float.absolute_value(actual -. expected) <. 0.000001
}

// ======================= v0: programs without variables =======================

// ---------- literals and negation ----------

pub fn int_literal_test() {
  assert value("42") == IntValue(42)
}

pub fn float_literal_test() {
  assert value("3.5") == FloatValue(3.5)
}

pub fn negative_int_test() {
  assert value("-3") == IntValue(-3)
}

pub fn negative_float_test() {
  assert value("-2.5") == FloatValue(-2.5)
}

pub fn double_negation_test() {
  assert value("--3") == IntValue(3)
}

pub fn negated_group_test() {
  assert value("-(3)") == IntValue(-3)
}

// ---------- int arithmetic ----------

pub fn precedence_test() {
  assert value("1 + 2 * 3") == IntValue(7)
}

pub fn parentheses_test() {
  assert value("(1 + 2) * 3") == IntValue(9)
}

pub fn subtraction_is_left_associative_test() {
  assert value("10 - 4 - 3") == IntValue(3)
}

pub fn chained_multiplication_test() {
  assert value("2 * 3 * 4") == IntValue(24)
}

// ---------- mixing ints and floats ----------

pub fn int_plus_float_test() {
  assert value("1 + 2.5") == FloatValue(3.5)
}

pub fn float_times_int_test() {
  assert value("2.5 * 2") == FloatValue(5.0)
}

pub fn int_minus_float_test() {
  assert value("3 - 0.5") == FloatValue(2.5)
}

// ---------- true division ----------

pub fn division_gives_float_test() {
  assert value("7 / 2") == FloatValue(3.5)
}

pub fn exact_division_is_still_float_test() {
  assert value("8 / 4") == FloatValue(2.0)
}

pub fn fractional_division_test() {
  assert value("1 / 4") == FloatValue(0.25)
}

// ---------- floor division ----------

pub fn floor_division_test() {
  assert value("7 // 2") == IntValue(3)
}

pub fn floor_division_rounds_down_test() {
  assert value("-7 // 2") == IntValue(-4)
}

pub fn floor_division_negative_divisor_test() {
  assert value("7 // -2") == IntValue(-4)
}

pub fn floor_division_both_negative_test() {
  assert value("-7 // -2") == IntValue(3)
}

pub fn floor_division_float_test() {
  assert value("7.0 // 2") == FloatValue(3.0)
}

pub fn floor_division_float_fraction_test() {
  assert value("7.5 // 2") == FloatValue(3.0)
}

// ---------- modulo ----------

pub fn modulo_test() {
  assert value("7 % 3") == IntValue(1)
}

pub fn modulo_negative_dividend_test() {
  assert value("-7 % 3") == IntValue(2)
}

pub fn modulo_negative_divisor_test() {
  assert value("7 % -3") == IntValue(-2)
}

pub fn modulo_both_negative_test() {
  assert value("-7 % -3") == IntValue(-1)
}

pub fn modulo_float_test() {
  assert value("7.5 % 2") == FloatValue(1.5)
}

pub fn modulo_negative_float_test() {
  assert value("-7.5 % 2") == FloatValue(0.5)
}

// ---------- power ----------

pub fn power_test() {
  assert value("2 ** 10") == IntValue(1024)
}

pub fn negative_exponent_gives_float_test() {
  assert value("2 ** -1") == FloatValue(0.5)
}

pub fn fractional_exponent_test() {
  assert_close("2 ** 0.5", 1.4142135623730951)
}

pub fn float_base_test() {
  assert value("2.0 ** 3") == FloatValue(8.0)
}

pub fn zero_to_the_zero_test() {
  assert value("0 ** 0") == IntValue(1)
}

pub fn zero_to_positive_power_test() {
  assert value("0 ** 5") == IntValue(0)
}

pub fn anything_to_the_zero_test() {
  assert value("5 ** 0") == IntValue(1)
}

pub fn power_is_right_associative_test() {
  assert value("2 ** 3 ** 2") == IntValue(512)
}

pub fn unary_minus_applies_after_power_test() {
  assert value("-2 ** 2") == IntValue(-4)
}

pub fn negative_base_in_parentheses_test() {
  assert value("(-2) ** 2") == IntValue(4)
  assert value("(-2) ** 3") == IntValue(-8)
}

pub fn big_power_stays_exact_test() {
  // Needs the Erlang target (the default), where ints don't overflow.
  assert value("2 ** 100")
    == IntValue(1_267_650_600_228_229_401_496_703_205_376)
}

// ---------- whole programs of expressions ----------

pub fn empty_program_test() {
  assert run("") == []
}

pub fn three_lines_test() {
  assert run("1\n2\n3") == [IntValue(1), IntValue(2), IntValue(3)]
}

pub fn blank_lines_are_skipped_test() {
  assert run("1 + 1\n\n2 * 2") == [IntValue(2), IntValue(4)]
}

// ---------- runtime errors ----------

pub fn divide_by_zero_test() {
  assert is_error("1 / 0")
}

pub fn divide_by_float_zero_test() {
  assert is_error("1 / 0.0")
}

pub fn floor_divide_by_zero_test() {
  assert is_error("1 // 0")
}

pub fn floor_divide_by_float_zero_test() {
  assert is_error("1 // 0.0")
}

pub fn modulo_by_zero_test() {
  assert is_error("1 % 0")
}

pub fn modulo_by_float_zero_test() {
  assert is_error("1 % 0.0")
}

pub fn zero_to_negative_power_test() {
  assert is_error("0 ** -1")
}

pub fn error_inside_larger_expression_test() {
  assert is_error("1 + 1 / 0")
}

pub fn error_stops_the_program_test() {
  assert is_error("1\n2 / 0\n3")
}

// ======================= slice A: variables =======================

// ---------- let prints nothing ----------

pub fn let_alone_prints_nothing_test() {
  assert run("let x = 5") == []
}

pub fn two_lets_print_nothing_test() {
  assert run("let a = 1\nlet b = 2") == []
}

// ---------- using variables ----------

pub fn let_then_use_test() {
  assert run("let x = 5\nx * 2") == [IntValue(10)]
}

pub fn variable_alone_test() {
  assert run("let x = 5\nx") == [IntValue(5)]
}

pub fn float_variable_test() {
  assert run("let pi = 3.5\npi * 2") == [FloatValue(7.0)]
}

pub fn int_and_float_variables_test() {
  assert run("let x = 5\nlet y = x * 2.5\nx + y") == [FloatValue(17.5)]
}

pub fn variable_used_many_times_test() {
  assert run("let x = 3\nx * x + x") == [IntValue(12)]
}

pub fn chain_of_lets_test() {
  assert run("let a = 1\nlet b = a + 1\nlet c = b * 3\nc") == [IntValue(6)]
}

pub fn alias_test() {
  assert run("let a = 5\nlet b = a\nb") == [IntValue(5)]
}

pub fn left_associativity_with_a_variable_test() {
  assert run("let x = 10\nx - 4 - 3") == [IntValue(3)]
}

pub fn two_variables_test() {
  assert run("let a = 2\nlet b = 3\na ** b") == [IntValue(8)]
  assert run("let a = 2\nlet b = 3\n(a + b) * (a - b)") == [IntValue(-5)]
}

// ---------- types of variables follow their expression ----------

pub fn division_makes_a_float_variable_test() {
  assert run("let h = 7 / 2\nh") == [FloatValue(3.5)]
}

pub fn floor_division_keeps_an_int_variable_test() {
  assert run("let q = 7 // 2\nq") == [IntValue(3)]
}

pub fn power_variable_test() {
  assert run("let p = 2 ** 10\np") == [IntValue(1024)]
}

pub fn int_variable_in_true_division_test() {
  assert run("let x = 5\nx / 2") == [FloatValue(2.5)]
}

pub fn negative_variable_floor_and_modulo_test() {
  assert run("let m = -7\nm // 2") == [IntValue(-4)]
  assert run("let m = -7\nm % 3") == [IntValue(2)]
}

pub fn power_chain_with_a_variable_test() {
  assert run("let x = 2\nx ** 3 ** 2") == [IntValue(512)]
}

// ---------- negation of variables ----------

pub fn negating_a_negative_variable_test() {
  assert run("let n = -5\n-n") == [IntValue(5)]
}

pub fn negating_a_positive_variable_test() {
  assert run("let n = 5\n-n") == [IntValue(-5)]
}

pub fn double_negation_of_a_variable_test() {
  assert run("let a = 2\n--a") == [IntValue(2)]
}

// ---------- mixing statements ----------

pub fn expressions_and_lets_interleaved_test() {
  assert run("1\nlet x = 2\nx\n3") == [IntValue(1), IntValue(2), IntValue(3)]
}

pub fn several_outputs_after_lets_test() {
  assert run("let x = 5\nlet y = x * 2.5\nx + y\ny - x")
    == [FloatValue(17.5), FloatValue(7.5)]
}

pub fn comments_and_blank_lines_test() {
  assert run("let x = 5 # five\n\nx") == [IntValue(5)]
}

// ---------- runtime errors with variables ----------

pub fn let_expression_is_evaluated_immediately_test() {
  // the division fails even though x is never used
  assert is_error("let x = 1 / 0\n5")
}

pub fn division_by_a_zero_variable_test() {
  assert is_error("let z = 0\n1 / z")
}

pub fn floor_division_by_a_zero_variable_test() {
  assert is_error("let z = 0\n1 // z")
}

pub fn modulo_by_a_zero_float_variable_test() {
  assert is_error("let z = 0.0\n1 % z")
}

pub fn error_after_a_let_stops_the_program_test() {
  assert is_error("let x = 1\n2 / 0\nx")
}

pub fn error_inside_an_expression_with_a_variable_test() {
  assert is_error("let a = 1\na + 1 / 0")
}

// ======================= slice B: functions =======================

pub fn function_definition_prints_nothing_test() {
  assert run("let double = fn[n: Int] { n * 2 }") == []
}

pub fn function_call_test() {
  assert run("let double = fn[n: Int] { n * 2 }\ndouble[21]") == [IntValue(42)]
}

pub fn zero_argument_function_test() {
  assert run("let one = fn[] { 1 }\none[]") == [IntValue(1)]
}

pub fn multiple_argument_function_test() {
  assert run("let add = fn[a: Int, b: Int] { a + b }\nadd[3, 4]")
    == [IntValue(7)]
}

pub fn nested_function_calls_test() {
  assert run("let double = fn[n: Int] { n * 2 }\ndouble[double[2]]")
    == [IntValue(8)]
}

pub fn function_call_inside_expression_test() {
  assert run(
      "let increment = fn[n: Int] { n + 1 }\nincrement[1] * increment[2]",
    )
    == [IntValue(6)]
}

pub fn function_body_uses_local_and_returns_final_expression_test() {
  assert run(
      "let calculate = fn[n: Int] {\nlet next = n + 1\nnext * 2\n}\ncalculate[3]",
    )
    == [IntValue(8)]
}

pub fn int_argument_converts_to_float_parameter_test() {
  assert run("let half = fn[n: Float] { n / 2 }\nhalf[5]") == [FloatValue(2.5)]
}

pub fn mixed_parameter_types_and_int_conversion_test() {
  assert run("let area = fn[w: Int, h: Float] { w * h }\narea[5, 2]")
    == [FloatValue(10.0)]
}

pub fn earlier_function_can_be_called_by_later_function_test() {
  assert run(
      "let double = fn[n: Int] { n * 2 }\nlet quadruple = fn[n: Int] { double[double[n]] }\nquadruple[2]",
    )
    == [IntValue(8)]
}

pub fn function_parameter_shadows_top_level_variable_test() {
  assert run("let x = 100\nlet f = fn[x: Int] { x + 1 }\nf[1]") == [IntValue(2)]
}

pub fn function_local_shadows_outer_function_test() {
  assert run(
      "let value = fn[] { 1 }\nlet shadow = fn[] {\nlet value = 2\nvalue\n}\nvalue[] + shadow[]",
    )
    == [IntValue(3)]
}

pub fn function_calls_do_not_share_local_variables_test() {
  assert run(
      "let increment = fn[n: Int] {\nlet local = n + 1\nlocal\n}\nincrement[1] + increment[2]",
    )
    == [IntValue(5)]
}

pub fn runtime_error_inside_function_body_test() {
  assert is_error("let divide = fn[n: Int] { n / 0 }\ndivide[1]")
}

pub fn runtime_error_in_function_argument_test() {
  assert is_error("let identity = fn[n: Int] { n }\nidentity[1 // 0]")
}

// ======================= slice A: booleans and comparisons =======================

pub fn bool_literals_test() {
  assert value("True") == BoolValue(True)
  assert value("False") == BoolValue(False)
}

pub fn bool_variable_test() {
  assert value("let flag = True\nflag") == BoolValue(True)
}

pub fn bool_print_strings_test() {
  assert interpreter.to_string(BoolValue(True)) == "True"
  assert interpreter.to_string(BoolValue(False)) == "False"
}

pub fn less_than_int_test() {
  assert value("3 < 5") == BoolValue(True)
  assert value("5 < 3") == BoolValue(False)
}

pub fn less_equal_test() {
  assert value("2 <= 2") == BoolValue(True)
  assert value("2 <= 1") == BoolValue(False)
}

pub fn greater_than_test() {
  assert value("5 > 3") == BoolValue(True)
  assert value("3 > 5") == BoolValue(False)
}

pub fn greater_equal_test() {
  assert value("3 >= 3") == BoolValue(True)
  assert value("2 >= 3") == BoolValue(False)
}

pub fn equality_mixed_int_float_test() {
  assert value("1 == 1.0") == BoolValue(True)
  assert value("1 != 1.0") == BoolValue(False)
}

pub fn equality_bool_test() {
  assert value("True == True") == BoolValue(True)
  assert value("True == False") == BoolValue(False)
  assert value("True != False") == BoolValue(True)
}

pub fn float_equality_is_plain_ieee_test() {
  assert value("0.1 + 0.2 == 0.3") == BoolValue(False)
}

pub fn comparison_after_arithmetic_test() {
  assert value("1 + 2 == 3") == BoolValue(True)
  assert value("-1 < 0") == BoolValue(True)
}

// ======================= slice B: case expressions =======================

pub fn case_integer_pattern_selects_matching_clause_test() {
  assert value("case 0 {\n0 -> 10\n_ -> 20\n}") == IntValue(10)
}

pub fn case_wildcard_selects_when_no_literal_matches_test() {
  assert value("case 7 {\n0 -> 10\n_ -> 20\n}") == IntValue(20)
}

pub fn case_matches_negative_integer_pattern_test() {
  assert value("case -1 {\n-1 -> 5\n_ -> 6\n}") == IntValue(5)
}

pub fn case_matches_boolean_patterns_test() {
  assert value("case 1 > 0 {\nTrue -> 5\nFalse -> 1 // 0\n}") == IntValue(5)
}

pub fn case_does_not_evaluate_nonmatching_clause_body_test() {
  assert value("case 1 {\n0 -> 1 // 0\n_ -> 42\n}") == IntValue(42)
}

pub fn case_name_pattern_binds_the_subject_test() {
  assert value("case 41 {\n0 -> 0\nn -> n + 1\n}") == IntValue(42)
}

pub fn case_name_pattern_shadows_outer_variable_test() {
  assert value("let n = 100\ncase 41 {\n0 -> 0\nn -> n + 1\n}") == IntValue(42)
}

pub fn case_block_body_evaluates_local_lets_test() {
  assert value("case 1 {\n1 -> {\nlet n = 40\nn + 2\n}\n_ -> 0\n}")
    == IntValue(42)
}

pub fn case_can_be_a_let_value_test() {
  assert value("let result = case 7 {\n0 -> 10\n_ -> 20\n}\nresult")
    == IntValue(20)
}

pub fn case_can_be_an_arithmetic_operand_test() {
  assert value("1 + case 7 {\n0 -> 10\n_ -> 20\n}") == IntValue(21)
}

pub fn nested_case_sign_negative_test() {
  assert run(
      "let sign = fn[n: Int] {\ncase n < 0 {\nTrue -> -1\nFalse -> case n == 0 {\nTrue -> 0\nFalse -> 1\n}\n}\n}\nsign[-9]",
    )
    == [IntValue(-1)]
}

pub fn nested_case_sign_zero_test() {
  assert run(
      "let sign = fn[n: Int] {\ncase n < 0 {\nTrue -> -1\nFalse -> case n == 0 {\nTrue -> 0\nFalse -> 1\n}\n}\n}\nsign[0]",
    )
    == [IntValue(0)]
}

pub fn nested_case_sign_positive_test() {
  assert run(
      "let sign = fn[n: Int] {\ncase n < 0 {\nTrue -> -1\nFalse -> case n == 0 {\nTrue -> 0\nFalse -> 1\n}\n}\n}\nsign[4]",
    )
    == [IntValue(1)]
}

pub fn recursion_simple_test() {
  assert run(
      "let add_until_positive = fn[x: Int] -> Int { case x >= 0 {\nTrue -> x\nFalse -> add_until_positive[x+1]\n} }\nadd_until_positive[-4]",
    )
    == [IntValue(0)]
}

pub fn recursion_factorial_base_case_test() {
  assert run(
      "let fact = fn[n: Int] -> Int {\ncase n {\n0 -> 1\n_ -> n * fact[n - 1]\n}\n}\nfact[0]",
    )
    == [IntValue(1)]
}

pub fn recursion_factorial_test() {
  assert run(
      "let fact = fn[n: Int] -> Int {\ncase n {\n0 -> 1\n_ -> n * fact[n - 1]\n}\n}\nfact[5]",
    )
    == [IntValue(120)]
}

pub fn recursion_fib_test() {
  assert run(
      "let fib = fn[n: Int] -> Int {\ncase n < 2 {\nTrue -> n\nFalse -> fib[n - 1] + fib[n - 2]\n}\n}\nfib[10]",
    )
    == [IntValue(55)]
}

pub fn recursion_gcd_test() {
  assert run(
      "let gcd = fn[a: Int, b: Int] -> Int {\ncase b {\n0 -> a\n_ -> gcd[b, a % b]\n}\n}\ngcd[48, 18]",
    )
    == [IntValue(6)]
}

// ======================= slice D: strings =======================

pub fn string_literal_preserves_escaped_newline_test() {
  assert value("\"line 1\\nline 2\"") == StringValue("line 1\nline 2")
}

pub fn string_printing_returns_contents_without_quotes_test() {
  assert interpreter.to_string(StringValue("hello\nworld")) == "hello\nworld"
}

pub fn string_concatenation_is_left_associative_and_empty_is_identity_test() {
  assert value("\"\" + \"a\" + \"b\"") == StringValue("ab")
}

pub fn string_equality_and_inequality_compare_contents_test() {
  assert value("\"é\" == \"é\"") == BoolValue(True)
  assert value("\"same\" != \"different\"") == BoolValue(True)
}

pub fn string_case_patterns_and_name_binding_test() {
  assert value(
      "case \"hello\" {\n\"\" -> \"empty\"\n\"hello\" -> \"greeting\"\ntext -> \"got: \" + text\n}",
    )
    == StringValue("greeting")
  assert value(
      "case \"hello\" {\n\"\" -> \"empty\"\ntext -> \"got: \" + text\n}",
    )
    == StringValue("got: hello")
}

pub fn string_function_argument_and_return_test() {
  assert value(
      "let echo = fn[text: String] -> String { text }\necho[\"hello\"]",
    )
    == StringValue("hello")
}

pub fn imported_std_string_functions_run_through_qualified_calls_test() {
  assert run_imported_file("test/fixtures/imports/std_strings.toy")
    == [IntValue(4), StringValue("f"), StringValue("af")]
}

pub fn imported_function_uses_its_own_import_aliases_test() {
  assert run_imported_file("test/fixtures/imports/nested_std_main.toy")
    == [IntValue(3)]
}

pub fn imported_function_can_call_functions_in_its_own_module_test() {
  assert run_imported_file("test/fixtures/imports/local_calls_main.toy")
    == [IntValue(8)]
}
