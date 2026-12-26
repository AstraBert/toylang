import gleam/dict
import toylang/parser
import toylang/std
import toylang/types

pub type ModuleId {
  Path(String)
  Std(String)
}

pub type ModuleContents {
  SourceMod(
    dict.Dict(
      String,
      #(
        List(parser.FunctionParam),
        parser.FunctionBody,
        types.Option(types.ToyType),
      ),
    ),
  )
  EntryMod(List(parser.Stmt))
  StdMod(std.BuiltinModule)
}

pub type Module {
  Module(
    id: ModuleId,
    contents: ModuleContents,
    imports: dict.Dict(String, ModuleId),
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
