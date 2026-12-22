#!/bin/sh
ROOT=$(CDPATH= cd -- "$(dirname -- "$0")/.." && pwd)
export LD_LIBRARY_PATH="$ROOT/tools/lldroot/usr/lib/x86_64-linux-gnu:$ROOT/tools/lldroot/usr/lib/llvm-24/lib${LD_LIBRARY_PATH:+:$LD_LIBRARY_PATH}"
exec "$ROOT/tools/lldroot/usr/lib/llvm-24/bin/ld64.lld" "$@"
