import gleam/string

pub type BuiltinModule {
  StdString
}

pub fn std_module_id(import_path: String) -> Result(String, String) {
  case import_path |> string.split(".") {
    ["std", "string"] -> Ok("std.string")
    _ ->
      Error(
        "Unknown stadard library module: '"
        <> import_path
        <> "'. If you are trying to import a function within the module, you cannot: you can only import modules, and functions can be called from them.",
      )
  }
}

pub fn get_std_module(id: String) -> Result(BuiltinModule, String) {
  case id {
    "std.string" -> Ok(StdString)
    _ -> Error("Unknow standard library module: '" <> id <> "'")
  }
}
