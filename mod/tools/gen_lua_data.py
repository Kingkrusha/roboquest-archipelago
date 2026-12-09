"""Generates the mod's Scripts/rqap_ids.lua from the apworld, so names and IDs can't drift apart.

    python mod/tools/gen_lua_data.py          # rewrite the file
    python mod/tools/gen_lua_data.py --check  # exit 1 if the file is out of date (CI)

Reads apworld/roboquest/data.py (plain Python, loaded on its own) and the slot_data keys from
fill_slot_data in apworld/roboquest/world.py. Needs no Archipelago install.
"""

from __future__ import annotations

import argparse
import ast
import importlib.util
import sys
from pathlib import Path

REPO = Path(__file__).resolve().parents[2]
WORLD_DIR = REPO / "apworld" / "roboquest"
OUTPUT = REPO / "mod" / "game" / "RoboquestAP" / "Scripts" / "rqap_ids.lua"


def load_data():
    sys.path.insert(0, str(WORLD_DIR))  # data.py imports compendium.py next to it
    spec = importlib.util.spec_from_file_location("roboquest_data", WORLD_DIR / "data.py")
    module = importlib.util.module_from_spec(spec)
    sys.modules[spec.name] = module  # dataclasses needs the module registered
    spec.loader.exec_module(module)
    return module


LEGACY_SLOT_DATA_KEYS = ("card_checks", "card_filler", "card_items", "card_multiplier")


def slot_data_keys() -> list[str]:
    tree = ast.parse((WORLD_DIR / "world.py").read_text(encoding="utf-8"))
    for node in ast.walk(tree):
        if isinstance(node, ast.FunctionDef) and node.name == "fill_slot_data":
            keys: list[str] = []
            for inner in ast.walk(node):
                if isinstance(inner, ast.Call) and getattr(inner.func, "attr", None) == "as_dict":
                    keys += [arg.value for arg in inner.args if isinstance(arg, ast.Constant)]
                if isinstance(inner, ast.Subscript) and isinstance(inner.ctx, ast.Store):
                    if isinstance(inner.slice, ast.Constant) and isinstance(inner.slice.value, str):
                        keys.append(inner.slice.value)
            if keys:
                # Keys older seeds still send, which the mod reads for them (the card options before 2026-12-07).
                keys += [key for key in LEGACY_SLOT_DATA_KEYS if key not in keys]
                return keys
    raise SystemExit("could not find the slot_data keys in fill_slot_data (world.py)")


def lua_value(value, indent: str = "") -> str:
    inner = indent + "    "
    if isinstance(value, bool):
        return "true" if value else "false"
    if isinstance(value, (int, float)):
        return repr(value)
    if isinstance(value, str):
        escaped = value.replace("\\", "\\\\").replace('"', '\\"')
        return f'"{escaped}"'
    if isinstance(value, (list, tuple)):
        if not value:
            return "{}"
        if all(not isinstance(v, (dict, list, tuple)) for v in value):
            return "{ " + ", ".join(lua_value(v) for v in value) + " }"
        return "{\n" + "".join(f"{inner}{lua_value(v, inner)},\n" for v in value) + indent + "}"
    if isinstance(value, dict):
        if not value:
            return "{}"
        lines = []
        for key, v in value.items():
            key_text = key if key.isidentifier() else f"[{lua_value(key)}]"
            lines.append(f"{inner}{key_text} = {lua_value(v, inner)},\n")
        return "{\n" + "".join(lines) + indent + "}"
    raise TypeError(f"cannot write {type(value)} to Lua")


