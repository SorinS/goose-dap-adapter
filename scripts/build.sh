#!/bin/sh
# Builds the adapter into build/, laid out as a snapshot has it:
#
#   build/bin/goose-dap         the adapter
#   build/lldb/goose_lldb.py    the value formatters it loads into lldb-dap
#
# so that the built tree runs (and run.py tests it) with no environment
# variable set.
#
#   scripts/build.sh [compiler]
#
# GOOSE (or the first argument) is the compiler, GOOSE_DEBUGGER the
# goose-debugger.git checkout that has lldb/goose_lldb.py, and OUT the
# directory to build into (default: build/ beside scripts/).
set -eu

HERE=$(cd "$(dirname "$0")/.." && pwd)
GOOSE=${1:-${GOOSE:-$HOME/Dev/Goose/goose-dbg1/build-debug/goose}}
GOOSE_DEBUGGER=${GOOSE_DEBUGGER:-$HOME/Dev/Goose/goose-debugger.git}
OUT=${OUT:-$HERE/build}

case "$(uname -s)" in
    MINGW*|MSYS*|CYGWIN*) EXE=.exe ;;
    *) EXE= ;;
esac

mkdir -p "$OUT/bin" "$OUT/lldb"
"$GOOSE" build -o "$OUT/bin/goose-dap$EXE" "$HERE/src/main.goose"
cp "$GOOSE_DEBUGGER/lldb/goose_lldb.py" "$OUT/lldb/goose_lldb.py"
echo "built $OUT/bin/goose-dap$EXE"
