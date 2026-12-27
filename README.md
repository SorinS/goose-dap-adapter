# goose-dap in Goose

`goose-dap` is the Goose debugger's Debug Adapter Protocol proxy, written in
Goose and built as a native program. It sits between an editor and LLDB's
`lldb-dap` and turns lldb-dap's view of the generated C into a Goose view:
Goose function names in the call stack, Goose locals in scope, Goose
expressions in watches, and a stop on Goose runtime errors.

```
editor  <--DAP over stdio-->  goose-dap  <--DAP over pipes-->  lldb-dap  -->  program
```

This is a port of `dap/goose_dap.py` in goose-debugger.git, and behaves the
same way from the outside: the same command line, environment variables,
launch and attach arguments, rewrites and lldb-dap discovery.
goose-debugger.git's `dap/README.md` is the reference for what the adapter
does. This file covers what is different here. The point of the port is
the dependencies. The adapter needs **LLDB only**: `lldb-dap`, and
`goose_lldb.py` (the value formatters) loaded into lldb-dap's own Python.
It does not need a Python installation of its own, and it does not load
the Python adapter's LLDB-side module, `goose_dap_lldb.py`.

## Files

- `src/main.goose`: the command line and start-up.
- `src/framing.goose`: Content-Length framing, and the worker threads that
  read the editor, lldb-dap's stdout and stderr, and SIGINT.
- `src/proxy.goose`: the state, the log, writing to the editor and to
  lldb-dap, starting and stopping lldb-dap, the proxy's own requests, and
  the main loop.
- `src/launch.goose`: request dispatch, initialize, launch/attach,
  `build: true`, finding and respawning lldb-dap.
- `src/breakpoints.goose`: function breakpoints, the runtime-error filter,
  breakpointLocations.
- `src/frames.goose`: stackTrace.
- `src/variables.goose`: scopes, variables, Globals, setVariable,
  exceptionInfo.
- `src/evaluate.goose`: evaluate, and Goose expressions rewritten to C.
- `src/events.goose`: lldb-dap's responses and events on their way back.
- `src/lldb.goose`: what the adapter asks LLDB (see below), and loading the
  debug maps.
- `src/gmap.goose`: queries on the debug map.
- `src/names.goose`: Goose names and types as C spells them, tokens, value
  cleaning, paths.
- `src/jsonw.goose`: writing a parsed JSON tree back out, with members
  dropped, replaced or added.
- `src/store.goose`: the per-stop tables (frames, variablesReferences,
  runtime errors) as keyed JSON text.
- `scripts/build.sh`: builds `build/bin/goose-dap` and copies
  `goose_lldb.py` to `build/lldb/`.

## Building

```
scripts/build.sh [compiler]
```

The compiler is the first argument, or else `$GOOSE`, or else
`~/Dev/Goose/goose-dbg1/build-debug/goose`. `$GOOSE_DEBUGGER` is the
goose-debugger.git checkout that `lldb/goose_lldb.py` is copied from
(default `~/Dev/Goose/goose-debugger.git`), and `$OUT` is the output
directory (default `build/` here). The program uses threads, so it is built
with `goose build`. The TinyCC JIT cannot run it. It needs goose v2026.7
or later, whose std `regex` has `\b` and the anchors: an older goose
compiles it, but it stops at startup, where its patterns are compiled. The
programs it debugs can be built with goose v2026.5 or later, the first
release with `-g`. goose-sys 1.0.0 is fetched on the first build.

The result has a snapshot's layout:

```
build/bin/goose-dap
build/lldb/goose_lldb.py
```

## Running it

```
goose-dap [--lldb-dap PATH] [--log FILE] [--version] [-h]
```

The options, environment variables (`GOOSE_DAP_LOG`, `GOOSE_DAP_LLDB_DAP`,
`LLDB_DAP`, `GOOSE`, `GOOSE_HOME`, `GOOSE_DAP_GOOSE_LLDB`) and launch keys
(`build`, `source`, `goose`, `buildArgs`, `lldbDap`, `gooseLldb`,
`stopOnRuntimeError`, `showRuntimeFrames`) are the Python adapter's. One is
new:

- **`GOOSE_DAP_LLDB_DIR`**: the directory that holds `goose_lldb.py`. The
  default is `../lldb/` beside the executable, with symbolic links
  resolved. `GOOSE_DAP_GOOSE_LLDB` (a file) and the launch key `gooseLldb`
  still override it.

For `build: true`, the compiler is the launch's `goose`, then `$GOOSE`, then
`../bin/goose-debug` beside the executable (the compiler a snapshot ships
with), then `goose` on `PATH`.

## Testing

goose-debugger.git's acceptance tests drive any adapter over DAP:

```
GOOSE=/path/to/goose-debug GOOSE_DAP_ADAPTER=$PWD/build/bin/goose-dap \
    python3 /path/to/goose-debugger.git/dap/test/run.py [-k NAME] [-v]
```

