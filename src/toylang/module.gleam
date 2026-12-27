import gleam/bit_array
import gleam/crypto
import gleam/dict
import gleam/list
import gleam/string
import toylang/parser
import toylang/std
import toylang/types

const module_hash = 12

pub type ModuleId {
  Path(String)
  Std(String)
}

pub type ModuleContents {
  SourceMod(
    defs: dict.Dict(
      String,
      #(
        List(parser.FunctionParam),
        parser.FunctionBody,
        types.Option(types.ToyType),
      ),
    ),
    compiled: #(List(String), List(String)),
  )
  EntryMod(List(parser.Stmt))
  StdMod(std.BuiltinModule)
}

pub type Module {
  Module(
    id: ModuleId,
    contents: ModuleContents,
    imports: dict.Dict(String, ModuleId),
    digest: String,
  )
}

pub type ModuleKind {
  Entry
  Lib
}

pub type ModuleStatus {
  Loading
  Loaded
}

pub fn get_module_digest(name: String) -> String {
  crypto.hash(crypto.Sha256, name |> bit_array.from_string)
  |> bit_array.base64_url_encode(True)
  |> string.to_graphemes
  |> list.take(module_hash)
  |> string.join("")
}

pub fn into_inner(m: ModuleId) -> String {
  case m {
    Path(s) -> s
    Std(s) -> s
  }
}
