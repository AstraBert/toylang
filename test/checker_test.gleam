import gleam/dict
import gleam/string
import toylang/checker
import toylang/lexer
import toylang/module
import toylang/parser

// ---------- helpers (the only place that knows your function names) ----------

// Lex + parse + check a whole program.
fn check(source: String) -> Result(Nil, checker.CheckerError) {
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
  checker.check_program(stmts, env, funcs, cur_mod, modules)
}

fn is_ok(source: String) -> Bool {
  case check(source) {
    Ok(_) -> True
    Error(_) -> False
  }
}

fn is_error(source: String) -> Bool {
  case check(source) {
    Ok(_) -> False
    Error(_) -> True
  }
}

// Check something that must fail, and return where the error is.
fn error_position(source: String) -> #(Int, Int) {
  let assert Error(error) = check(source)
  error |> checker.get_error_position
}

// Check something that must fail, and return its message in lower case.
fn error_message(source: String) -> String {
  let assert Error(error) = check(source)
  error |> checker.get_error_message |> string.lowercase
}

// ---------- v0 programs (no variables) must still pass ----------

pub fn empty_program_test() {
  assert is_ok("")
}

pub fn blank_lines_test() {
  assert is_ok("\n\n")
}

pub fn precedence_expression_test() {
  assert is_ok("1 + 2 * 3")
}

pub fn parentheses_and_division_test() {
  assert is_ok("(10 - 4) / 2")
}

pub fn power_chain_with_comment_test() {
  assert is_ok("2 ** 3 ** 2   # 512")
}

pub fn mixed_ints_and_floats_test() {
  assert is_ok("-5 + 3.5")
}

pub fn several_expression_lines_test() {
  assert is_ok("1\n2.5\n3 // 2\n7 % 3")
}

pub fn runtime_errors_are_not_the_checkers_job_test() {
  // these only fail when the program runs
  assert is_ok("1 / 0")
  assert is_ok("0 ** -1")
}

// ---------- valid programs with variables ----------

pub fn single_let_test() {
  assert is_ok("let x = 5")
}

pub fn let_then_use_test() {
  assert is_ok("let x = 5\nx * 2")
}

pub fn float_let_test() {
  assert is_ok("let pi = 3.5\npi * 2")
}

pub fn let_using_an_earlier_let_test() {
  assert is_ok("let x = 5\nlet y = x * 2.5\nx + y")
}

pub fn chain_of_lets_test() {
  assert is_ok("let a = 1\nlet b = a + 1\nlet c = b + a\nc")
}

pub fn same_variable_used_many_times_test() {
  assert is_ok("let x = 3\nx * x + x - x")
}

pub fn variable_inside_parentheses_and_negation_test() {
  assert is_ok("let x = 3\n-(x + 1) ** 2")
}

pub fn let_with_comment_and_blank_lines_test() {
  assert is_ok("let x = 5 # five\n\n\nx")
}

pub fn expressions_between_lets_test() {
  assert is_ok("1\nlet x = 2\nx\n3")
}

pub fn names_that_look_alike_are_different_names_test() {
  assert is_ok("let x = 1\nlet x1 = 2\nlet _x = 3\nlet X = 4\nx + x1 + _x + X")
}

// ---------- unknown names ----------

pub fn unknown_name_alone_test() {
  assert error_position("x") == #(1, 1)
}

pub fn unknown_name_on_the_right_test() {
  assert error_position("1 + x") == #(1, 5)
}

pub fn unknown_name_on_the_left_test() {
  assert error_position("x + 1") == #(1, 1)
}

pub fn unknown_name_inside_parentheses_test() {
  assert error_position("(1 + z) * 2") == #(1, 6)
}

pub fn unknown_name_in_a_let_test() {
  // "let y = x": x at col 9
  assert error_position("let y = x") == #(1, 9)
}

pub fn unknown_name_on_a_later_line_test() {
  assert error_position("let x = 1\ny") == #(2, 1)
}

