#!/usr/bin/env bash
set -euo pipefail
ROOT="$(cd "$(dirname "$0")" && pwd)"
VERSION="1.0"
PACKAGE="com.ntonia.scrollshotcc.mockups"
OUT="$ROOT/dist"
mkdir -p "$OUT"
TMP="$(mktemp -d)"
trap 'rm -rf "$TMP"' EXIT
unzip -q -o "$ROOT/assets/mockups.zip" -d "$TMP/extract"
test -f "$TMP/extract/Mockups/manifest.json"
STAGE="$TMP/pkgroot"
DEST="$STAGE/var/jb/Library/Application Support/ScrollshotCC"
mkdir -p "$DEST" "$STAGE/DEBIAN"
cp -a "$TMP/extract/Mockups" "$DEST/Mockups"
cat > "$STAGE/DEBIAN/control" <<CONTROL
Package: $PACKAGE
Name: 滚动长截图套壳素材包
Version: $VERSION
Architecture: iphoneos-arm64
Description: 滚动长截图 204 款真机套壳素材资源包（需配合「滚动长截图」主插件 1.1.5+ 使用）
Maintainer: Ntonia
Author: Ntonia
Section: 工具
Depends: firmware (>= 15.0)
CONTROL
chmod 0644 "$STAGE/DEBIAN/control"
ROOTLESS="$OUT/滚动长截图套壳素材包-${VERSION}-rootless.deb"
dpkg-deb -Zlzma --root-owner-group -b "$STAGE" "$ROOTLESS" || dpkg-deb -Zgzip --root-owner-group -b "$STAGE" "$ROOTLESS"
"$ROOT/roothide-repack.sh" "$ROOTLESS" "$OUT/滚动长截图套壳素材包-${VERSION}-roothide.deb"
