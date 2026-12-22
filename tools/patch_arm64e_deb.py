#!/usr/bin/env python3
"""Theos Linux ld emits arm64e with cpusubtype 0x2 (ABI 0), even though the
objects were compiled with the PAC ABI. Flip the arm64e slice to 0x80000002
and re-sign, so dyld on iOS 15/16 accepts it."""
import glob
import os
import shutil
import struct
import subprocess
import sys
import tempfile


def patch_slice(path: str) -> None:
    archs = subprocess.check_output(["llvm-lipo", "-archs", path], text=True).split()
    if "arm64e" not in archs:
        return
    tmp = tempfile.mkdtemp(prefix="ae-")
    try:
        thin = os.path.join(tmp, "fat_arm64e")
        subprocess.check_call(["llvm-lipo", "-thin", "arm64e", path, "-output", thin])
        data = bytearray(open(thin, "rb").read())
        if struct.unpack_from("<I", data, 0)[0] != 0xFEEDFACF:
            raise SystemExit(f"not a thin arm64e Mach-O: {path}")
        struct.pack_into("<I", data, 8, 0x80000002)
        open(thin, "wb").write(data)
        parts = []
        for arch in archs:
            if arch == "arm64e":
                parts.append(thin)
            else:
                out = os.path.join(tmp, f"fat_{arch}")
                subprocess.check_call(["llvm-lipo", "-thin", arch, path, "-output", out])
                parts.append(out)
        merged = os.path.join(tmp, "merged")
        subprocess.check_call(["llvm-lipo", "-create", *parts, "-output", merged])
        shutil.copyfile(merged, path)
        os.chmod(path, 0o755)
        subprocess.check_call(["ldid", "-S", path])
        print(f"patched arm64e ABI: {path}")
    finally:
        shutil.rmtree(tmp, ignore_errors=True)


def patch_deb(deb: str) -> None:
    root = tempfile.mkdtemp(prefix="deb-")
    try:
        subprocess.check_call(["dpkg-deb", "-R", deb, root])
        for pattern in (
            "Library/ControlCenter/Bundles/PicsewCC.bundle/PicsewCC",
            "Library/PreferenceBundles/ScrollshotCCPrefs.bundle/ScrollshotCCPrefs",
            "var/jb/Library/ControlCenter/Bundles/PicsewCC.bundle/PicsewCC",
            "var/jb/Library/PreferenceBundles/ScrollshotCCPrefs.bundle/ScrollshotCCPrefs",
        ):
            for path in glob.glob(os.path.join(root, pattern)):
                patch_slice(path)
        installed = int(subprocess.check_output(["du", "-sk", root], text=True).split()[0])
        control = os.path.join(root, "DEBIAN", "control")
        lines = open(control, encoding="utf-8").read().splitlines()
        for i, line in enumerate(lines):
            if line.startswith("Installed-Size:"):
                lines[i] = f"Installed-Size: {installed}"
                break
        open(control, "w", encoding="utf-8").write("\n".join(lines) + "\n")
        os.chmod(os.path.join(root, "DEBIAN", "preinst"), 0o755)
        subprocess.check_call(["dpkg-deb", "-Zxz", "--root-owner-group", "-b", root, deb],
                              stdout=subprocess.DEVNULL)
        print(f"repacked: {deb}")
    finally:
        shutil.rmtree(root, ignore_errors=True)


if __name__ == "__main__":
    for item in sys.argv[1:]:
        patch_deb(item)
