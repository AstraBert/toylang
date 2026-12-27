import filepath
import gleam/dict
import gleam/int
import gleam/list
import gleam/result
import gleam/string
import simplifile
import toylang/compiler
import toylang/lexer
import toylang/module.{
  type Module, type ModuleId, type ModuleKind, type ModuleStatus, Entry, Lib,
  Loaded, Loading, Module, Path, SourceMod, Std, StdMod,
}
import toylang/parser
import toylang/std

pub type LoaderState {
  LoaderState(
    status: dict.Dict(ModuleId, ModuleStatus),
    modules: dict.Dict(ModuleId, Module),
  )
}

pub type LoadedProgram {
  LoadedProgram(entry_id: ModuleId, modules: dict.Dict(ModuleId, Module))
}

pub type ImportError {
  ImportError(message: String)
}

fn is_allowed_in_library(stmt: parser.Stmt) -> Bool {
  case stmt {
    parser.FuncDef(_, _, _, _, _, _) -> True
    parser.ImportDecl(_, _, _, _) -> True
    _ -> False
  }
}

fn is_import(stmt: parser.Stmt) -> Bool {
  case stmt {
    parser.ImportDecl(_, _, _, _) -> True
    _ -> False
  }
}

fn is_legal_import(kind: ModuleKind, parsed: List(parser.Stmt)) -> Bool {
  case kind {
    Lib -> parsed |> list.all(is_allowed_in_library)
    Entry -> True
  }
}

pub fn resolve_module_id(
  import_string: String,
  root: String,
) -> Result(ModuleId, ImportError) {
  case import_string |> string.starts_with("std.") {
    True -> {
      use module_id <- result.try(
        std.std_module_id(import_string)
        |> result.map_error(fn(x) { ImportError(x) }),
      )
      Ok(Std(module_id))
    }
    False -> {
      let path = import_string |> string.replace(".", "/") <> ".toy"
      let absolute = filepath.join(root, path)
      case simplifile.exists(absolute, False) {
        Ok(exists) -> {
          case exists {
            True -> Ok(Path(absolute))
            False ->
              Error(ImportError(
                message: "Import "
                <> import_string
                <> " maps to "
                <> absolute
                <> ", which does not exist",
              ))
          }
        }
        Error(e) -> Error(ImportError(message: e |> simplifile.describe_error))
      }
    }
  }
}

pub fn load_imports(
  declarations: List(parser.Stmt),
  root: String,
  state: LoaderState,
  active_stack: List(ModuleId),
  aliases: dict.Dict(String, ModuleId),
  compile: Bool,
) -> Result(#(dict.Dict(String, ModuleId), LoaderState), ImportError) {
  case declarations {
    [] -> Ok(#(aliases, state))
    [first, ..rest] -> {
      let assert parser.ImportDecl(import_string, alias, line, col) = first
      case aliases |> dict.get(alias) {
        Ok(m) -> {
          case m {
            Std(p) ->
              Error(ImportError(
                message: "Alias "
                <> alias
                <> " is already assigned to standard library module "
                <> p
                <> "(line: "
                <> int.to_string(line)
                <> ", col: "
                <> int.to_string(col)
                <> ")",
              ))
            Path(p) ->
              Error(ImportError(
                message: "Alias "
                <> alias
                <> " is already assigned to external module "
                <> p
                <> "(line: "
                <> int.to_string(line)
                <> ", col: "
                <> int.to_string(col)
                <> ")",
              ))
          }
        }
        Error(_) -> {
          use child_id <- result.try(resolve_module_id(import_string, root))
          use #(_, new_state) <- result.try(load_module(
            child_id,
            Lib,
            root,
            state,
            active_stack,
            compile,
          ))
          let aliases = aliases |> dict.insert(alias, child_id)
          load_imports(rest, root, new_state, active_stack, aliases, compile)
        }
      }
    }
  }
}

