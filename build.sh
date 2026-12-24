#!/bin/sh
set -eu
ROOT=$(CDPATH= cd -- "$(dirname -- "$0")" && pwd)
cd "$ROOT"
export THEOS_PACKAGE_DIR=build
mkdir -p dist
chmod 0755 layout/DEBIAN/preinst roothide-repack.sh
make clean
make package FINALPACKAGE=1 THEOS_PACKAGE_SCHEME=rootless
ROOTLESS=$(ls -t build/*.deb | head -1)
test -n "$ROOTLESS"
VERSION=$(dpkg-deb -f "$ROOTLESS" Version)
cp "$ROOTLESS" "dist/滚动长截图-${VERSION}-rootless.deb"
./roothide-repack.sh "$ROOTLESS" "dist/滚动长截图-${VERSION}-roothide.deb"
chmod 0755 pack-resource.sh
./pack-resource.sh
printf 'Built packages:\n'
for deb in dist/*.deb; do dpkg-deb -f "$deb" Package Version Architecture; done