pub fn unknown_name_in_the_second_let_test() {
  // "let b = c + a" on line 2: c at col 9
  assert error_position("let a = 1\nlet b = c + a") == #(2, 9)
}

pub fn use_before_definition_test() {
  assert error_position("x\nlet x = 1") == #(1, 1)
}

pub fn let_cannot_use_its_own_name_test() {
  // "let x = x + 1": the x at col 9 doesn't exist yet
  assert error_position("let x = x + 1") == #(1, 9)
}

pub fn failed_let_does_not_define_its_name_test() {
  // the error is the unknown y at col 9, not an unknown x on line 2
  assert error_position("let x = y\nx") == #(1, 9)
}

pub fn first_error_wins_test() {
  assert error_position("y\nz") == #(1, 1)
}

pub fn unknown_name_message_mentions_the_name_test() {
  let message = error_message("weight + 1")
  assert string.contains(message, "unbound")
  assert string.contains(message, "weight")
}

// ---------- redefinition ----------

pub fn redefinition_test() {
  // the error points at the name in the second let: col 5 of line 2
  assert error_position("let x = 1\nlet x = 2") == #(2, 5)
}

pub fn redefinition_with_a_different_type_test() {
  assert error_position("let x = 1\nlet x = 2.5") == #(2, 5)
}

pub fn redefinition_using_the_old_value_test() {
  assert error_position("let x = 1\nlet x = x + 1") == #(2, 5)
}

pub fn redefinition_after_other_statements_test() {
  assert error_position("let x = 1\nx\nlet x = 3") == #(3, 5)
}

pub fn redefinition_message_test() {
  let message = error_message("let total = 1\nlet total = 2")
  assert string.contains(message, "already")
  assert string.contains(message, "defined")
  assert string.contains(message, "total")
}

// ---------- functions ----------

pub fn function_definition_and_call_test() {
  assert is_ok("let double = fn[n: Int] { n * 2 }\ndouble[21]")
}

pub fn zero_argument_function_test() {
  assert is_ok("let one = fn[] { 1 }\none[]")
}

pub fn function_body_can_use_parameters_and_locals_test() {
  assert is_ok(
    "let increment = fn[n: Int] {\nlet next = n + 1\nnext\n}\nincrement[4]",
  )
}

pub fn function_parameter_can_shadow_top_level_variable_test() {
  assert is_ok("let x = 100\nlet f = fn[x: Int] { x + 1 }\nf[1]")
}

pub fn function_local_can_shadow_outer_function_test() {
  assert is_ok(
    "let value = fn[] { 1 }\nlet shadow = fn[] {\nlet value = 2\nvalue\n}\nvalue[] + shadow[]",
  )
}

pub fn earlier_function_can_be_called_in_later_function_test() {
  assert is_ok(
    "let double = fn[n: Int] { n * 2 }\nlet quadruple = fn[n: Int] { double[double[n]] }\nquadruple[2]",
  )
}

pub fn int_argument_is_allowed_for_float_parameter_test() {
  assert is_ok("let half = fn[n: Float] { n / 2 }\nhalf[5]")
}

pub fn function_cannot_read_top_level_variable_test() {
  assert is_error("let x = 5\nlet f = fn[n: Int] { n + x }")
}

pub fn function_name_used_as_variable_test() {
  assert is_error("let one = fn[] { 1 }\none")
}

pub fn unknown_function_call_test() {
  assert is_error("missing[]")
}

pub fn variable_called_as_function_test() {
  assert is_error("let x = 1\nx[]")
}

pub fn incorrect_function_arity_test() {
  assert is_error("let add = fn[a: Int, b: Int] { a + b }\nadd[1]")
}

pub fn float_argument_to_int_parameter_test() {
  assert is_error("let identity = fn[n: Int] { n }\nidentity[1.5]")
}

pub fn function_return_type_is_inferred_for_argument_checks_test() {
  assert is_error(
    "let as_float = fn[] { 1.5 }\nlet identity = fn[n: Int] { n }\nidentity[as_float[]]",
  )
}

