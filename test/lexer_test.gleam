import gleam/list
import gleam/result
import gleam/string
import gleeunit
import toylang/lexer.{
  Arrow, AsImport, Boolean, Case, Dot, EOF, Eq, EqEq, FloatNum, Gt, GtEq, Ident,
  Import, IntNum, LParen, Let, Lt, LtEq, Minus, Newline, NotEq, Percent, Plus,
  RParen, Slash, SlashSlash, Star, StarStar,
}

pub fn main() -> Nil {
  gleeunit.main()
}

// read_number tests

pub fn read_number_base_inputs_test() {
  let test_cases = [
    #(["1"], lexer.Token(kind: lexer.IntNum(1), line: 1, col: 1)),
    #(["1", ".", "2"], lexer.Token(kind: lexer.FloatNum(1.2), col: 1, line: 1)),
    #(["1", "1"], lexer.Token(kind: lexer.IntNum(11), line: 1, col: 1)),
    #(
      ["2", "1", ".", "2"],
      lexer.Token(kind: lexer.FloatNum(21.2), col: 1, line: 1),
    ),
  ]
  test_cases
  |> list.each(fn(x) {
    let res = lexer.read_number(x.0, 1, 1)
    case res {
      Error(e) -> {
        echo e.message
        panic
      }
      Ok(#(t, _, _)) -> {
        assert x.1 == t
      }
    }
  })
}

pub fn read_number_errors_on_empty_digits_test() {
  let res = lexer.read_number([], 1, 1)
  assert result.unwrap_error(
      res,
      lexer.LexError(message: "expecting an error", line: 1, col: 1),
    ).message
    == "Could not parse digits as integer"
}

pub fn read_number_errors_on_point_after_integer_test() {
  let res = lexer.read_number(["5", "3", "."], 1, 1)
  let err =
    result.unwrap_error(
      res,
      lexer.LexError(message: "expecting an error", line: 1, col: 1),
    )
  assert err.message
    == "Integer number cannot be followed by a dot with no digits after it"
  assert err.line == 1
  assert err.col == 3
}

pub fn read_number_reads_trailing_zeros_test() {
  let res = lexer.read_number(["0", "0", "7"], 1, 1)
  case res {
    Error(err) -> {
      echo err.message
      panic
    }
    Ok(#(t, _, c)) -> {
      assert t == lexer.Token(kind: lexer.IntNum(7), line: 1, col: 1)
      assert c == 3
    }
  }
}

pub fn read_number_returns_correct_rest_on_int_test() {
  let res = lexer.read_number(["7", "4", "1", "+", "5", "1", "8"], 1, 1)
  case res {
    Error(err) -> {
      echo err.message
      panic
    }
    Ok(#(t, rest, c)) -> {
      assert t == lexer.Token(kind: lexer.IntNum(741), line: 1, col: 1)
      assert c == 3
      assert rest == ["+", "5", "1", "8"]
    }
  }
}

pub fn read_number_returns_correct_rest_on_float_test() {
  let res = lexer.read_number(["7", ".", "1", "3", "*", "5", ".", "8"], 1, 1)
  case res {
    Error(err) -> {
      echo err.message
      panic
    }
    Ok(#(t, rest, c)) -> {
      assert t == lexer.Token(kind: lexer.FloatNum(7.13), line: 1, col: 1)
      assert c == 4
      assert rest == ["*", "5", ".", "8"]
    }
  }
}

// ---------- is_valid_variable_name ----------

pub fn valid_variable_names_test() {
  let cases = [
    "_hello" |> string.to_graphemes,
    "s_1omething3" |> string.to_graphemes,
    "onlyletters" |> string.to_graphemes,
    ["_"],
    ["_", "_"],
    "_123" |> string.to_graphemes,
  ]

  assert cases |> list.all(lexer.is_valid_variable_name)
}

pub fn invalid_variable_names_test() {
  let cases = [
    "1_hello" |> string.to_graphemes,
    "-something" |> string.to_graphemes,
    "with space" |> string.to_graphemes,
    ["#"],
    ["玩", "具"],
    "_12\t3" |> string.to_graphemes,
    "with\rp" |> string.to_graphemes,
  ]

  assert cases |> list.all(fn(x) { !lexer.is_valid_variable_name(x) })
}

// ---------- helpers ----------

// Lex and keep only the token kinds (ignores line/col).
fn kinds(source: String) -> List(lexer.TokenKind) {
  let assert Ok(tokens) = lexer.lex(source)
  list.map(tokens, fn(token) { token.kind })
}

