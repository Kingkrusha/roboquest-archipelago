"""Packages the mod with the UE4SS it was built against, ready to unzip into the game.

    python mod/tools/package.py --ue4ss-src <RE-UE4SS checkout> --build-dir <cmake build dir> --out RoboquestAP.zip

Zip layout (unzip into RoboQuest\\RoboQuest\\Binaries\\Win64):
    dwmapi.dll                      UE4SS's loader
    ue4ss/UE4SS.dll, UE4SS-settings.ini
    ue4ss/Mods/...                  UE4SS's standard mods (console, keybinds, shared Lua helpers)
    ue4ss/Mods/RoboquestAP/         this mod: dlls/main.dll and RoboquestAP-SaveGuard.exe, Scripts/, enabled.txt,
                                    config.example.json, licenses/ (this project's and every bundled library's)

--out may be a folder: the zip is then named RoboquestAP-<version>.zip (version from mod/src/core/Version.hpp).

A C++ mod only works with the exact UE4SS build it was compiled against, so the two ship together.
"""

from __future__ import annotations

import argparse
import json
import re
import shutil
import sys
import tempfile
import zipfile
from pathlib import Path

REPO = Path(__file__).resolve().parents[2]
MOD_DIR = REPO / "mod" / "game" / "RoboquestAP"
VERSION_HPP = REPO / "mod" / "src" / "core" / "Version.hpp"
DEV_ONLY_MODS = {"ActorDumperMod", "jsbLuaProfilerMod"}
SETTINGS = {
    "EnableHotReloadSystem": "0",
    "bUseUObjectArrayCache": "false",
}


def find_one(build_dir: Path, name: str) -> Path:
    found = [p for p in build_dir.rglob(name) if "_deps" not in p.parts]
    if len(found) != 1:
        raise SystemExit(f"expected one {name} in {build_dir}, found {found}")
    return found[0]


def mod_version() -> str:
    match = re.search(r'kVersion\s*=\s*"([^"]+)"', VERSION_HPP.read_text(encoding="utf-8"))
    if not match:
        raise SystemExit(f"no kVersion in {VERSION_HPP}")
    return match.group(1)


def license_files(ue4ss_src: Path, build_dir: Path) -> dict[str, Path]:
    """Every license the zip must carry: this project's and those of what main.dll and UE4SS are built from
    (THIRD_PARTY_NOTICES.md). Missing ones stop the packaging."""
    apcpp = build_dir / "_deps" / "apcpp-src"
    files = {
        "RoboquestAP-LICENSE.txt": REPO / "LICENSE",
        "THIRD_PARTY_NOTICES.md": REPO / "THIRD_PARTY_NOTICES.md",
        "UE4SS-LICENSE.txt": ue4ss_src / "LICENSE",
        "APCpp-LGPL-2.1.txt": apcpp / "LICENSE",
        "IXWebSocket-LICENSE.txt": apcpp / "IXWebSocket" / "LICENSE.txt",
        "JsonCpp-LICENSE.txt": apcpp / "jsoncpp" / "LICENSE",
        "zlib-LICENSE.txt": apcpp / "zlib" / "LICENSE",
    }
    # APCpp unpacks Mbed TLS into its build folder on Windows.
    mbedtls = sorted(build_dir.rglob("mbedtls-*/LICENSE"))
    if mbedtls:
        files["MbedTLS-LICENSE.txt"] = mbedtls[0]
    missing = [str(path) for path in files.values() if not path.is_file()]
    if missing:
        raise SystemExit("license files not found: " + ", ".join(missing))
    return files


def main() -> int:
    parser = argparse.ArgumentParser()
    parser.add_argument("--ue4ss-src", type=Path, required=True)
    parser.add_argument("--build-dir", type=Path, required=True)
    parser.add_argument("--out", type=Path, required=True)
    args = parser.parse_args()
    assets = args.ue4ss_src / "assets"
    out = args.out
    if out.suffix.lower() != ".zip":
        out = out / f"RoboquestAP-{mod_version()}.zip"
    licenses = license_files(args.ue4ss_src, args.build_dir)

    with tempfile.TemporaryDirectory() as tmp_name:
        root = Path(tmp_name)
        ue4ss = root / "ue4ss"
        mods = ue4ss / "Mods"
        mods.mkdir(parents=True)

        shutil.copy2(find_one(args.build_dir, "dwmapi.dll"), root / "dwmapi.dll")
        shutil.copy2(find_one(args.build_dir, "UE4SS.dll"), ue4ss / "UE4SS.dll")

        settings = (assets / "UE4SS-settings.ini").read_text(encoding="utf-8")
        for key, value in SETTINGS.items():
            settings = re.sub(rf"^{key}\s*=.*$", f"{key} = {value}", settings, flags=re.MULTILINE)
        (ue4ss / "UE4SS-settings.ini").write_text(settings, encoding="utf-8")

        for entry in (assets / "Mods").iterdir():
            if entry.is_dir() and entry.name not in DEV_ONLY_MODS:
                shutil.copytree(entry, mods / entry.name)
        mods_txt = [line for line in (assets / "Mods" / "mods.txt").read_text(encoding="utf-8").splitlines()
                    if not any(mod in line for mod in DEV_ONLY_MODS)]
        (mods / "mods.txt").write_text("RoboquestAP : 1\n" + "\n".join(mods_txt) + "\n", encoding="utf-8")
        mods_json = [m for m in json.loads((assets / "Mods" / "mods.json").read_text(encoding="utf-8"))
                     if m["mod_name"] not in DEV_ONLY_MODS]
        mods_json.insert(0, {"mod_name": "RoboquestAP", "mod_enabled": True})
        (mods / "mods.json").write_text(json.dumps(mods_json, indent=4), encoding="utf-8")

        mod = mods / "RoboquestAP"
        shutil.copytree(MOD_DIR, mod)
        (mod / "dlls").mkdir()
        shutil.copy2(find_one(args.build_dir, "main.dll"), mod / "dlls" / "main.dll")
        shutil.copy2(find_one(args.build_dir, "RoboquestAP-SaveGuard.exe"), mod / "dlls" / "RoboquestAP-SaveGuard.exe")
        (mod / "licenses").mkdir()
        for name, path in licenses.items():
            shutil.copy2(path, mod / "licenses" / name)

        out.parent.mkdir(parents=True, exist_ok=True)
        with zipfile.ZipFile(out, "w", zipfile.ZIP_DEFLATED) as z:
            for path in sorted(root.rglob("*")):
                if path.is_file():
                    z.write(path, path.relative_to(root).as_posix())
    print(f"wrote {out}")
    return 0


if __name__ == "__main__":
    sys.exit(main())
