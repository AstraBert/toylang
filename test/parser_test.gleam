import toylang/lexer
import toylang/parser.{
  Add, BinOp, BoolAnn, BoolLit, Call, Div, EqEq, ExprStmt, FloatAnn, FloatLit,
  FloorDiv, FuncDef, FunctionBody, FunctionParam, Gt, GtEq, IntAnn, IntLit, Let,
  Lt, LtEq, Mod, Mul, Neg, NotEq, Pow, QualifiedCall, Sub, Var,
}
import toylang/types

// ---------- helpers (the only place that knows your function names) ----------

// Lex + parse a whole program, expecting success.
fn parse(source: String) -> List(parser.Stmt) {
  let assert Ok(tokens) = lexer.lex(source)
  let assert Ok(stmts) = parser.parse_program(tokens, [])
  stmts
}

// Parse a program that must contain exactly one statement.
fn parse_one(source: String) -> parser.Stmt {
  let assert [stmt] = parse(source)
  stmt
}

// Parse a program that must be exactly one expression statement,
// and return the expression. Keeps the old expression tests short.
fn expr(source: String) -> parser.Expr {
  let assert ExprStmt(e) = parse_one(source)
  e
}

// Lex + parse something that must fail, and return where the error is.
fn error_position(source: String) -> #(Int, Int) {
  let assert Ok(tokens) = lexer.lex(source)
  let assert Error(parser.Parsing(message: _, line: line, col: col)) =
    parser.parse_program(tokens, [])
  #(line, col)
}

// ---------- expressions (the old tests, now through statements) ----------

pub fn int_test() {
  assert expr("42") == IntLit(42)
}

pub fn float_test() {
  assert expr("3.5") == FloatLit(3.5)
}

pub fn mul_binds_tighter_than_add_test() {
  assert expr("1+2*3")
    == BinOp(Add, IntLit(1), BinOp(Mul, IntLit(2), IntLit(3)))
}

pub fn mixed_operators_test() {
  assert expr("1 + 2 - 3 * 4 / 5")
    == BinOp(
      Sub,
      BinOp(Add, IntLit(1), IntLit(2)),
      BinOp(Div, BinOp(Mul, IntLit(3), IntLit(4)), IntLit(5)),
    )
}

pub fn power_binds_tighter_than_mul_test() {
  assert expr("2**3*4")
    == BinOp(Mul, BinOp(Pow, IntLit(2), IntLit(3)), IntLit(4))
}

pub fn subtraction_is_left_associative_test() {
  assert expr("1-2-3")
    == BinOp(Sub, BinOp(Sub, IntLit(1), IntLit(2)), IntLit(3))
}

pub fn division_is_left_associative_test() {
  assert expr("8/4/2")
    == BinOp(Div, BinOp(Div, IntLit(8), IntLit(4)), IntLit(2))
}

pub fn mul_and_div_are_left_associative_test() {
  assert expr("2*3/4")
    == BinOp(Div, BinOp(Mul, IntLit(2), IntLit(3)), IntLit(4))
}

pub fn floor_div_and_mod_are_left_associative_test() {
  assert expr("7//2%3")
    == BinOp(Mod, BinOp(FloorDiv, IntLit(7), IntLit(2)), IntLit(3))
}

pub fn power_is_right_associative_test() {
  assert expr("2**3**2")
    == BinOp(Pow, IntLit(2), BinOp(Pow, IntLit(3), IntLit(2)))
}

pub fn unary_minus_binds_looser_than_power_test() {
  assert expr("-2**2") == Neg(BinOp(Pow, IntLit(2), IntLit(2)))
}

pub fn negative_exponent_test() {
  assert expr("2**-1") == BinOp(Pow, IntLit(2), Neg(IntLit(1)))
}

pub fn double_negation_test() {
  assert expr("--3") == Neg(Neg(IntLit(3)))
}

