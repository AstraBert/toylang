import gleam/dict
import toylang/types
import filepath
import gleam/list
import gleam/string
import gleam/result
import simplifile

pub type BuiltinModule {
  StdString(submodule: types.Option(String))
}

pub type ResolvedModule {
  File(module_id: String, content: String)
  BuiltIn(module_id: String, mod: BuiltinModule)
}

pub type ImportError {
  FileNotFound(import_str: String, expected: String)
  FSError(String)
  EmptyImport
  BuiltinModuleDoesNotExist(String)
  CircularImport(from: String, attempting: String)
}

pub type ModuleStatus {
  NotLoaded
  Loading
  Loaded
}

pub type LoaderState = dict.Dict(String, ModuleStatus)

pub fn describe_import_error(err: ImportError) -> String {
  case err {
    FileNotFound(import_str, expected) -> "Could not find any file in the current project root that resolves the import " <> import_str <> ". Expected: " <> expected
    EmptyImport -> "Empty import string is not allowed"
    BuiltinModuleDoesNotExist(s) -> "Module " <> s <> " does not exist among the built-ins in the standard library"
    FSError(s) -> "Error while interfacing with the filesystem: " <> s
    CircularImport(from, attempting) -> "Attempting to import " <> attempting <> " from " <> from <> ", which is a circular import"
  }
}

fn builtin_module_from_std_import(module: String) -> Result(#(String, BuiltinModule), ImportError) {
  let rem = module |> string.remove_prefix("std.")
  let parts = rem |> string.split(".")
  case parts {
    ["string", ..rest] -> {
      case rest {
        [] -> Ok(#("std.string", StdString(submodule: types.None)))
        [first] -> Ok(#("std.string." <> first, StdString(submodule: types.Some(first))))
        _ -> Error(BuiltinModuleDoesNotExist(module))
      }
    }
    _ -> Error(BuiltinModuleDoesNotExist(module))
  }
}

fn resolve_import_path(module: String, root: String) -> Result(String, ImportError) {
  let parts = module |> string.split(".")
  case parts {
    [] -> Error(EmptyImport)
    _ -> {
      let l = parts |> list.length
      case l {
        1 -> {
          let assert Ok(f) = parts |> list.first
          Ok(filepath.join(root, f <> ".toy"))
        }
        _ -> {
          let p = parts |> list.fold("", filepath.join)
          Ok(filepath.join(root, p <> ".toy"))
        }
      }
    }
  }
}

pub fn resolve_import(module: String, root: String) -> Result(ResolvedModule, ImportError) {
  case module |> string.starts_with("std.") {
    True -> {
      use #(module_id, builtin) <- result.try(builtin_module_from_std_import(module))
      Ok(BuiltIn(module_id: module_id, mod: builtin))
    }
    False -> {
      use p <- result.try(resolve_import_path(module, root))
      case simplifile.exists(p, False) {
        Ok(exists) -> {
          case exists {
            False -> Error(FileNotFound(import_str: module, expected: p))
            True -> {
              use content <- result.try(simplifile.read(p) |> result.map_error(fn(x) { FSError(x |> simplifile.describe_error) }))
              Ok(File(content: content, module_id: p))
            }
          }
        }
        Error(f) -> Error(FSError(f |> simplifile.describe_error))
      }
    }
  }
}

pub fn load_dependency_graph(module_id: String, state: LoaderState) {

}

// load(module_id):
//   if module_id is currently loading:
//     report cycle from its first occurrence in the stack back to module_id
//   if module_id is fully loaded:
//     return the already loaded module

//   mark module_id as currently loading
//   read, lex, and parse this module
//   for each import:
//     resolve its path or built-in identity