pub fn load_module(
  id: ModuleId,
  kind: ModuleKind,
  root: String,
  state: LoaderState,
  active_stack: List(ModuleId),
  compile: Bool,
) -> Result(#(ModuleId, LoaderState), ImportError) {
  case state.status |> dict.get(id) {
    Error(_) -> {
      let status = state.status |> dict.insert(id, Loading)
      let state = LoaderState(status: status, modules: state.modules)
      case id {
        Std(p) -> {
          use mod <- result.try(
            std.get_std_module(p)
            |> result.map_error(fn(x) { ImportError(message: x) }),
          )
          let module =
            Module(
              id: id,
              contents: StdMod(mod),
              imports: dict.new(),
              digest: module.get_module_digest(p),
            )
          let modules = state.modules |> dict.insert(id, module)
          let status = state.status |> dict.insert(id, Loaded)
          let state = LoaderState(status: status, modules: modules)
          Ok(#(id, state))
        }
        Path(p) -> {
          use source <- result.try(
            simplifile.read(p)
            |> result.map_error(fn(x) {
              ImportError(message: x |> simplifile.describe_error)
            }),
          )
          use lexed <- result.try(
            lexer.lex(source)
            |> result.map_error(fn(x) {
              ImportError(
                message: x.message
                <> " (line: "
                <> int.to_string(x.line)
                <> ", col: "
                <> int.to_string(x.col)
                <> ")",
              )
            }),
          )
          use parsed <- result.try(
            parser.parse_program(lexed, [])
            |> result.map_error(fn(x) {
              case x {
                parser.Empty ->
                  ImportError(
                    message: "Encountered an empty sequence of tokens",
                  )
                parser.Parsing(message, line, col) ->
                  ImportError(
                    message: message
                    <> " (line: "
                    <> int.to_string(line)
                    <> ", col: "
                    <> int.to_string(col)
                    <> ")",
                  )
              }
            }),
          )
          case is_legal_import(kind, parsed) {
            True -> {
              let active_stack = active_stack |> list.append([id])
              use #(aliases, newstate) <- result.try(load_imports(
                parsed |> list.filter(is_import),
                root,
                state,
                active_stack,
                dict.new(),
                compile,
              ))
              let module_digest = module.get_module_digest(p)
              let contents = case kind {
                Entry -> module.EntryMod(parsed)
                Lib -> {
                  let funcs =
                    parsed
                    |> list.filter(fn(x) { !is_import(x) })
                    |> list.map(fn(x) {
                      let assert parser.FuncDef(
                        name,
                        params,
                        body,
                        rettype,
                        _,
                        _,
                      ) = x
                      #(name, #(params, body, rettype))
                    })
                    |> dict.from_list
                  let assert Ok(compiled) = case compile {
                    False -> Ok(#([], []))
                    True -> {
                      use #(_, func_lines, data_lines, _) <- result.try(
                        compiler.compile_program_to_lines(
                          parsed |> list.filter(fn(x) { !is_import(x) }),
                          [],
                          [],
                          [],
                          0,
                          0,
                          dict.new(),
                          dict.new(),
                          Module(
                            id: id,
                            contents: module.EntryMod(parsed),
                            imports: aliases,
                            digest: module_digest,
                          ),
                          newstate.modules
                            |> dict.map_values(fn(_, x) { #(x, False) }),
                        )
                        |> result.map_error(fn(x) {
                          ImportError(message: x.message)
                        }),
                      )
                      let func_lines =
                        func_lines
                        |> list.map(fn(line) {
                          case line |> string.contains("$f") {
                            True ->
                              line
                              |> string.replace("$f", "$f_" <> module_digest)
                            False -> line
                          }
                        })
                      let data_lines =
                        data_lines
                        |> list.map(fn(line) {
                          case
                            line |> string.starts_with("data")
                            && line |> string.contains("$string")
                          {
                            True ->
                              line
                              |> string.replace(
                                "$string",
                                "$string_" <> module_digest <> "_",
                              )
                            False -> line
                          }
                        })

                      Ok(#(data_lines, func_lines))
                    }
                  }
                  SourceMod(defs: funcs, compiled: compiled)
                }
              }
              let module =
                Module(
                  id: id,
                  contents: contents,
                  imports: aliases,
                  digest: module_digest,
                )
              let modules = newstate.modules |> dict.insert(id, module)
              let status = newstate.status |> dict.insert(id, Loaded)
              let state = LoaderState(status: status, modules: modules)
              Ok(#(id, state))
            }
            False ->
              Error(ImportError(
                message: "A library import may only contain functions and imports",
              ))
          }
        }
      }
    }
    Ok(status) -> {
      case status {
        Loaded -> Ok(#(id, state))
        Loading -> {
          let cycle =
            active_stack
            |> list.append([id])
            |> list.map(fn(x) {
              case x {
                Path(s) -> s
                Std(p) -> p
              }
            })
            |> string.join(" -> ")
          Error(ImportError(message: "Detected circular import " <> cycle))
        }
      }
    }
  }
}

pub fn load_program(
  entry_file: String,
  compile: Bool,
) -> Result(LoadedProgram, ImportError) {
  use entry_id <- result.try(
    simplifile.resolve(entry_file)
    |> result.map_error(fn(x) {
      ImportError(message: x |> simplifile.describe_error)
    }),
  )
  let root = entry_id |> filepath.directory_name
  let state = LoaderState(status: dict.new(), modules: dict.new())
  use #(_, state) <- result.try(load_module(
    Path(entry_id),
    Entry,
    root,
    state,
    [],
    compile,
  ))
  Ok(LoadedProgram(entry_id: Path(entry_id), modules: state.modules))
}