pub fn unary_minus_binds_tighter_than_mul_test() {
  assert expr("-2*3") == BinOp(Mul, Neg(IntLit(2)), IntLit(3))
}

pub fn negative_right_operand_test() {
  assert expr("2 * -3") == BinOp(Mul, IntLit(2), Neg(IntLit(3)))
}

pub fn negated_group_test() {
  assert expr("-(1+2)") == Neg(BinOp(Add, IntLit(1), IntLit(2)))
}

pub fn parentheses_override_precedence_test() {
  assert expr("(1+2)*3")
    == BinOp(Mul, BinOp(Add, IntLit(1), IntLit(2)), IntLit(3))
}

pub fn nested_parentheses_test() {
  assert expr("((4))") == IntLit(4)
}

pub fn parenthesised_base_of_power_test() {
  assert expr("(2+3)**2")
    == BinOp(Pow, BinOp(Add, IntLit(2), IntLit(3)), IntLit(2))
}

// ---------- slice A: booleans and comparisons ----------

pub fn bool_literals_test() {
  assert expr("True") == BoolLit(True)
  assert expr("False") == BoolLit(False)
}

pub fn comparison_precedence_test() {
  assert expr("1 + 2 < 4")
    == BinOp(Lt, BinOp(Add, IntLit(1), IntLit(2)), IntLit(4))
  assert expr("-n < 0") == BinOp(Lt, Neg(Var("n", 1, 2)), IntLit(0))
  assert expr("1 + 2 == 3")
    == BinOp(EqEq, BinOp(Add, IntLit(1), IntLit(2)), IntLit(3))
}

pub fn comparison_operators_parse_test() {
  assert expr("1 < 2") == BinOp(Lt, IntLit(1), IntLit(2))
  assert expr("1 <= 2") == BinOp(LtEq, IntLit(1), IntLit(2))
  assert expr("1 > 2") == BinOp(Gt, IntLit(1), IntLit(2))
  assert expr("1 >= 2") == BinOp(GtEq, IntLit(1), IntLit(2))
  assert expr("1 == 2") == BinOp(EqEq, IntLit(1), IntLit(2))
  assert expr("1 != 2") == BinOp(NotEq, IntLit(1), IntLit(2))
}

pub fn chained_comparison_is_error_test() {
  assert error_position("1 < 2 < 3") == #(1, 7)
}

pub fn chained_comparison_error_message_test() {
  let assert Ok(tokens) = lexer.lex("1 < 2 < 3")
  let assert Error(parser.Parsing(message, line, col)) =
    parser.parse_program(tokens, [])
  assert message == "comparisons can't be chained; use case"
  assert #(line, col) == #(1, 7)
}

pub fn bool_parameter_annotation_test() {
  let assert [
    FuncDef(
      "identity",
      [FunctionParam("flag", BoolAnn)],
      FunctionBody([], BoolLit(True)),
      types.None,
      _,
      _,
    ),
  ] = parse("let identity = fn[flag: Bool] { True }")
}

// ---------- slice B: case expressions ----------

pub fn case_integer_patterns_parse_test() {
  assert expr("case 1 {\n0 -> 10\n_ -> 20\n}")
    == parser.Case(
      IntLit(1),
      [
        parser.Clause(parser.IntPat(0), FunctionBody([], IntLit(10)), 2, 1),
        parser.Clause(parser.WildPat, FunctionBody([], IntLit(20)), 3, 1),
      ],
      1,
      1,
    )
}

pub fn case_boolean_patterns_parse_test() {
  assert expr("case True {\nTrue -> 1\nFalse -> 0\n}")
    == parser.Case(
      BoolLit(True),
      [
        parser.Clause(parser.BoolPat(True), FunctionBody([], IntLit(1)), 2, 1),
        parser.Clause(parser.BoolPat(False), FunctionBody([], IntLit(0)), 3, 1),
      ],
      1,
      1,
    )
}