def build() -> str:
    data = load_data()
    tables = {
        "GAME": data.GAME_NAME,
        "SLOT_DATA_KEYS": slot_data_keys(),
        "ITEMS": dict(sorted(data.ITEM_NAME_TO_ID.items(), key=lambda kv: kv[1])),
        "LOCATIONS": dict(sorted(data.LOCATION_NAME_TO_ID.items(), key=lambda kv: kv[1])),
        "POWER_CRYSTAL": data.POWER_CRYSTAL,
        "POWER_CRYSTAL_COUNT": data.POWER_CRYSTAL_COUNT,
        "STARTING_CLASS": data.STARTING_CLASS,
        "CLASSES": list(data.CLASSES),
        "DIFFICULTY_ROWS": list(data.DIFFICULTY_ROWS),
        "GADGETS": list(data.GADGETS),
        "KEY_ITEMS": list(data.KEY_ITEMS),
        "BASECAMP_NPCS": list(data.BASECAMP_NPCS),
        "SPECIAL_WEAPONS": list(data.SPECIAL_WEAPONS),
        "COMPENDIUM_FILLER": list(data.COMPENDIUM_FILLER),
        "PICKUP_FILLER": list(data.PICKUP_FILLER),
        "TRAPS": list(data.TRAPS),
        "ENDLESS_MODE": data.ENDLESS_MODE,
        # Location names by what the game reports.
        "STAGE_ENTRY": {s: data.stage_entry_name(s) for s in data.ENTRY_STAGES},
        "BOSS_BY_STAGE": {stage: data.boss_location_name(boss) for boss, stage in data.BOSSES},
        "BOSS_BY_CARD": {row: data.boss_card_location_name(row) for row in data.BOSS_CHECK_ROWS},
        "CRYSTAL_BY_STAGE": {stage: data.crystal_location_name(stage) for stage in data.POWER_CRYSTAL_STAGES},
        "POWER_CRYSTAL_STAGES": list(data.POWER_CRYSTAL_STAGES),
        "GADGET_FIND": {g: f"Find Gadget: {g}" for g in data.LEVEL_GADGETS},
        "KEY_FIND": {key: f"Find {key}" for key in data.KEY_ITEMS},
        "QUEST_ITEM_FIND": {item: f"Find {item}" for item in data.QUEST_ITEMS},
        "QUEST_ITEMS": list(data.QUEST_ITEMS),
        "CLASS_SPOT": {c: f"Class Unlock Spot: {c}" for c in data.UNLOCKABLE_CLASSES},
        "QUEST": {q: f"Quest: {q}" for q in data.NPC_QUESTS},
        # Only the upgrades the world really has: scouting a location the seed lacks fails the whole
        # request on the server (test 7: the basecamp descriptions never changed).
        "BASECAMP_UPGRADES": [{"name": name, "levels": levels} for name, levels in data.AVAILABLE_UPGRADES],
        "BASECAMP_PURCHASE": {
            name: data.basecamp_purchase_names(name, levels) for name, levels in data.AVAILABLE_UPGRADES
        },
        "DATA_LOG": {row: data.data_log_location_name(row) for row in data.DATA_LOG_CHECK_ROWS},
        # Named items (Dominic, 2026-12-02): each card and Data Log is its own item; a card is also its own
        # check, with the same name.
        "DATA_LOG_ITEM": {row: data.data_log_item_name(row) for row in data.DATA_LOG_CHECK_ROWS},
        "WEAPON_CARD": {row: data.weapon_card_name(row) for row in data.WEAPONS},
        "ENEMY_CARD": {row: data.enemy_card_name(row) for row in data.ENEMIES},
        "WEAPON_CARD_CHECK_ROWS": list(data.WEAPON_CARD_CHECK_ROWS),
    }
    for name in tables["BOSS_BY_STAGE"].values():
        assert name in data.LOCATION_NAME_TO_ID, name

    out = [
        "-- Generated by mod/tools/gen_lua_data.py from apworld/roboquest. Do not edit by hand.",
        "-- Names and IDs must match the apworld exactly; rerun the generator after changing data.py.",
        "return " + lua_value(tables),
    ]
    return "\n".join(out) + "\n"


def main() -> int:
    parser = argparse.ArgumentParser()
    parser.add_argument("--check", action="store_true", help="fail if the generated file is out of date")
    args = parser.parse_args()
    text = build()
    if args.check:
        current = OUTPUT.read_text(encoding="utf-8") if OUTPUT.exists() else ""
        if current != text:
            print(f"{OUTPUT.relative_to(REPO)} is out of date; run python mod/tools/gen_lua_data.py")
            return 1
        print(f"{OUTPUT.relative_to(REPO)} is up to date")
        return 0
    OUTPUT.parent.mkdir(parents=True, exist_ok=True)
    OUTPUT.write_text(text, encoding="utf-8", newline="\n")
    print(f"wrote {OUTPUT.relative_to(REPO)}")
    return 0


if __name__ == "__main__":
    sys.exit(main())
