import gleam/dict
import gleam/result
import gleam/string
import gleeunit
import toylang/importer
import toylang/module

pub fn main() -> Nil {
  gleeunit.main()
}

pub fn resolving_std_string_returns_module_id_not_function_id_test() {
  assert importer.resolve_module_id("std.string", ".")
    == Ok(module.Std("std.string"))
}

pub fn std_function_name_is_not_a_module_path_test() {
  let assert Error(error) = importer.resolve_module_id("std.string.length", ".")
  assert string.contains(error.message, "std.string.length")
}

pub fn loading_project_import_builds_alias_and_module_maps_test() {
  let assert Ok(program) =
    importer.load_program("test/fixtures/imports/main.toy", False)
  let assert Ok(entry) = dict.get(program.modules, program.entry_id)
  let assert Ok(math_id) = dict.get(entry.imports, "math")
  let assert Ok(math_module) = dict.get(program.modules, math_id)
  let assert module.Module(_, module.SourceMod(functions, _), _, _) =
    math_module
  assert result.is_ok(dict.get(functions, "double"))
}

pub fn imported_module_keeps_its_own_std_alias_test() {
  let assert Ok(program) =
    importer.load_program("test/fixtures/imports/nested_std_main.toy", False)
  let assert Ok(entry) = dict.get(program.modules, program.entry_id)
  let assert Ok(strings_id) = dict.get(entry.imports, "strings")
  let assert Ok(strings_module) = dict.get(program.modules, strings_id)
  let assert module.Module(_, module.SourceMod(_, _), imports, _) =
    strings_module
  assert dict.get(imports, "stdstring") == Ok(module.Std("std.string"))
}

pub fn importing_cycle_reports_cycle_error_test() {
  let assert Error(error) =
    importer.load_program("test/fixtures/imports/cycle_a.toy", False)
  assert string.contains(error.message, "Detected circular import")
  assert string.contains(error.message, "cycle_a.toy")
  assert string.contains(error.message, "cycle_b.toy")
}

pub fn imported_library_rejects_top_level_expression_test() {
  let assert Error(error) =
    importer.load_program("test/fixtures/imports/invalid_main.toy", False)
  assert error.message
    == "A library import may only contain functions and imports"
}