pub fn negative_integer_case_pattern_parse_test() {
  let assert parser.Case(
    _,
    [parser.Clause(parser.IntPat(-1), _, _, _), _],
    _,
    _,
  ) = expr("case n {\n-1 -> 5\n_ -> 6\n}")
}

pub fn case_name_pattern_parse_test() {
  let assert parser.Case(
    _,
    [_, parser.Clause(parser.NamePat("n"), _, _, _)],
    _,
    _,
  ) = expr("case n {\n0 -> 0\nn -> n + 1\n}")
}

pub fn nested_case_expression_parse_test() {
  let assert [
    FuncDef(
      "sign",
      [FunctionParam("n", IntAnn)],
      FunctionBody(
        [],
        parser.Case(
          BinOp(Lt, Var("n", _, _), IntLit(0)),
          [
            parser.Clause(
              parser.BoolPat(True),
              FunctionBody([], Neg(IntLit(1))),
              _,
              _,
            ),
            parser.Clause(
              parser.BoolPat(False),
              FunctionBody(
                [],
                parser.Case(
                  BinOp(EqEq, Var("n", _, _), IntLit(0)),
                  [
                    parser.Clause(
                      parser.BoolPat(True),
                      FunctionBody([], IntLit(0)),
                      _,
                      _,
                    ),
                    parser.Clause(
                      parser.BoolPat(False),
                      FunctionBody([], IntLit(1)),
                      _,
                      _,
                    ),
                  ],
                  _,
                  _,
                ),
              ),
              _,
              _,
            ),
          ],
          _,
          _,
        ),
      ),
      types.None,
      _,
      _,
    ),
  ] =
    parse(
      "let sign = fn[n: Int] {\ncase n < 0 {\nTrue -> -1\nFalse -> case n == 0 {\nTrue -> 0\nFalse -> 1\n}\n}\n}",
    )
}

pub fn case_can_end_last_clause_at_closing_brace_test() {
  assert expr("case 1 {\n0 -> 10\n_ -> 20}")
    == parser.Case(
      IntLit(1),
      [
        parser.Clause(parser.IntPat(0), FunctionBody([], IntLit(10)), 2, 1),
        parser.Clause(parser.WildPat, FunctionBody([], IntLit(20)), 3, 1),
      ],
      1,
      1,
    )
}

pub fn empty_case_parse_error_test() {
  let assert Ok(tokens) = lexer.lex("case 1 {\n}")
  let assert Error(parser.Parsing(message, line, col)) =
    parser.parse_program(tokens, [])
  assert message == "At least one clause is needed for a case statement"
  assert #(line, col) == #(2, 1)
}

pub fn missing_case_arrow_parse_error_test() {
  let assert Ok(tokens) = lexer.lex("case 1 {\n0 1\n}")
  let assert Error(parser.Parsing(message, line, col)) =
    parser.parse_program(tokens, [])
  assert message == "Expecting -> after `case` and its subject, found 1"
  assert #(line, col) == #(2, 3)
}

pub fn float_case_pattern_parse_error_test() {
  let assert Ok(tokens) = lexer.lex("case 1.5 {\n1.5 -> 1\n_ -> 2\n}")
  let assert Error(parser.Parsing(message, line, col)) =
    parser.parse_program(tokens, [])
  assert message
    == "Expected a number, a boolean, a `_` or a name as pattern, got 1.5"
  assert #(line, col) == #(2, 1)
}

pub fn case_block_without_final_expression_parse_error_test() {
  let assert Ok(tokens) = lexer.lex("case 1 {\n_ -> {\nlet n = 2\n}\n}")
  let assert Error(parser.Parsing(_, _, _)) = parser.parse_program(tokens, [])
}

// ---------- using variables ----------

pub fn variable_alone_test() {
  assert parse_one("x") == ExprStmt(Var("x", 1, 1))
}

pub fn variable_in_addition_test() {
  assert expr("x + 1") == BinOp(Add, Var("x", 1, 1), IntLit(1))
}

