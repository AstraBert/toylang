import gleam/dict
import gleam/string
import gleeunit
import toylang/lexer
import toylang/module
import toylang/parser
import toylang/web_importer

pub fn main() -> Nil {
  gleeunit.main()
}

pub fn loading_std_import_builds_alias_and_module_maps_test() {
  let assert Ok(tokens) = lexer.lex("import std.string as strings")
  let assert Ok(declarations) = parser.parse_program(tokens, [])
  let assert Ok(#(aliases, modules)) = web_importer.load_imports(declarations)
  let assert Ok(module_id) = dict.get(aliases, "strings")
  assert module_id == module.Std("std.string")
  let assert Ok(imported_module) = dict.get(modules, module_id)
  let assert module.Module(_, module.StdMod(_), _, _) = imported_module
}

pub fn rejecting_non_std_import_returns_error_test() {
  let assert Ok(tokens) = lexer.lex("import app.math as math")
  let assert Ok(declarations) = parser.parse_program(tokens, [])
  let assert Error(error) = web_importer.load_imports(declarations)
  assert string.contains(error.message, "Unknown stadard library module")
}

pub fn rejecting_duplicate_alias_returns_error_test() {
  let assert Ok(tokens) =
    lexer.lex("import std.string as strings\nimport std.string as strings")
  let assert Ok(declarations) = parser.parse_program(tokens, [])
  let assert Error(error) = web_importer.load_imports(declarations)
  assert string.contains(
    error.message,
    "already assigned to standard library module",
  )
}
