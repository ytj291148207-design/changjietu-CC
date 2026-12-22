#!/usr/bin/env bash
set -euo pipefail
src="${1:?usage: roothide-repack.sh rootless.deb roothide.deb}"
dst="${2:?usage: roothide-repack.sh rootless.deb roothide.deb}"
root="$(mktemp -d)"
trap 'rm -rf "$root"' EXIT

dpkg-deb -R "$src" "$root"
if [[ -d "$root/var/jb" ]]; then
    cp -a "$root/var/jb/." "$root/"
    rm -rf "$root/var"
fi
bundle="$root/Library/ControlCenter/Bundles/PicsewCC.bundle"
test -x "$bundle/PicsewCC"
install_name_tool -id '@loader_path/.jbroot/Library/ControlCenter/Bundles/PicsewCC.bundle/PicsewCC' "$bundle/PicsewCC"
if command -v ldid >/dev/null 2>&1; then ldid -S "$bundle/PicsewCC" || true; fi

prefs_bundle="$root/Library/PreferenceBundles/ScrollshotCCPrefs.bundle"
if [[ -x "$prefs_bundle/ScrollshotCCPrefs" ]]; then
    install_name_tool -id '@loader_path/.jbroot/Library/PreferenceBundles/ScrollshotCCPrefs.bundle/ScrollshotCCPrefs' "$prefs_bundle/ScrollshotCCPrefs"
    if command -v ldid >/dev/null 2>&1; then ldid -S "$prefs_bundle/ScrollshotCCPrefs" || true; fi
fi

if [[ -d "$root/Library/MobileSubstrate/DynamicLibraries" ]]; then
    for dylib in "$root/Library/MobileSubstrate/DynamicLibraries/"*.dylib; do
        [[ -f "$dylib" ]] || continue
        base="$(basename "$dylib")"
        install_name_tool -id "@loader_path/.jbroot/Library/MobileSubstrate/DynamicLibraries/$base" "$dylib"
        if command -v ldid >/dev/null 2>&1; then ldid -S "$dylib" || true; fi
    done
fi

sed -i.bak 's/^Architecture:.*/Architecture: iphoneos-arm64e/; s/^Version:.*/Version: 1.0+roothide.1/' "$root/DEBIAN/control"
rm -f "$root/DEBIAN/control.bak"
mkdir -p "$(dirname "$dst")"
dpkg-deb -Zlzma --root-owner-group -b "$root" "$dst" || dpkg-deb -Zgzip --root-owner-group -b "$root" "$dst"