pub fn two_variables_have_their_own_positions_test() {
  // x at col 1, y at col 5
  assert expr("x * y") == BinOp(Mul, Var("x", 1, 1), Var("y", 1, 5))
}

pub fn variable_in_power_and_negation_test() {
  // - at col 1, x at col 2
  assert expr("-x ** 2") == Neg(BinOp(Pow, Var("x", 1, 2), IntLit(2)))
}

pub fn parenthesised_variable_test() {
  assert expr("(x)") == Var("x", 1, 2)
}

pub fn name_starting_with_a_keyword_is_a_variable_test() {
  assert expr("letter + 1") == BinOp(Add, Var("letter", 1, 1), IntLit(1))
}

pub fn name_with_underscore_and_digits_test() {
  assert expr("my_var_2") == Var("my_var_2", 1, 1)
}

// ---------- let statements ----------
// The line and column of a Let are those of the variable's name
// (the x in "let x = 5", col 5). If you chose the position of the `let`
// keyword instead, change the 5s below to 1s.

pub fn let_with_a_number_test() {
  assert parse_one("let x = 5") == Let("x", IntLit(5), 1, 5)
}

pub fn let_with_a_float_test() {
  assert parse_one("let pi = 3.14") == Let("pi", FloatLit(3.14), 1, 5)
}

pub fn let_with_an_expression_test() {
  assert parse_one("let z = (1 + 2) * 3")
    == Let("z", BinOp(Mul, BinOp(Add, IntLit(1), IntLit(2)), IntLit(3)), 1, 5)
}

pub fn let_using_a_variable_test() {
  // x at col 9
  assert parse_one("let y = x * 2.5")
    == Let("y", BinOp(Mul, Var("x", 1, 9), FloatLit(2.5)), 1, 5)
}

pub fn let_with_negation_test() {
  assert parse_one("let n = -5") == Let("n", Neg(IntLit(5)), 1, 5)
}

pub fn let_without_spaces_around_equals_test() {
  assert parse_one("let x=5") == Let("x", IntLit(5), 1, 5)
}

pub fn let_with_a_trailing_comment_test() {
  assert parse_one("let x = 5 # five") == Let("x", IntLit(5), 1, 5)
}

// ---------- function definitions ----------

pub fn function_definition_with_one_parameter_test() {
  let assert [
    FuncDef(
      "double",
      [FunctionParam("n", IntAnn)],
      FunctionBody([], BinOp(Mul, Var("n", _, _), IntLit(2))),
      types.None,
      _,
      _,
    ),
  ] = parse("let double = fn[n: Int] { n * 2 }")
}

pub fn function_definition_with_no_parameters_test() {
  let assert [FuncDef("one", [], FunctionBody([], IntLit(1)), types.None, _, _)] =
    parse("let one = fn[] { 1 }")
}

pub fn function_definition_with_multiple_typed_parameters_test() {
  let assert [
    FuncDef(
      "area",
      [FunctionParam("w", IntAnn), FunctionParam("h", FloatAnn)],
      FunctionBody([], BinOp(Mul, Var("w", _, _), Var("h", _, _))),
      types.None,
      _,
      _,
    ),
  ] = parse("let area = fn[w: Int, h: Float] { w * h }")
}

pub fn function_definition_with_int_return_type_test() {
  let assert [
    FuncDef(
      "area",
      [FunctionParam("w", IntAnn), FunctionParam("h", IntAnn)],
      FunctionBody([], BinOp(Mul, Var("w", _, _), Var("h", _, _))),
      types.Some(types.IntType),
      _,
      _,
    ),
  ] = parse("let area = fn[w: Int, h: Int] -> Int { w * h }")
}

pub fn function_definition_with_float_return_type_test() {
  let assert [
    FuncDef(
      "area",
      [FunctionParam("w", IntAnn), FunctionParam("h", FloatAnn)],
      FunctionBody([], BinOp(Mul, Var("w", _, _), Var("h", _, _))),
      types.Some(types.FloatType),
      _,
      _,
    ),
  ] = parse("let area = fn[w: Int, h: Float] -> Float { w * h }")
}

