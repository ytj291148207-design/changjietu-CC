#!/bin/sh
ROOT=$(CDPATH= cd -- "$(dirname -- "$0")/.." && pwd)
ARCH=arm64
for a in "$@"; do
  case "$a" in
    *arm64e*) ARCH=arm64e ;;
  esac
done
exec "$THEOS/toolchain/linux/iphone/bin/clang++" \
  -fuse-ld="$ROOT/tools/lld-bin.sh" \
  -Wl,-platform_version,ios,15.0,16.5 \
  -Wl,-arch,$ARCH \
  "$@"