pub fn duplicate_function_definition_test() {
  assert is_error("let one = fn[] { 1 }\nlet one = fn[] { 2 }")
}

pub fn function_name_conflicts_with_variable_test() {
  assert is_error("let one = 1\nlet one = fn[] { 2 }")
}

pub fn variable_name_conflicts_with_function_test() {
  assert is_error("let one = fn[] { 1 }\nlet one = 2")
}

pub fn duplicate_parameter_name_test() {
  assert is_error("let add = fn[a: Int, a: Int] { a + a }")
}

pub fn function_cannot_call_itself_test() {
  assert is_error("let repeat = fn[n: Int] { repeat[n] }")
}

pub fn function_cannot_call_later_function_test() {
  assert is_error(
    "let first = fn[n: Int] { later[n] }\nlet later = fn[n: Int] { n }",
  )
}

pub fn local_cannot_redefine_parameter_test() {
  assert is_error("let f = fn[n: Int] {\nlet n = 2\nn\n}")
}

pub fn duplicate_local_name_test() {
  assert is_error("let f = fn[] {\nlet n = 1\nlet n = 2\nn\n}")
}

// ---------- slice A: booleans and comparisons ----------

pub fn bool_literals_are_valid_test() {
  assert is_ok("True")
  assert is_ok("False")
  assert is_ok("let flag = True\nflag")
}

pub fn bool_parameter_annotation_test() {
  assert is_ok("let identity = fn[flag: Bool] { flag }\nidentity[True]")
}

pub fn numeric_comparisons_are_valid_test() {
  assert is_ok("1 < 2")
  assert is_ok("1 <= 2")
  assert is_ok("1 > 2")
  assert is_ok("1 >= 2")
  assert is_ok("1 == 1")
  assert is_ok("1 != 2")
}

pub fn mixed_numeric_comparison_is_valid_test() {
  assert is_ok("1 == 1.0")
  assert is_ok("1 < 1.5")
  assert is_ok("1.5 >= 1")
}

pub fn bool_equality_is_valid_test() {
  assert is_ok("True == True")
  assert is_ok("True != False")
}

pub fn float_equality_uses_float_type_test() {
  assert is_ok("0.1 + 0.2 == 0.3")
}

pub fn bool_mixed_with_int_equality_is_error_test() {
  let assert Error(error) = check("True == 1")
  assert checker.get_error_message(error) == "can't compare Bool with Int"
}

pub fn int_mixed_with_bool_comparison_is_error_test() {
  let assert Error(error) = check("1 < True")
  assert checker.get_error_message(error) == "can't compare Int with Bool"
}

pub fn bool_ordering_is_error_test() {
  let assert Error(error) = check("True < False")
  assert checker.get_error_message(error)
    == "Bool values can't be ordered; use == or !="
}

pub fn bool_in_addition_is_error_test() {
  let assert Error(error) = check("1 + True")
  assert checker.get_error_message(error) == "can't use a Bool in arithmetic"
}

pub fn bool_negation_is_error_test() {
  let assert Error(error) = check("-True")
  assert checker.get_error_message(error) == "can't negate a Bool"
}

pub fn bool_variable_is_not_an_arithmetic_value_test() {
  let assert Error(error) = check("let flag = True\n1 + flag")
  assert checker.get_error_message(error) == "can't use a Bool in arithmetic"
}

pub fn chained_comparison_is_parse_error_test() {
  let assert Ok(tokens) = lexer.lex("1 < 2 < 3")
  let assert Error(parser.Parsing(message, line, col)) =
    parser.parse_program(tokens, [])
  assert message == "comparisons can't be chained; use case"
  assert #(line, col) == #(1, 7)
}

// ---------- slice B: case expressions ----------

pub fn integer_case_with_wildcard_is_exhaustive_test() {
  assert is_ok("case 0 {\n0 -> 10\n_ -> 20\n}")
}