pub fn function_definition_with_bool_return_type_test() {
  let assert [
    FuncDef(
      "is_square",
      [FunctionParam("x", IntAnn), FunctionParam("y", IntAnn)],
      FunctionBody(
        [],
        BinOp(EqEq, BinOp(Pow, Var("x", _, _), IntLit(2)), Var("y", _, _)),
      ),
      types.Some(types.BoolType),
      _,
      _,
    ),
  ] = parse("let is_square = fn[x: Int, y: Int] -> Bool { x**2 == y }")
}

pub fn function_definition_with_local_let_and_final_expression_test() {
  let assert [
    FuncDef(
      "calculate",
      [FunctionParam("a", IntAnn)],
      FunctionBody(
        [Let("b", BinOp(Add, Var("a", _, _), IntLit(1)), _, _)],
        BinOp(Mul, Var("b", _, _), IntLit(2)),
      ),
      types.None,
      _,
      _,
    ),
  ] = parse("let calculate = fn[a: Int] {\nlet b = a + 1\nb * 2\n}")
}

// ---------- function calls ----------

pub fn function_call_with_one_argument_test() {
  let assert Call("double", [IntLit(21)], _, _) = expr("double[21]")
}

pub fn function_call_with_no_arguments_test() {
  let assert Call("one", [], _, _) = expr("one[]")
}

pub fn function_call_with_multiple_arguments_test() {
  let assert Call("area", [IntLit(5), IntLit(2)], _, _) = expr("area[5, 2]")
}

pub fn function_call_with_expression_arguments_test() {
  let assert Call(
    "f",
    [
      BinOp(Mul, IntLit(1), IntLit(2)),
      BinOp(Pow, IntLit(3), BinOp(Sub, IntLit(4), IntLit(1))),
    ],
    _,
    _,
  ) = expr("f[1 * 2, 3 ** (4 - 1)]")
}

pub fn function_call_with_identifier_arguments_test() {
  let assert Call(
    "f",
    [Var("x", _, _), BinOp(Add, Var("y", _, _), IntLit(1))],
    _,
    _,
  ) = expr("f[x, y + 1]")
}

pub fn nested_function_calls_test() {
  let assert Call("double", [Call("double", [IntLit(2)], _, _)], _, _) =
    expr("double[double[2]]")
}

pub fn function_call_as_binary_operand_test() {
  let assert BinOp(Add, Call("double", [IntLit(2)], _, _), IntLit(1)) =
    expr("double[2] + 1")
}

// ---------- whole programs ----------

pub fn empty_program_test() {
  assert parse("") == []
}

pub fn only_blank_lines_test() {
  assert parse("\n\n") == []
}

pub fn two_expression_lines_test() {
  assert parse("1\n\n2") == [ExprStmt(IntLit(1)), ExprStmt(IntLit(2))]
}

pub fn two_expressions_test() {
  assert parse("1+2\n\n3*4")
    == [
      ExprStmt(BinOp(Add, IntLit(1), IntLit(2))),
      ExprStmt(BinOp(Mul, IntLit(3), IntLit(4))),
    ]
}

pub fn leading_and_trailing_newlines_test() {
  assert parse("\n\n1\n") == [ExprStmt(IntLit(1))]
}

pub fn comment_is_ignored_test() {
  assert parse("1 # a comment") == [ExprStmt(IntLit(1))]
}

pub fn let_then_expression_test() {
  assert parse("let x = 5\nx + 1")
    == [
      Let("x", IntLit(5), 1, 5),
      ExprStmt(BinOp(Add, Var("x", 2, 1), IntLit(1))),
    ]
}

pub fn two_lets_test() {
  assert parse("let a = 1\nlet b = 2")
    == [Let("a", IntLit(1), 1, 5), Let("b", IntLit(2), 2, 5)]
}

