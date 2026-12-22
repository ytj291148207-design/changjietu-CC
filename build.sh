#!/bin/sh
set -eu
ROOT=$(CDPATH= cd -- "$(dirname -- "$0")" && pwd)
cd "$ROOT"
export THEOS_PACKAGE_DIR=build
mkdir -p dist
chmod 0755 layout/DEBIAN/preinst roothide-repack.sh
if [ -f assets/mockups.zip ]; then
  rm -rf Resources/Mockups PrefsResources/Mockups
  unzip -q -o assets/mockups.zip -d Resources
  mkdir -p PrefsResources/Mockups
  cp -a Resources/Mockups/manifest.json PrefsResources/Mockups/
  cp -a Resources/Mockups/thumbs PrefsResources/Mockups/
fi
make clean
make package FINALPACKAGE=1 THEOS_PACKAGE_SCHEME=rootless
ROOTLESS=$(ls -t build/*.deb | head -1)
test -n "$ROOTLESS"
VERSION=$(dpkg-deb -f "$ROOTLESS" Version)
cp "$ROOTLESS" "dist/ScrollshotCC-${VERSION}-rootless.deb"
./roothide-repack.sh "$ROOTLESS" "dist/ScrollshotCC-${VERSION}-roothide.deb"
printf 'Built packages:\n'
dpkg-deb -f "dist/ScrollshotCC-${VERSION}-rootless.deb" Package Version Architecture
dpkg-deb -f "dist/ScrollshotCC-${VERSION}-roothide.deb" Package Version Architecture