// Lex and keep only the (line, col) of every token.
fn positions(source: String) -> List(#(Int, Int)) {
  let assert Ok(tokens) = lexer.lex(source)
  list.map(tokens, fn(token) { #(token.line, token.col) })
}

// Lex something that must fail, and return where the error is.
fn error_position(source: String) -> #(Int, Int) {
  let assert Error(error) = lexer.lex(source)
  #(error.line, error.col)
}

// ---------- basic tokens ----------

pub fn empty_input_test() {
  assert kinds("") == [EOF]
}

pub fn single_int_test() {
  assert kinds("1") == [IntNum(1), EOF]
}

pub fn addition_test() {
  assert kinds("1+2") == [IntNum(1), Plus, IntNum(2), EOF]
}

pub fn all_single_char_tokens_test() {
  assert kinds("+ - * / % ( )")
    == [Plus, Minus, Star, Slash, Percent, LParen, RParen, EOF]
}

pub fn import_keywords_and_module_separator_test() {
  assert kinds("import std.string as string")
    == [
      Import,
      Ident("std"),
      Dot,
      Ident("string"),
      AsImport,
      Ident("string"),
      EOF,
    ]
}

// ---------- two-character operators ----------

pub fn power_test() {
  assert kinds("2**3") == [IntNum(2), StarStar, IntNum(3), EOF]
}

pub fn floor_division_test() {
  assert kinds("7//2") == [IntNum(7), SlashSlash, IntNum(2), EOF]
}

pub fn longest_match_test() {
  assert kinds("* ** / //") == [Star, StarStar, Slash, SlashSlash, EOF]
}

// ---------- slice A: booleans and comparisons ----------

pub fn bool_keywords_test() {
  assert kinds("True False") == [Boolean(True), Boolean(False), EOF]
}

pub fn comparison_operators_test() {
  assert kinds("1 <= 2") == [IntNum(1), LtEq, IntNum(2), EOF]
  assert kinds("a == b") == [Ident("a"), EqEq, Ident("b"), EOF]
  assert kinds("< <= > >= == !=") == [Lt, LtEq, Gt, GtEq, EqEq, NotEq, EOF]
}

pub fn lone_equals_remains_assignment_test() {
  assert kinds("let x = 1") == [Let, Ident("x"), Eq, IntNum(1), EOF]
}

pub fn lone_bang_is_error_test() {
  let assert Error(error) = lexer.lex("!")
  assert error.message == "Expecting '=' after, found nothing"
  assert #(error.line, error.col) == #(1, 2)
}

pub fn bang_followed_by_other_character_is_error_test() {
  let assert Error(error) = lexer.lex("!x")
  assert error.message == "Expecting '=' after, found x"
  assert #(error.line, error.col) == #(1, 2)
}

// ---------- slice B: case ----------

pub fn case_keyword_test() {
  assert kinds("case casework") == [Case, Ident("casework"), EOF]
}

pub fn arrow_token_test() {
  assert kinds("n -> 0") == [Ident("n"), Arrow, IntNum(0), EOF]
}

pub fn minus_before_number_is_unchanged_test() {
  assert kinds("1 - 2") == [IntNum(1), Minus, IntNum(2), EOF]
}

pub fn minus_followed_by_non_arrow_is_unchanged_test() {
  assert kinds("-x") == [Minus, Ident("x"), EOF]
}

// ---------- numbers ----------

pub fn float_test() {
  assert kinds("3.14") == [FloatNum(3.14), EOF]
}

pub fn leading_zeros_test() {
  assert kinds("007") == [IntNum(7), EOF]
}

pub fn multi_digit_numbers_test() {
  assert kinds("12 3.5") == [IntNum(12), FloatNum(3.5), EOF]
}

pub fn whole_expression_test() {
  assert kinds("1 + 2.5 * (3 ** 2)")
    == [
      IntNum(1),
      Plus,
      FloatNum(2.5),
      Star,
      LParen,
      IntNum(3),
      StarStar,
      IntNum(2),
      RParen,
      EOF,
    ]
}

// ---------- whitespace, newlines, comments ----------

pub fn spaces_and_tabs_are_ignored_test() {
  assert kinds("1 \t +   2") == [IntNum(1), Plus, IntNum(2), EOF]
}

pub fn newline_test() {
  assert kinds("1\n\n2") == [IntNum(1), Newline, Newline, IntNum(2), EOF]
}

pub fn windows_line_endings_test() {
  assert kinds("1\r\n2") == [IntNum(1), Newline, IntNum(2), EOF]
}

pub fn r_and_tab_test() {
  assert kinds("1\r\t2") == [IntNum(1), IntNum(2), EOF]
}

pub fn only_comment_test() {
  assert kinds("# only comment") == [EOF]
}

pub fn comment_keeps_newline_test() {
  assert kinds("1 # hi\n2") == [IntNum(1), Newline, IntNum(2), EOF]
}

pub fn comment_before_unix_line_ending_test() {
  // 1=col 1, newline=col 7, then the 2 on line 2 (not line 3)
  assert positions("1 # hi\n2") == [#(1, 1), #(1, 7), #(2, 1), #(2, 2)]
}

pub fn comment_before_windows_line_ending_test() {
  // "\r\n" is one grapheme and must also end the comment
  assert kinds("1 # hi\r\n2") == [IntNum(1), Newline, IntNum(2), EOF]
}

pub fn comment_before_windows_line_ending_positions_test() {
  assert positions("1 # hi\r\n2") == [#(1, 1), #(1, 7), #(2, 1), #(2, 2)]
}

pub fn comment_at_end_of_input_test() {
  // EOF stays on the same line, right after the comment
  assert positions("1 # hi") == [#(1, 1), #(1, 7)]
}

// ---------- strings ----------

pub fn lex_simple_string_test() {
  assert kinds("\"test\"") == [lexer.Str("test"), lexer.EOF]
}

pub fn lex_escaped_string_test() {
  assert kinds("\"test with\\nescaped\\tchars and \\\\ \\r\"")
    == [lexer.Str("test with\nescaped\tchars and \\ \r"), lexer.EOF]
}

pub fn lex_escaped_quote_in_string_test() {
  assert kinds("\"say \\\"hi\\\"\"") == [lexer.Str("say \"hi\""), lexer.EOF]
}

pub fn lex_commented_string_test() {
  assert kinds("\"this is a hash: #\"")
    == [lexer.Str("this is a hash: #"), lexer.EOF]
}

pub fn lex_unescaped_line_break_in_string_is_error_test() {
  let assert Error(lexer.LexError(message, line, col)) =
    lexer.lex("\"line 1\nline 2\"")
  assert message == "Unescaped pattern in string"
  assert line == 1
  assert col == 9
}

pub fn lex_string_positions_test() {
  assert positions("\"test\"") == [#(1, 6), #(1, 7)]
}

pub fn lex_escaped_string_positions_test() {
  assert positions("\"test with\\nescaped\\tchars and \\\\ \\r\"")
    == [#(1, 37), #(1, 38)]
}

pub fn lex_unterminated_string_error_test() {
  let assert Error(lexer.LexError(message, line, col)) = lexer.lex("\"test")
  assert message == "Unexpected end of string"
  assert line == 1
  assert col == 6
}

pub fn lex_unsupported_escape_in_string_error_test() {
  let assert Error(lexer.LexError(message, line, col)) =
    lexer.lex("\"test\\q\"")
  assert message == "Unsupported escape pattern"
  assert line == 1
  assert col == 6
}

// ---------- positions ----------

pub fn columns_on_one_line_test() {
  // "12 + 3": 12 starts at col 1, + at col 4, 3 at col 6, EOF at col 7
  assert positions("12 + 3") == [#(1, 1), #(1, 4), #(1, 6), #(1, 7)]
}

pub fn line_numbers_test() {
  // "+\n-": + at (1,1), newline at (1,2), - at (2,1), EOF at (2,2)
  assert positions("+\n-") == [#(1, 1), #(1, 2), #(2, 1), #(2, 2)]
}

// ---------- errors ----------

pub fn unknown_character_test() {
  assert error_position("1 @ 2") == #(1, 3)
}

pub fn unknown_character_on_second_line_test() {
  assert error_position("1\n 2 $") == #(2, 4)
}

pub fn trailing_dot_is_error_test() {
  // "5." : the error points at the dot
  assert error_position("5.") == #(1, 2)
}

pub fn trailing_dot_before_operator_test() {
  assert error_position("5.+3") == #(1, 2)
}

pub fn leading_dot_is_a_module_separator_token_test() {
  assert kinds(".5") == [Dot, IntNum(5), EOF]
}

pub fn dot_after_a_float_is_a_module_separator_token_test() {
  assert kinds("1.2.3") == [FloatNum(1.2), Dot, IntNum(3), EOF]
}
