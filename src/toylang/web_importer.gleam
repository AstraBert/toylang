import gleam/dict
import gleam/int
import gleam/result
import toylang/module.{type Module, type ModuleId, Module, Path, Std, StdMod}
import toylang/parser
import toylang/std

pub type ImportError {
  ImportError(message: String)
}

pub fn load_imports(
  declarations: List(parser.Stmt),
) -> Result(
  #(dict.Dict(String, ModuleId), dict.Dict(ModuleId, Module)),
  ImportError,
) {
  load_imports_inner(declarations, dict.new(), dict.new())
}

fn load_imports_inner(
  declarations: List(parser.Stmt),
  aliases: dict.Dict(String, ModuleId),
  modules: dict.Dict(ModuleId, Module),
) -> Result(
  #(dict.Dict(String, ModuleId), dict.Dict(ModuleId, Module)),
  ImportError,
) {
  case declarations {
    [] -> Ok(#(aliases, modules))
    [first, ..rest] -> {
      let assert parser.ImportDecl(import_string, alias, line, col) = first
      case dict.get(aliases, alias) {
        Ok(Std(module_id)) ->
          Error(ImportError(
            "Alias "
            <> alias
            <> " is already assigned to standard library module "
            <> module_id
            <> " (line: "
            <> int.to_string(line)
            <> ", col: "
            <> int.to_string(col)
            <> ")",
          ))
        Ok(Path(path)) ->
          Error(ImportError(
            "Alias "
            <> alias
            <> " is already assigned to external module "
            <> path
            <> " (line: "
            <> int.to_string(line)
            <> ", col: "
            <> int.to_string(col)
            <> ")",
          ))
        Error(_) -> {
          use module_id <- result.try(
            std.std_module_id(import_string)
            |> result.map_error(ImportError),
          )
          use builtin <- result.try(
            std.get_std_module(module_id)
            |> result.map_error(ImportError),
          )
          let id = Std(module_id)
          let module =
            Module(
              id: id,
              contents: StdMod(builtin),
              imports: dict.new(),
              digest: module.get_module_digest(module_id),
            )
          load_imports_inner(
            rest,
            dict.insert(aliases, alias, id),
            dict.insert(modules, id, module),
          )
        }
      }
    }
  }
}
