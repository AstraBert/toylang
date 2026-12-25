import gleam/list
import gleam/result
import gleam/string
import toylang/lexer
import toylang/types

/// Supported binary operation
/// for ToyLang
pub type BinaryOp {
  Add
  Sub
  Mul
  Div
  FloorDiv
  Pow
  Mod
  EqEq
  NotEq
  GtEq
  Gt
  LtEq
  Lt
}

pub type TypeAnnotation {
  IntAnn
  FloatAnn
  BoolAnn
  StringAnn
}

pub type FunctionParam {
  FunctionParam(name: String, annotation: TypeAnnotation)
}

pub type FunctionBody {
  FunctionBody(lets: List(Stmt), final: Expr)
}

pub type Pattern {
  IntPat(Int)
  BoolPat(Bool)
  StringPat(String)
  WildPat
  NamePat(String)
}

pub type Clause {
  Clause(pattern: Pattern, body: FunctionBody, line: Int, col: Int)
}

/// AST for ToyLang
pub type Expr {
  /// Integer Literal
  IntLit(Int)
  /// Float Literal
  FloatLit(Float)
  /// Bool Literal
  BoolLit(Bool)
  /// String Literal
  StringLit(String)
  /// Negated expression (uses unary '-')
  Neg(Expr)
  /// Binary operation
  BinOp(BinaryOp, Expr, Expr)
  /// Variable declaration (name, line, col)
  Var(String, Int, Int)
  /// Function call (name, arguments, line, col)
  Call(String, List(Expr), Int, Int)
  /// Qualified function call (module name, function name, arguments, line, col)
  QualifiedCall(String, String, List(Expr), Int, Int)
  /// A case expression for pattern matching and conditionals (subject, clauses, line, col)
  Case(Expr, List(Clause), Int, Int)
}

pub type Stmt {
  /// An expression statement
  ExprStmt(Expr)
  /// A variable assignment statement (name, expression, line, column)
  Let(String, Expr, Int, Int)
  /// A function declaration statement (name, parameters, body, return_type, line, column)
  FuncDef(
    String,
    List(FunctionParam),
    FunctionBody,
    types.Option(types.ToyType),
    Int,
    Int,
  )
  /// An import declaration (import string, alias, line, column)
  ImportDecl(String, String, Int, Int)
}

/// Parsing error
pub type ParseError {
  Parsing(message: String, line: Int, col: Int)
  Empty
}

fn type_annotation_from_string(
  s: String,
  line: Int,
  col: Int,
) -> Result(TypeAnnotation, ParseError) {
  case s {
    "Int" -> Ok(IntAnn)
    "Float" -> Ok(FloatAnn)
    "Bool" -> Ok(BoolAnn)
    "String" -> Ok(StringAnn)
    _ ->
      Error(Parsing(
        message: "Unknown type annotation: " <> s,
        line: line,
        col: col,
      ))
  }
}

pub fn type_annotation_to_type(tp: TypeAnnotation) -> types.ToyType {
  case tp {
    IntAnn -> types.IntType
    FloatAnn -> types.FloatType
    BoolAnn -> types.BoolType
    StringAnn -> types.StringType
  }
}

pub fn type_annotation_to_string(tp: TypeAnnotation) -> String {
  case tp {
    IntAnn -> "Int"
    FloatAnn -> "Float"
    BoolAnn -> "Bool"
    StringAnn -> "String"
  }
}