pub fn bool_case_with_both_literals_is_exhaustive_test() {
  assert is_ok("case True {\nTrue -> 1\nFalse -> 0\n}")
}

pub fn float_case_with_wildcard_is_valid_test() {
  assert is_ok("case 1.5 {\n_ -> 2.5\n}")
}

pub fn case_name_pattern_binds_subject_type_test() {
  assert is_ok("case 41 {\n0 -> 0\nn -> n + 1\n}")
}

pub fn case_name_pattern_is_available_in_its_block_test() {
  assert is_ok("case 41 {\n0 -> 0\nn -> {\nlet next = n + 1\nnext\n}\n}")
}

pub fn case_block_binding_is_local_to_clause_test() {
  let assert Error(checker.UnboundVariable(message, _, _)) =
    check("case 1 {\n1 -> {\nlet local = 2\nlocal\n}\n_ -> local\n}")
  assert message == "Unbound variable local"
}

pub fn bool_case_missing_false_pattern_is_not_exhaustive_test() {
  let assert Error(checker.InvalidCaseExpression(message, line, col)) =
    check("case 1 < 2 {\nTrue -> 1\n}")
  assert message
    == "Case expression is not exhaustive: please add a wildcard (`_`) or name pattern at the end"
  assert #(line, col) == #(1, 1)
}

pub fn int_case_without_catch_all_is_not_exhaustive_test() {
  let assert Error(checker.InvalidCaseExpression(message, _, _)) =
    check("case 1 {\n0 -> 1\n}")
  assert message
    == "Case expression is not exhaustive: please add a wildcard (`_`) or name pattern at the end"
}

pub fn clause_after_catch_all_is_unreachable_test() {
  let assert Error(checker.InvalidCaseExpression(message, _, _)) =
    check("case 1 {\n_ -> 1\n0 -> 2\n}")
  assert message == "Unreachable case pattern"
}

pub fn clause_after_both_bool_patterns_is_unreachable_test() {
  let assert Error(checker.InvalidCaseExpression(message, _, _)) =
    check("case True {\nTrue -> 1\nFalse -> 2\nTrue -> 3\n}")
  assert message == "Unreachable case pattern"
}

pub fn repeated_integer_pattern_is_duplicate_test() {
  let assert Error(checker.InvalidCaseExpression(message, _, _)) =
    check("case 1 {\n0 -> 1\n0 -> 2\n_ -> 3\n}")
  assert message == "Duplicate integer pattern: 0"
}

pub fn repeated_boolean_pattern_is_duplicate_test() {
  let assert Error(checker.InvalidCaseExpression(message, _, _)) =
    check("case True {\nTrue -> 1\nTrue -> 2\nFalse -> 3\n}")
  assert message == "Duplicate pattern: True"
}

pub fn bool_pattern_for_int_subject_is_error_test() {
  let assert Error(checker.InvalidCaseExpression(message, _, _)) =
    check("case 1 {\nTrue -> 1\n_ -> 2\n}")
  assert message == "Expecting Int pattern, found Bool"
}

pub fn int_pattern_for_float_subject_is_error_test() {
  let assert Error(checker.InvalidCaseExpression(message, _, _)) =
    check("case 1.5 {\n1 -> 1\n_ -> 2\n}")
  assert message == "Expecting Float pattern, found Int"
}

pub fn case_clauses_must_have_same_result_type_test() {
  let assert Error(checker.InvalidCaseExpression(message, _, _)) =
    check("case 1 < 2 {\nTrue -> 1\nFalse -> 2.5\n}")
  assert message
    == "Clauses have different result types, expecting Int, found Float"
}

// ---------- slice C: recursion ----------

pub fn function_annotation_and_return_type_disagree_test() {
  let assert Error(checker.ConflictingReturnType(message, _, _)) =
    check("let is_square = fn[x: Int, y: Int] -> Bool { x**2 + y }")
  assert message
    == "Function is_square is annotated as returning Bool, but is inferred as returning Int"
}

pub fn function_annotation_and_return_type_agree_test() {
  assert is_ok("let area = fn[w: Float, h: Float] -> Float { w * h }")
}