All 18 pass on macOS arm64, with the Command Line Tools' lldb-dap
(`lldb-2100.0.17.203`) and the goose-debug v0.2.0 snapshot compiler.

## What it asks LLDB

The Python adapter loaded `goose_dap_lldb.py` into lldb-dap and called it
through repl `script` evaluations. This adapter sends plain LLDB commands as
repl evaluations, with the command escape prefix (`` ` `` unless the launch
sets `commandEscapePrefix`), and reads their text. It also uses ordinary
DAP requests.

| goose_dap_lldb.py | Here |
|---|---|
| `info()`: the compile units, and the debug maps beside them | `image lookup -v -n main`. Its `CompileUnit: … file = "…/<stem>.c"` is the program's generated C, which holds the C `main`. The map is `<stem>.debug.json` beside it, skipped if older than the `.c`, as goose_lldb.py does. `version` gives the LLDB version for the log. The old fallback, the newest `GOOSE_HOME/build/prog/<stem>-*/<stem>.debug.json`, is still used when this finds nothing. |
| `lines(path)`: a file's lines that have code | `image dump line-table "<cu>.c"` for each of those compile units. An entry reads `0x…: <file>:<line>[:<column>]`. The entries whose file is `path` count: the same text, the same apart from case and separators on Windows, or the same real path. The result is cached per path. |
| `runtime_error(tid)`: the runtime error's message and place | DAP `stackTrace` (16 frames) finds the `gs_fail` or `gs_panic` frame. `frame variable msg len file line` in that frame (just `msg` for `gs_panic`) gives the arguments. gs_fail's message bytes come from `memory read --force -s 1 -f x -c <len> <msg>`. `file`, and gs_panic's `msg`, come from LLDB's C-string summary. |
| `_patch_has_children()`: a fallback patch of `GooseSynth.has_children` | Dropped. goose_lldb.py's own `has_children` now runs `update()` first, which is the fix. The patch only helped an older goose_lldb.py given with `gooseLldb`, on lldb-vscode 16 or lldb-dap 18. |

## How it differs from the Python adapter

- `goose_dap_lldb.py` is not loaded, so `initCommands` starts with one
  `command script import` (goose_lldb.py) instead of two. The globals
  block's field list that `info()` returned is not fetched: the Python
  proxy stored it and never used it.
- The maps and line tables come from compile units that hold a C `main`,
  which is the program's generated C. The Python helper looked at every
  `.c` compile unit of every module. The difference matters only for maps
  beside a C file without `main` (for example, a shared library built from
  Goose).
- The runtime-error file name, and a `gs_panic` message, are read through
  LLDB's string summary. That summary stops at
  `target.max-string-summary-length` (1024 by default). The Python helper
  read up to 4096 bytes. A gs_fail message is read whole. Message bytes are
  passed on as they are, not decoded as UTF-8 with replacement.
- Messages are re-serialized compactly, and non-ASCII text stays UTF-8
  (Python wrote `\uXXXX` escapes). A member the proxy replaces moves to the
  end of its object. The log has the same entries (`C->`, `->A`, `->A*`,
  `<-A`, `<-C`, `lldb-dap stderr:`, `map:`, …), with each message's own JSON
  text.
- Python fell back to passing a request through untouched when a handler
  raised. Here every member is read through optional narrowing, so
  malformed input takes the handler's no-match path. There is no exception
  to catch.
- If lldb-dap exits while the proxy waits for an answer of its own, the
  wait ends at once. Python waited out its 15 s timeout. lldb-dap is
  reaped when it exits.
- A header block without a Content-Length is passed over, and reading
  goes on. Python's reader took it as the end of its input.
- Generic bindings that are not strings (never written by the compiler
  today) render as compact JSON in a frame name.

## Platforms

The DAP tests (goose-debugger.git's `dap/test`) pass on macOS arm64, Linux
x86-64 and Windows x64. The code uses goose-sys (`sys`, `sys.process`,
`sys.unix`) and std (`regex` among it) only, and needs no C of its own.
Notes per platform:

- **Windows.** SIGPIPE and SIGINT handling are POSIX only: `unix::ignore`
  and `unix::notify` return ENOTSUP there and are skipped. `run_capture`
  (build output, `xcrun`) reads with `sys::available` instead of
  `sys::poll`, as `process::collect` does. Not verified on Windows:
  `image lookup` and `image dump line-table` with PDBs (the paths,
  `CompileUnit` lines and line entries are parsed generically, with
  backslashes and a drive letter allowed), stdin and stdout as handles
  from `sys::std_fd`, and a reader thread closing its pipe handle.
- **Linux, lldb-vscode 16 and lldb-dap 18.** The command outputs parsed
  (`image lookup -v`, `image dump line-table`, `frame variable`,
  `memory read -f x`) have kept their format across LLVM versions, but
  only Apple's LLVM 21 build was tried.