pub fn parse_import(
  tokens: List(lexer.Token),
  import_str: String,
  alias: types.Option(String),
) -> Result(#(Stmt, List(lexer.Token)), ParseError) {
  case tokens {
    [] -> Error(Empty)
    [lexer.Token(kind: lexer.Newline, line: l, col: c), ..rest] -> {
      case import_str {
        "" ->
          Error(Parsing(message: "Import statement is empty", line: l, col: c))
        _ -> {
          case import_str |> string.ends_with(".") {
            False -> {
              case alias |> types.is_some {
                True ->
                  Ok(#(
                    ImportDecl(
                      import_str,
                      alias |> types.unsafe_unwrap_option,
                      l,
                      c,
                    ),
                    rest,
                  ))
                False ->
                  Error(Parsing(
                    message: "Import " <> import_str <> " is missing an alias",
                    line: l,
                    col: c,
                  ))
              }
            }
            True ->
              Error(Parsing(
                "Imported module name cannot end in `.`",
                line: l,
                col: c,
              ))
          }
        }
      }
    }
    [lexer.Token(kind: lexer.Ident(s), line: _, col: _), ..rest] -> {
      let import_str = import_str <> s
      parse_import(rest, import_str, alias)
    }
    [lexer.Token(kind: lexer.Dot, line: _, col: _), ..rest] -> {
      let import_str = import_str <> "."
      parse_import(rest, import_str, alias)
    }
    [lexer.Token(kind: lexer.AsImport, line: _, col: _), ..rest] -> {
      case rest {
        [] -> Error(Empty)
        [
          lexer.Token(kind: lexer.Ident(a), line: _, col: _),
          lexer.Token(kind: lexer.Newline, line: l, col: c),
          ..more
        ] ->
          case import_str {
            "" ->
              Error(Parsing(
                message: "Import statement is empty, but an alias is provided",
                line: l,
                col: c,
              ))
            _ -> {
              case import_str |> string.ends_with(".") {
                False -> Ok(#(ImportDecl(import_str, a, l, c), more))
                True ->
                  Error(Parsing(
                    "Imported module name cannot end in `.`",
                    line: l,
                    col: c,
                  ))
              }
            }
          }
        [first, ..] ->
          Error(Parsing(
            message: "Unexpected token "
              <> first.kind |> lexer.to_string
              <> ". Expecting the alias name and a newline after `as`",
            line: first.line,
            col: first.col,
          ))
      }
    }
    [first, ..] ->
      Error(Parsing(
        message: "Unexpected token "
          <> first.kind |> lexer.to_string
          <> " in import statement",
        line: first.line,
        col: first.col,
      ))
  }
}

