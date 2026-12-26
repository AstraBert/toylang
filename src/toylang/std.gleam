import gleam/dict
import gleam/list
import gleam/string
import toylang/parser
import toylang/types

pub type BuiltinModule {
  StdString(dict.Dict(String, StdFuncDef))
}

pub type StdValue {
  Str(String)
  NumInt(Int)
  NumFloat(Float)
  // Array(List(StdValue))
  // Map(dict.Dict(StdValue, StdValue))
  Boolean(Bool)
}

pub type StdError {
  StdError(message: String)
}

pub type StdFunc =
  fn(List(StdValue)) -> Result(StdValue, StdError)

pub type StdFuncDef {
  StdFuncDef(
    interpreted: StdFunc,
    compiled: String,
    definition: #(List(parser.FunctionParam), types.Option(types.ToyType)),
  )
}

pub fn string_len(input: List(StdValue)) -> Result(StdValue, StdError) {
  assert input |> list.length == 1
    as "Input of std.string.length should contain exactly one argument"
  let assert Ok(s) = input |> list.first
  let assert Str(v) = s
    as "Input value for std.string.length should be a string"
  Ok(NumInt(v |> string.to_utf_codepoints |> list.length))
}

pub fn string_slice(input: List(StdValue)) -> Result(StdValue, StdError) {
  assert input |> list.length == 3
    as "Input of std.string.slice should contain exactly three arguments"
  let assert Ok(s) = input |> list.first
  let input = input |> list.drop(1)
  let assert Ok(f) = input |> list.first
  let input = input |> list.drop(1)
  let assert Ok(t) = input |> list.first
  let assert Str(v) = s
    as "First input value for std.string.slice should be a string"
  let assert NumInt(fv) = f
    as "Second input value for std.string.slice should be an integer"
  let assert NumInt(tv) = t
    as "Third input value for std.string.slice should be an integer"
  let points = v |> string.to_utf_codepoints
  let #(_, spliced) = points |> list.split(fv)
  let sl = spliced |> list.take(tv - fv)
  Ok(Str(sl |> string.from_utf_codepoints))
}

pub fn string_index(input: List(StdValue)) -> Result(StdValue, StdError) {
  assert input |> list.length == 2
    as "Input of std.string.at should contain exactly two arguments"
  let assert Ok(s) = input |> list.first
  let assert Ok(i) = input |> list.last
  let assert Str(v) = s
    as "First input value for std.string.at should be a string"
  let assert NumInt(iv) = i
    as "Second input value for std.string.at should be an integer"
  let points = v |> string.to_utf_codepoints
  let #(_, spliced) = points |> list.split(iv)
  let assert Ok(t) = spliced |> list.first as "Index out of bound"
  Ok(Str([t] |> string.from_utf_codepoints))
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
    "std.string" -> {
      let fns =
        [
          #(
            "length",
            StdFuncDef(
              compiled: "tl_string_length",
              interpreted: string_len,
              definition: #(
                [
                  parser.FunctionParam(
                    name: "value",
                    annotation: parser.StringAnn,
                  ),
                ],
                types.Some(types.IntType),
              ),
            ),
          ),
          #(
            "slice",
            StdFuncDef(
              compiled: "tl_string_slice",
              interpreted: string_slice,
              definition: #(
                [
                  parser.FunctionParam(
                    name: "value",
                    annotation: parser.StringAnn,
                  ),
                  parser.FunctionParam(name: "from", annotation: parser.IntAnn),
                  parser.FunctionParam(name: "to", annotation: parser.IntAnn),
                ],
                types.Some(types.StringType),
              ),
            ),
          ),
          #(
            "at",
            StdFuncDef(
              compiled: "tl_string_index",
              interpreted: string_index,
              definition: #(
                [
                  parser.FunctionParam(
                    name: "value",
                    annotation: parser.StringAnn,
                  ),
                  parser.FunctionParam(name: "index", annotation: parser.IntAnn),
                ],
                types.Some(types.StringType),
              ),
            ),
          ),
        ]
        |> dict.from_list
      Ok(StdString(fns))
    }
    _ -> Error("Unknow standard library module: '" <> id <> "'")
  }
}