pub fn recursion_needs_return_type_test() {
  let assert Error(checker.RecursionNeedsReturnType(message, _, _)) =
    check(
      "let add_until_positive = fn[x: Int] { case x >= 0 {\nTrue -> x\nFalse -> add_until_positive[x+1]\n} }",
    )
  assert message
    == "Function add_until_positive calls itself, so it needs to be annotated with a return type (fn[...] -> Type)"
}

pub fn recursion_with_return_type_test() {
  assert is_ok(
    "let add_until_positive = fn[x: Int] -> Int { case x >= 0 {\nTrue -> x\nFalse -> add_until_positive[x+1]\n} }",
  )
}

pub fn factorial_recursion_is_accepted_test() {
  assert is_ok(
    "let fact = fn[n: Int] -> Int {\ncase n {\n0 -> 1\n_ -> n * fact[n - 1]\n}\n}\nfact[5]",
  )
}

pub fn recursive_bool_return_type_is_available_in_self_call_test() {
  assert is_ok(
    "let is_zero = fn[n: Int] -> Bool {\ncase n {\n0 -> True\n_ -> is_zero[n - 1] == True\n}\n}\nis_zero[3]",
  )
}

pub fn function_without_recursion_can_omit_return_annotation_test() {
  assert is_ok("let square = fn[n: Int] { n * n }\nsquare[4]")
}

pub fn annotation_mismatch_reports_function_and_both_types_test() {
  let assert Error(checker.ConflictingReturnType(message, _, _)) =
    check("let value = fn[] -> Float { True }")
  assert message
    == "Function value is annotated as returning Float, but is inferred as returning Bool"
}

pub fn recursion_to_later_function_is_not_mutual_recursion_test() {
  assert is_error(
    "let first = fn[n: Int] -> Int {\ncase n {\n0 -> 0\n_ -> second[n - 1]\n}\n}\nlet second = fn[n: Int] -> Int { n }",
  )
}

// ======================= slice D: strings =======================

pub fn string_addition_and_equality_are_valid_test() {
  assert is_ok("\"a\" + \"b\" == \"ab\"\n\"a\" != \"b\"")
}

pub fn string_function_and_case_patterns_are_valid_test() {
  assert is_ok(
    "let describe = fn[value: String] -> String {\ncase value {\n\"\" -> \"empty\"\n\"hello\" -> \"greeting\"\ntext -> \"got: \" + text\n}\n}\ndescribe[\"hello\"]",
  )
}

pub fn string_arithmetic_is_rejected_test() {
  assert error_message("\"a\" - \"b\"") == "can't use a string in arithmetic"
}

pub fn mixed_string_addition_is_rejected_test() {
  assert error_message("\"a\" + 1")
    == "can't concatenate a string with a non-string value"
}

pub fn string_cross_type_equality_is_rejected_test() {
  assert error_message("\"a\" == 1") == "can't compare string with int"
}

pub fn string_ordering_is_rejected_test() {
  assert error_message("\"a\" < \"b\"")
    == "string values can't be ordered; use == or !="
}

pub fn string_pattern_type_must_match_subject_test() {
  assert error_message("case 1 {\n\"one\" -> 1\n_ -> 2\n}")
    == "expecting int pattern, found string"
}

pub fn duplicate_string_pattern_is_rejected_test() {
  assert error_message("case \"x\" {\n\"x\" -> 1\n\"x\" -> 2\n_ -> 3\n}")
    == "duplicate string pattern: x"
}

pub fn string_case_requires_a_catch_all_test() {
  assert error_message("case \"x\" {\n\"x\" -> 1\n}")
    == "case expression is not exhaustive: please add a wildcard (`_`) or name pattern at the end"
}

pub fn string_function_argument_type_is_checked_test() {
  assert error_message(
      "let echo = fn[text: String] -> String { text }\necho[1]",
    )
    == "incorrect argument type for text: expected string, got int"
}