pub fn let_using_an_earlier_let_test() {
  // second line: b at col 5, a at col 9
  assert parse("let a = 1\nlet b = a + 1")
    == [
      Let("a", IntLit(1), 1, 5),
      Let("b", BinOp(Add, Var("a", 2, 9), IntLit(1)), 2, 5),
    ]
}

pub fn blank_lines_between_statements_test() {
  assert parse("let a = 1\n\n\na")
    == [Let("a", IntLit(1), 1, 5), ExprStmt(Var("a", 4, 1))]
}

pub fn mixed_program_test() {
  assert parse("let x = 5\nlet y = x * 2.5\nx + y")
    == [
      Let("x", IntLit(5), 1, 5),
      Let("y", BinOp(Mul, Var("x", 2, 9), FloatLit(2.5)), 2, 5),
      ExprStmt(BinOp(Add, Var("x", 3, 1), Var("y", 3, 5))),
    ]
}

// ---------- errors in expressions ----------

pub fn missing_right_operand_test() {
  // "1 +": EOF is at col 4
  assert error_position("1 +") == #(1, 4)
}

pub fn missing_closing_paren_test() {
  // "(1": EOF is at col 3
  assert error_position("(1") == #(1, 3)
}

pub fn lone_closing_paren_test() {
  assert error_position(")") == #(1, 1)
}

pub fn empty_parentheses_test() {
  // "()": the ) at col 2 is where a number was expected
  assert error_position("()") == #(1, 2)
}

pub fn two_numbers_in_a_row_test() {
  // "1 2": the second number at col 3 is unexpected
  assert error_position("1 2") == #(1, 3)
}

pub fn leading_operator_test() {
  assert error_position("* 3") == #(1, 1)
}

pub fn two_operators_in_a_row_test() {
  // "1 + * 2": the * at col 5
  assert error_position("1 + * 2") == #(1, 5)
}

pub fn extra_closing_paren_test() {
  // "1 + 2)": the ) at col 6
  assert error_position("1 + 2)") == #(1, 6)
}

pub fn missing_closing_paren_before_other_token_test() {
  // "(1 2)": the 2 at col 4 where ")" was expected
  assert error_position("(1 2)") == #(1, 4)
}

pub fn dangling_power_test() {
  // "2 **": EOF at col 5
  assert error_position("2 **") == #(1, 5)
}

pub fn lone_minus_test() {
  // "-": EOF at col 2
  assert error_position("-") == #(1, 2)
}

pub fn error_on_second_line_test() {
  // "1\n2 +": EOF is on line 2, col 4
  assert error_position("1\n2 +") == #(2, 4)
}

// ---------- errors in let statements ----------

pub fn let_alone_test() {
  // "let": expected a name, found EOF at col 4
  assert error_position("let") == #(1, 4)
}

pub fn let_without_a_name_test() {
  // "let = 5": the = at col 5 is where a name was expected
  assert error_position("let = 5") == #(1, 5)
}

pub fn let_with_a_number_as_name_test() {
  // "let 5 = 1": the 5 at col 5
  assert error_position("let 5 = 1") == #(1, 5)
}

pub fn let_with_a_keyword_as_name_test() {
  // "let let = 1": the second let at col 5
  assert error_position("let let = 1") == #(1, 5)
}

pub fn let_without_equals_at_end_test() {
  // "let x": expected =, found EOF at col 6
  assert error_position("let x") == #(1, 6)
}

pub fn let_with_something_else_instead_of_equals_test() {
  // "let x 5": the 5 at col 7
  assert error_position("let x 5") == #(1, 7)
}

pub fn let_without_expression_test() {
  // "let x =": EOF at col 8
  assert error_position("let x =") == #(1, 8)
}

pub fn let_with_a_broken_expression_test() {
  // "let x = * 3": the * at col 9
  assert error_position("let x = * 3") == #(1, 9)
}