pub fn parse_power(
  tokens: List(lexer.Token),
) -> Result(#(Expr, List(lexer.Token)), ParseError) {
  use #(base, rest) <- result.try(parse_atom(tokens))
  case rest {
    [lexer.Token(kind: lexer.StarStar, line: _, col: _), ..other] -> {
      use #(exponent, other_rest) <- result.try(parse_unary(other))
      Ok(#(BinOp(Pow, base, exponent), other_rest))
    }
    _ -> Ok(#(base, rest))
  }
}

pub fn parse_unary(
  tokens: List(lexer.Token),
) -> Result(#(Expr, List(lexer.Token)), ParseError) {
  case tokens {
    [lexer.Token(kind: lexer.Minus, col: _, line: _), ..rest] -> {
      use #(operand, other) <- result.try(parse_unary(rest))
      Ok(#(Neg(operand), other))
    }
    _ -> parse_power(tokens)
  }
}

pub fn parse_call_args(
  tokens: List(lexer.Token),
  args: List(Expr),
) -> Result(#(List(Expr), List(lexer.Token), Int, Int), ParseError) {
  case tokens {
    [lexer.Token(kind: lexer.RSquare, line: l, col: c), ..rest] ->
      Ok(#(args, rest, l, c))
    [lexer.Token(kind: lexer.Comma, line: _, col: _), ..rest] ->
      parse_call_args(rest, args)
    _ -> {
      use #(expr, more) <- result.try(parse_sum(tokens))
      let args = args |> list.append([expr])
      parse_call_args(more, args)
    }
  }
}

pub fn parse_atom(
  tokens: List(lexer.Token),
) -> Result(#(Expr, List(lexer.Token)), ParseError) {
  case tokens {
    [] -> Error(Empty)
    [first, ..rest] -> {
      case first.kind {
        lexer.Ident(n) -> {
          case rest {
            [lexer.Token(kind: lexer.LSquare, line: _, col: _), ..other] -> {
              use #(args, more, line, col) <- result.try(
                parse_call_args(other, []),
              )
              Ok(#(Call(n, args, line, col), more))
            }
            [
              lexer.Token(kind: lexer.Dot, line: _, col: _),
              lexer.Token(kind: lexer.Ident(f), line: _, col: _),
              ..other
            ] -> {
              use #(args, more, line, col) <- result.try(
                parse_call_args(other, []),
              )
              Ok(#(QualifiedCall(n, f, args, line, col), more))
            }
            _ -> Ok(#(Var(n, first.line, first.col), rest))
          }
        }
        lexer.IntNum(n) -> Ok(#(IntLit(n), rest))
        lexer.FloatNum(n) -> Ok(#(FloatLit(n), rest))
        lexer.Boolean(b) -> Ok(#(BoolLit(b), rest))
        lexer.Str(s) -> Ok(#(StringLit(s), rest))
        lexer.Case -> parse_case(rest, first.line, first.col)
        lexer.LParen -> {
          use #(inner, rest) <- result.try(parse_sum(rest))
          case rest {
            [lexer.Token(kind: lexer.RParen, line: _, col: _), ..other_rest] ->
              Ok(#(inner, other_rest))
            _ -> {
              let first = rest |> list.first
              case first {
                Ok(l) ->
                  Error(Parsing(
                    message: "Expected ')'",
                    line: l.line,
                    col: l.col,
                  ))
                Error(Nil) -> Error(Empty)
              }
            }
          }
        }
        _ ->
          Error(Parsing(
            message: "Expected a number or a '(', found "
              <> lexer.to_string(first.kind),
            col: first.col,
            line: first.line,
          ))
      }
    }
  }
}

fn expect_ident(
  tokens: List(lexer.Token),
) -> Result(#(String, Int, Int, List(lexer.Token)), ParseError) {
  case tokens {
    [lexer.Token(kind: lexer.Ident(x), line: l, col: c), ..rest] -> {
      Ok(#(x, l, c, rest))
    }
    [other, ..] ->
      Error(Parsing(
        message: "Unexpected token after 'let' (expecting variable declaration): "
          <> other.kind |> lexer.to_string,
        col: other.col,
        line: other.line,
      ))
    [] -> Error(Empty)
  }
}

fn expect_eq(
  tokens: List(lexer.Token),
) -> Result(List(lexer.Token), ParseError) {
  case tokens {
    [lexer.Token(kind: lexer.Eq, line: _, col: _), ..rest] -> {
      Ok(rest)
    }
    [other, ..] ->
      Error(Parsing(
        message: "Unexpected token after 'let' and variable declaration (expecting '='): "
          <> other.kind |> lexer.to_string,
        col: other.col,
        line: other.line,
      ))
    [] -> Error(Empty)
  }
}

pub fn parse_stmt(
  tokens: List(lexer.Token),
) -> Result(#(Stmt, List(lexer.Token)), ParseError) {
  case tokens {
    [] -> Error(Empty)
    [first, ..rest] -> {
      case first.kind {
        lexer.Let -> {
          use #(name, line, col, other) <- result.try(expect_ident(rest))
          use more_rest <- result.try(expect_eq(other))
          case more_rest {
            [lexer.Token(kind: lexer.Fn, line: l, col: c), ..fn_rest] -> {
              use #(fn_def, rest_rest) <- result.try(parse_func_def_after_name(
                name,
                l,
                c,
                fn_rest,
              ))
              Ok(#(fn_def, rest_rest))
            }
            _ -> {
              use #(expr, final_rest) <- result.try(parse_expr(more_rest))
              Ok(#(Let(name, expr, line, col), final_rest))
            }
          }
        }
        lexer.Import -> {
          use #(imp_def, more) <- result.try(parse_import(rest, "", types.None))
          Ok(#(imp_def, more))
        }
        _ -> {
          use #(expr, more) <- result.try(parse_expr(tokens))
          Ok(#(ExprStmt(expr), more))
        }
      }
    }
  }
}

pub fn parse_func_def_after_name(
  name: String,
  line: Int,
  col: Int,
  tokens: List(lexer.Token),
) -> Result(#(Stmt, List(lexer.Token)), ParseError) {
  case tokens {
    [lexer.Token(kind: lexer.LSquare, line: _, col: _), ..rest] -> {
      case rest {
        [lexer.Token(kind: lexer.RSquare, line: _, col: _), ..other] -> {
          use #(ret_type, ret_other) <- result.try(get_return_type_if_exist(
            other,
          ))
          case ret_other {
            [lexer.Token(kind: lexer.LBrace, line: _, col: _), ..more] -> {
              use #(lets, final, more_more) <- result.try(parse_block(more, []))
              Ok(#(
                FuncDef(
                  name,
                  [],
                  FunctionBody(lets, types.unsafe_unwrap_option(final)),
                  ret_type,
                  line,
                  col,
                ),
                more_more,
              ))
            }
            [first, ..] ->
              Error(Parsing(
                message: "Expecting '{' for function body definition, found "
                  <> first.kind |> lexer.to_string,
                line: first.line,
                col: first.col,
              ))
            [] -> Error(Empty)
          }
        }
        _ -> {
          use #(params, other) <- result.try(parse_parameters(rest, []))
          use #(ret_type, ret_other) <- result.try(get_return_type_if_exist(
            other,
          ))
          case ret_other {
            [lexer.Token(kind: lexer.LBrace, line: _, col: _), ..more] -> {
              use #(lets, final, more_more) <- result.try(parse_block(more, []))
              Ok(#(
                FuncDef(
                  name,
                  params,
                  FunctionBody(lets, types.unsafe_unwrap_option(final)),
                  ret_type,
                  line,
                  col,
                ),
                more_more,
              ))
            }
            [first, ..] ->
              Error(Parsing(
                message: "Expecting '{' for function body definition, found "
                  <> first.kind |> lexer.to_string,
                line: first.line,
                col: first.col,
              ))
            [] -> Error(Empty)
          }
        }
      }
    }
    [first, ..] ->
      Error(Parsing(
        message: "Unexpected token after function definition: "
          <> lexer.to_string(first.kind),
        line: first.line,
        col: first.col,
      ))
    [] -> Error(Empty)
  }
}

pub fn parse_block(
  tokens: List(lexer.Token),
  lets: List(Stmt),
) -> Result(#(List(Stmt), types.Option(Expr), List(lexer.Token)), ParseError) {
  case tokens {
    [lexer.Token(kind: lexer.Newline, line: _, col: _), ..rest] -> {
      parse_block(rest, lets)
    }
    [lexer.Token(kind: lexer.Let, line: _, col: _), ..] -> {
      use #(stmt, more) <- result.try(parse_stmt(tokens))
      let lets = lets |> list.append([stmt])
      parse_block(more, lets)
    }
    [_, ..] -> {
      use #(expr, more) <- result.try(parse_expr(tokens))
      let #(_, new_tokens) =
        more |> list.split_while(fn(x) { x.kind == lexer.Newline })
      case new_tokens {
        [lexer.Token(kind: lexer.RBrace, line: _, col: _), ..final_tokens] -> {
          Ok(#(lets, types.Some(expr), final_tokens))
        }
        [first, ..] ->
          Error(Parsing(
            "Expecting '}' to close the function body, found "
              <> first.kind |> lexer.to_string,
            line: first.line,
            col: first.col,
          ))
        [] -> Error(Empty)
      }
    }
    [] -> Error(Empty)
  }
}

pub fn parse_parameters(
  tokens: List(lexer.Token),
  params: List(FunctionParam),
) -> Result(#(List(FunctionParam), List(lexer.Token)), ParseError) {
  case tokens {
    [lexer.Token(kind: lexer.RSquare, line: _, col: _), ..rest] -> {
      Ok(#(params, rest))
    }
    [
      lexer.Token(kind: lexer.Ident(x), line: _, col: _),
      lexer.Token(kind: lexer.Colon, line: _, col: _),
      lexer.Token(kind: lexer.Ident(ann), line: annline, col: anncol),
      ..rest
    ] -> {
      use annotation <- result.try(type_annotation_from_string(
        ann,
        annline,
        anncol,
      ))
      let params = params |> list.append([FunctionParam(x, annotation)])
      parse_parameters(rest, params)
    }
    [lexer.Token(kind: lexer.Comma, line: _, col: _), ..rest] ->
      parse_parameters(rest, params)
    [first, ..] ->
      Error(Parsing(
        "Expecting a parameter name, found " <> first.kind |> lexer.to_string,
        col: first.col,
        line: first.line,
      ))
    [] -> Error(Empty)
  }
}

fn expect_token(
  tokens: List(lexer.Token),
  token: lexer.TokenKind,
) -> Result(List(lexer.Token), ParseError) {
  case tokens {
    [first, ..rest] -> {
      case first.kind == token {
        True -> Ok(rest)
        False ->
          Error(Parsing(
            "Expecting "
              <> token |> lexer.to_string
              <> " after `case` and its subject, found "
              <> first.kind |> lexer.to_string,
            first.line,
            first.col,
          ))
      }
    }
    [] -> Error(Empty)
  }
}

fn get_return_type_if_exist(
  tokens: List(lexer.Token),
) -> Result(#(types.Option(types.ToyType), List(lexer.Token)), ParseError) {
  case tokens {
    [
      lexer.Token(kind: lexer.Arrow, line: _, col: _),
      lexer.Token(kind: lexer.Ident(ann), line: l, col: c),
      ..rest
    ] -> {
      use annot <- result.try(type_annotation_from_string(ann, l, c))
      let tp = type_annotation_to_type(annot)
      Ok(#(types.Some(tp), rest))
    }
    _ -> Ok(#(types.None, tokens))
  }
}

fn parse_clauses(
  tokens: List(lexer.Token),
  clauses: List(Clause),
) -> Result(#(List(Clause), List(lexer.Token)), ParseError) {
  case tokens {
    [lexer.Token(kind: lexer.RBrace, line: l, col: c), ..rest] -> {
      case clauses |> list.is_empty {
        True ->
          Error(Parsing(
            "At least one clause is needed for a case statement",
            l,
            c,
          ))
        False -> Ok(#(clauses, rest))
      }
    }
    [lexer.Token(kind: lexer.Newline, line: _, col: _), ..rest] -> {
      parse_clauses(rest, clauses)
    }
    _ -> {
      use #(pattern, p_l, p_c, other) <- result.try(parse_pattern(tokens))
      use more_other <- result.try(expect_token(other, lexer.Arrow))
      use #(body, more_rest) <- result.try(parse_clause_body(more_other))
      // we already account for the presence of RBrace in parse_block,
      // so here we just need to check a NewLine
      let clauses = clauses |> list.append([Clause(pattern, body, p_l, p_c)])
      case expect_token(more_rest, lexer.Newline) {
        Ok(final_rest) -> parse_clauses(final_rest, clauses)
        Error(_) -> {
          use final_rest <- result.try(expect_token(more_rest, lexer.RBrace))
          case clauses |> list.is_empty {
            True ->
              Error(Parsing(
                "At least one clause is needed for a case statement",
                p_l,
                p_c,
              ))
            False -> Ok(#(clauses, final_rest))
          }
        }
      }
    }
  }
}

fn parse_clause_body(
  tokens: List(lexer.Token),
) -> Result(#(FunctionBody, List(lexer.Token)), ParseError) {
  case tokens {
    [lexer.Token(kind: lexer.LBrace, line: _, col: _), ..rest] -> {
      use #(lets, final, more) <- result.try(parse_block(rest, []))
      Ok(#(FunctionBody(lets, types.unsafe_unwrap_option(final)), more))
    }
    _ -> {
      use #(expr, rest) <- result.try(parse_expr(tokens))
      Ok(#(FunctionBody([], expr), rest))
    }
  }
}

fn parse_pattern(
  tokens: List(lexer.Token),
) -> Result(#(Pattern, Int, Int, List(lexer.Token)), ParseError) {
  case tokens {
    [
      lexer.Token(kind: lexer.Minus, line: _, col: _),
      lexer.Token(kind: lexer.IntNum(n), line: l, col: c),
      ..rest
    ] -> {
      Ok(#(IntPat(-n), l, c, rest))
    }
    [lexer.Token(kind: lexer.IntNum(n), line: l, col: c), ..rest] -> {
      Ok(#(IntPat(n), l, c, rest))
    }
    [lexer.Token(kind: lexer.Ident(i), line: l, col: c), ..rest] -> {
      case i {
        "_" -> Ok(#(WildPat, l, c, rest))
        _ -> Ok(#(NamePat(i), l, c, rest))
      }
    }
    [lexer.Token(kind: lexer.Boolean(b), line: l, col: c), ..rest] ->
      Ok(#(BoolPat(b), l, c, rest))
    [lexer.Token(kind: lexer.Str(s), line: l, col: c), ..rest] ->
      Ok(#(StringPat(s), l, c, rest))
    [first, ..] ->
      Error(Parsing(
        "Expected a number, a boolean, a `_` or a name as pattern, got "
          <> first.kind |> lexer.to_string,
        first.line,
        first.col,
      ))
    [] -> Error(Empty)
  }
}

pub fn parse_case(
  tokens: List(lexer.Token),
  line: Int,
  col: Int,
) -> Result(#(Expr, List(lexer.Token)), ParseError) {
  use #(subject, rest) <- result.try(parse_expr(tokens))
  use other_rest <- result.try(expect_token(rest, lexer.LBrace))
  let #(_, more_rest) =
    other_rest |> list.split_while(fn(x) { x.kind == lexer.Newline })
  use #(clauses, more) <- result.try(parse_clauses(more_rest, []))
  Ok(#(Case(subject, clauses, line, col), more))
}

pub fn parse_term(
  tokens: List(lexer.Token),
) -> Result(#(Expr, List(lexer.Token)), ParseError) {
  use #(left, rest) <- result.try(parse_unary(tokens))
  term_loop(left, rest)
}

pub fn term_loop(
  left: Expr,
  tokens: List(lexer.Token),
) -> Result(#(Expr, List(lexer.Token)), ParseError) {
  case tokens {
    [lexer.Token(kind: lexer.Star, line: _, col: _), ..rest] -> {
      let op = Mul
      use #(right, other_rest) <- result.try(parse_unary(rest))
      term_loop(BinOp(op, left, right), other_rest)
    }
    [lexer.Token(kind: lexer.Slash, line: _, col: _), ..rest] -> {
      let op = Div
      use #(right, other_rest) <- result.try(parse_unary(rest))
      term_loop(BinOp(op, left, right), other_rest)
    }
    [lexer.Token(kind: lexer.SlashSlash, line: _, col: _), ..rest] -> {
      let op = FloorDiv
      use #(right, other_rest) <- result.try(parse_unary(rest))
      term_loop(BinOp(op, left, right), other_rest)
    }
    [lexer.Token(kind: lexer.Percent, line: _, col: _), ..rest] -> {
      let op = Mod
      use #(right, other_rest) <- result.try(parse_unary(rest))
      term_loop(BinOp(op, left, right), other_rest)
      // the new tree becomes now left
    }
    _ -> Ok(#(left, tokens))
    // nothing more to do at this level
  }
}

fn is_comparison_operator(op: lexer.TokenKind) -> Bool {
  case op {
    lexer.EqEq | lexer.GtEq | lexer.Gt | lexer.Lt | lexer.LtEq | lexer.NotEq ->
      True
    _ -> False
  }
}

fn to_comparison_op(
  op: lexer.TokenKind,
  line: Int,
  col: Int,
) -> Result(BinaryOp, ParseError) {
  case op {
    lexer.EqEq -> Ok(EqEq)
    lexer.Gt -> Ok(Gt)
    lexer.GtEq -> Ok(GtEq)
    lexer.Lt -> Ok(Lt)
    lexer.LtEq -> Ok(LtEq)
    lexer.NotEq -> Ok(NotEq)
    _ ->
      Error(Parsing(
        "Cannot convert a non-comparison token to a comparison operator (attempted with "
          <> op |> lexer.to_string
          <> ")",
        line,
        col,
      ))
  }
}

pub fn parse_expr(
  tokens: List(lexer.Token),
) -> Result(#(Expr, List(lexer.Token)), ParseError) {
  use #(left, rest) <- result.try(parse_sum(tokens))
  case rest {
    [first, ..more] -> {
      case is_comparison_operator(first.kind) {
        True -> {
          use #(right, other) <- result.try(parse_sum(more))
          case other {
            [] -> Error(Empty)
            [b, ..] -> {
              case is_comparison_operator(b.kind) {
                True ->
                  Error(Parsing(
                    message: "comparisons can't be chained; use case",
                    line: b.line,
                    col: b.col,
                  ))
                False -> {
                  let assert Ok(op) =
                    to_comparison_op(first.kind, first.line, first.col)
                  Ok(#(BinOp(op, left, right), other))
                }
              }
            }
          }
        }
        False -> Ok(#(left, rest))
      }
    }
    [] -> Error(Empty)
  }
}

pub fn parse_sum(
  tokens: List(lexer.Token),
) -> Result(#(Expr, List(lexer.Token)), ParseError) {
  use #(left, rest) <- result.try(parse_term(tokens))
  sum_loop(left, rest)
}

pub fn sum_loop(
  left: Expr,
  tokens: List(lexer.Token),
) -> Result(#(Expr, List(lexer.Token)), ParseError) {
  case tokens {
    [lexer.Token(kind: lexer.Plus, line: _, col: _), ..rest] -> {
      let op = Add
      use #(right, other_rest) <- result.try(parse_term(rest))
      sum_loop(BinOp(op, left, right), other_rest)
    }
    [lexer.Token(kind: lexer.Minus, line: _, col: _), ..rest] -> {
      let op = Sub
      use #(right, other_rest) <- result.try(parse_term(rest))
      sum_loop(BinOp(op, left, right), other_rest)
    }
    _ -> Ok(#(left, tokens))
    // nothing more to do at this level
  }
}

pub fn parse_program(
  tokens: List(lexer.Token),
  stmts: List(Stmt),
) -> Result(List(Stmt), ParseError) {
  case tokens {
    [lexer.Token(kind: lexer.EOF, col: _, line: _), ..] ->
      Ok(list.reverse(stmts))
    [lexer.Token(kind: lexer.Newline, col: _, line: _), ..rest] ->
      parse_program(rest, stmts)
    _ -> {
      use #(stmt, rest) <- result.try(parse_stmt(tokens))
      case rest {
        [lexer.Token(kind: lexer.Newline, col: _, line: _), ..]
        | [lexer.Token(kind: lexer.EOF, col: _, line: _), ..] -> {
          let stmts = [stmt, ..stmts]
          parse_program(rest, stmts)
        }
        _ -> {
          let first = rest |> list.first
          case first {
            Ok(l) ->
              Error(Parsing(
                message: "Unexpected " <> lexer.to_string(l.kind),
                line: l.line,
                col: l.col,
              ))
            Error(Nil) -> Error(Empty)
          }
        }
      }
    }
  }
}
