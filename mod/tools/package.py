"""Packages the mod with the UE4SS it was built against, ready to unzip into the game.

    python mod/tools/package.py --ue4ss-src <RE-UE4SS checkout> --build-dir <cmake build dir> --out RoboquestAP.zip

Zip layout (unzip into RoboQuest\\RoboQuest\\Binaries\\Win64):
    dwmapi.dll                      UE4SS's loader
    ue4ss/UE4SS.dll, UE4SS-settings.ini
    ue4ss/Mods/...                  UE4SS's standard mods (console, keybinds, shared Lua helpers)
    ue4ss/Mods/RoboquestAP/         this mod: dlls/main.dll and RoboquestAP-SaveGuard.exe, Scripts/, enabled.txt,
                                    config.example.json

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

MOD_DIR = Path(__file__).resolve().parents[1] / "game" / "RoboquestAP"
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


def main() -> int:
    parser = argparse.ArgumentParser()
    parser.add_argument("--ue4ss-src", type=Path, required=True)
    parser.add_argument("--build-dir", type=Path, required=True)
    parser.add_argument("--out", type=Path, required=True)
    args = parser.parse_args()
    assets = args.ue4ss_src / "assets"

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

        args.out.parent.mkdir(parents=True, exist_ok=True)
        with zipfile.ZipFile(args.out, "w", zipfile.ZIP_DEFLATED) as z:
            for path in sorted(root.rglob("*")):
                if path.is_file():
                    z.write(path, path.relative_to(root).as_posix())
    print(f"wrote {args.out}")
    return 0


if __name__ == "__main__":
    sys.exit(main())