pub fn let_followed_by_a_second_number_test() {
  // "let x = 1 2": the 2 at col 11
  assert error_position("let x = 1 2") == #(1, 11)
}

pub fn two_statements_on_one_line_test() {
  // "let x = 1 let y = 2": the second let at col 11
  assert error_position("let x = 1 let y = 2") == #(1, 11)
}

pub fn equals_without_let_test() {
  // "x = 5": the = at col 3 is unexpected after the expression x
  assert error_position("x = 5") == #(1, 3)
}

pub fn error_in_a_let_on_the_second_line_test() {
  // "let a = 1\nlet b =": EOF on line 2, col 8
  assert error_position("let a = 1\nlet b =") == #(2, 8)
}

// ----------- errors in functions ----------------

pub fn unsupported_return_type_test() {
  let assert Ok(tokens) =
    lexer.lex("let is_square = fn[x: Int, y: Int] -> Boolean { x**2 == y }")
  let assert Error(parser.Parsing(message: message, line: line, col: col)) =
    parser.parse_program(tokens, [])
  assert line == 1
  assert col == 39
  assert message == "Unknown type annotation: Boolean"
}

pub fn factorial_function_definition_and_call_parse_test() {
  let assert [
    FuncDef(
      "fact",
      [FunctionParam("n", IntAnn)],
      FunctionBody(
        [],
        parser.Case(
          Var("n", _, _),
          [
            parser.Clause(parser.IntPat(0), FunctionBody([], IntLit(1)), _, _),
            parser.Clause(
              parser.WildPat,
              FunctionBody(
                [],
                BinOp(
                  Mul,
                  Var("n", _, _),
                  Call("fact", [BinOp(Sub, Var("n", _, _), IntLit(1))], _, _),
                ),
              ),
              _,
              _,
            ),
          ],
          _,
          _,
        ),
      ),
      types.Some(types.IntType),
      _,
      _,
    ),
    ExprStmt(Call("fact", [IntLit(5)], _, _)),
  ] =
    parse(
      "let fact = fn[n: Int] -> Int {\ncase n {\n0 -> 1\n_ -> n * fact[n - 1]\n}\n}\nfact[5]",
    )
}

pub fn zero_argument_function_return_annotation_parses_test() {
  let assert [
    FuncDef(
      "always_true",
      [],
      FunctionBody([], BoolLit(True)),
      types.Some(types.BoolType),
      _,
      _,
    ),
  ] = parse("let always_true = fn[] -> Bool { True }")
}

pub fn string_literal_expression_parses_decoded_escapes_test() {
  assert expr("\"say \\\"hi\\\"\\n\"") == parser.StringLit("say \"hi\"\n")
}

pub fn string_literal_pattern_parses_decoded_escapes_test() {
  let assert parser.Case(
    _,
    [
      parser.Clause(parser.StringPat("first\n"), _, _, _),
      parser.Clause(parser.WildPat, _, _, _),
    ],
    _,
    _,
  ) = expr("case text {\n\"first\\n\" -> \"matched\"\n_ -> \"other\"\n}")
}

pub fn string_parameter_and_return_annotations_parse_test() {
  let assert [
    FuncDef(
      "echo",
      [FunctionParam("text", parser.StringAnn)],
      FunctionBody([], Var("text", _, _)),
      types.Some(types.StringType),
      _,
      _,
    ),
  ] = parse("let echo = fn[text: String] -> String { text }")
}

pub fn import_alias_and_qualified_call_parse_test() {
  let assert [
    parser.ImportDecl("std.string", "string", _, _),
    ExprStmt(QualifiedCall(
      "string",
      "length",
      [parser.StringLit("hello")],
      _,
      _,
    )),
  ] = parse("import std.string as string\nstring.length[\"hello\"]")
}

pub fn import_can_be_final_statement_without_newline_test() {
  let assert [parser.ImportDecl("std.string", "string", _, _)] =
    parse("import std.string as string")
}
