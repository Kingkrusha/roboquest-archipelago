"""End-to-end test of the mod's native client against a real Archipelago server.

Generates a Roboquest seed with the repo's apworld, hosts it with Archipelago's MultiServer, and runs
rqap_harness (the mod's real connection code) against it: log in, read slot_data, check every location,
receive every item, send DeathLink and the goal. Then reconnects to check the item list is replayed
and the server recorded the goal.

    python mod/tests/integration/run.py --archipelago <Archipelago checkout> --harness <rqap_harness>

The Archipelago checkout needs its requirements installed in the Python that runs this script
(or pass --python).
"""

from __future__ import annotations

import argparse
import json
import os
import pickle
import shutil
import socket
import subprocess
import sys
import tempfile
import time
import zipfile
import zlib
from pathlib import Path

REPO = Path(__file__).resolve().parents[3]
WORLD = REPO / "apworld" / "roboquest"
SLOT = "RQTester"

YAML = f"""
name: {SLOT}
game: Roboquest
Roboquest:
  required_power_crystals: 4
  death_link: true
  data_logs: true
  stat_achievements: true
"""


def free_port() -> int:
    with socket.socket() as s:
        s.bind(("127.0.0.1", 0))
        return s.getsockname()[1]


def slot_data_keys() -> list[str]:
    sys.path.insert(0, str(REPO / "mod" / "tools"))
    import gen_lua_data  # noqa: E402

    return gen_lua_data.slot_data_keys()


def legacy_slot_data_keys() -> tuple[str, ...]:
    sys.path.insert(0, str(REPO / "mod" / "tools"))
    import gen_lua_data  # noqa: E402

    return gen_lua_data.LEGACY_SLOT_DATA_KEYS


def load_multidata(path: Path) -> dict:
    raw = path.read_bytes()
    # Format: one version byte, then zlib-compressed pickle (see MultiServer.Context.decompress).
    return pickle.loads(zlib.decompress(raw[1:]))


def run_harness(harness: Path, work: Path, port: int, extra: list[str], timeout: int) -> list[dict]:
    cmd = [str(harness), "--dir", str(work), "--server", f"localhost:{port}", "--slot", SLOT,
           "--keys", ",".join(slot_data_keys()), "--timeout", str(timeout), *extra]
    work.mkdir(parents=True, exist_ok=True)
    # cwd: APCpp caches the data package in the working directory.
    result = subprocess.run(cmd, cwd=work, capture_output=True, text=True, timeout=timeout + 30)
    events = [json.loads(line) for line in result.stdout.splitlines() if line.startswith("{")]
    if result.returncode != 0:
        print(result.stderr[-4000:])
        raise SystemExit(f"harness failed: {events[-1] if events else result.returncode}")
    return events


def main() -> int:
    parser = argparse.ArgumentParser()
    parser.add_argument("--archipelago", type=Path, required=True)
    parser.add_argument("--harness", type=Path, required=True)
    parser.add_argument("--python", default=sys.executable)
    parser.add_argument("--timeout", type=int, default=120)
    args = parser.parse_args()
    ap_dir = args.archipelago.resolve()
    harness = args.harness.resolve()

    # Archipelago otherwise asks on stdin to install missing packages.
    env = dict(os.environ, SKIP_REQUIREMENTS_UPDATE="1")

    shutil.rmtree(ap_dir / "worlds" / "roboquest", ignore_errors=True)
    shutil.copytree(WORLD, ap_dir / "worlds" / "roboquest", ignore=shutil.ignore_patterns("__pycache__"))

    with tempfile.TemporaryDirectory() as tmp_name:
        tmp = Path(tmp_name)
        players = tmp / "players"
        players.mkdir()
        (players / "roboquest.yaml").write_text(YAML, encoding="utf-8")
        output = tmp / "output"
        subprocess.run([args.python, "Generate.py", "--player_files_path", str(players), "--outputpath", str(output),
                        "--seed", "1234"], cwd=ap_dir, env=env, check=True, stdin=subprocess.DEVNULL,
                       stdout=subprocess.DEVNULL, timeout=600)
        zips = list(output.glob("*.zip"))
        assert len(zips) == 1, zips
        with zipfile.ZipFile(zips[0]) as z:
            name = next(n for n in z.namelist() if n.endswith(".archipelago"))
            z.extract(name, tmp)
        multidata_path = tmp / name
        sys.path.insert(0, str(ap_dir))  # the pickle references Archipelago's NetUtils
        multidata = load_multidata(multidata_path)
        locations = sorted(multidata["locations"][1])
        expected_items = sorted(item for item, player, _ in multidata["locations"][1].values() if player == 1)
        expected_items += [item for item in multidata.get("precollected_items", {}).get(1, [])]
        expected_items.sort()
        print(f"seed has {len(locations)} locations, {len(expected_items)} items for {SLOT}")

        port = free_port()
        server_log = (tmp / "server.log").open("w+")
        server = subprocess.Popen([args.python, "MultiServer.py", str(multidata_path), "--port", str(port),
                                   "--host", "127.0.0.1", "--loglevel", "info"],
                                  cwd=ap_dir, env=env, stdin=subprocess.DEVNULL, stdout=server_log,
                                  stderr=subprocess.STDOUT)
        try:
            deadline = time.time() + 60
            while True:
                try:
                    socket.create_connection(("127.0.0.1", port), timeout=1).close()
                    break
                except OSError:
                    if time.time() > deadline:
                        raise SystemExit("server did not start")
                    time.sleep(0.5)

            work = tmp / "mod"
            scouts = locations[:5]
            events = run_harness(harness, work, port, [
                "--scout", ",".join(map(str, scouts)),
                "--check", ",".join(map(str, locations)),
                "--expect-items", str(len(expected_items)),
                "--death", "--goal",
            ], args.timeout)
            connected = next(e for e in events if e["event"] == "connected")
            slot_data = connected["slot_data"]
            assert slot_data["required_power_crystals"] == 4, slot_data
            assert slot_data["death_link"] == 1, slot_data
            # Every key a current seed sends; the legacy ones are only for older seeds.
            current = set(slot_data_keys()) - set(legacy_slot_data_keys())
            assert current <= set(slot_data), current - set(slot_data)
            assert slot_data["achievement_ids"]["Achievement: Max Level"] == "MAX_LEVEL_REACHED"
            items = [e for e in events if e["event"] == "items"][-1]["items"]
            assert sorted(items) == expected_items, (len(items), len(expected_items))
            assert any(e["event"] == "goal_sent" for e in events)
            scouted = {e["location"]: e for e in events if e["event"] == "scouted"}
            assert sorted(scouted) == sorted(scouts), scouted
            for location, e in scouted.items():
                item, player, flags = multidata["locations"][1][location]
                assert (e["item"], e["player"], e["flags"]) == (item, player, flags), e
                assert e["own"] == (player == 1) and e["item_name"] and e["player_name"] == SLOT, e
            print(f"first session: slot_data ok, {len(scouted)} locations scouted, {len(locations)} checks sent, "
                  f"{len(items)} items received")

            # The profile now belongs to this seed and remembers every check.
            state = json.loads((work / "profiles" / "archipelago" / "ap_state.json").read_text())
            assert state["seed"] and state["goal_done"] is True
            assert sorted(state["checked"]) == locations

            # Reconnect: the server replays every item and the profile is accepted.
            events = run_harness(harness, work, port, ["--expect-items", str(len(expected_items))], args.timeout)
            items = [e for e in events if e["event"] == "items"][-1]["items"]
            assert sorted(items) == expected_items
            print("second session: items replayed")

            time.sleep(1)
            server_log.seek(0)
            log = server_log.read()
            assert "has completed their goal" in log, log[-3000:]
            print("server recorded the goal")
        finally:
            server.terminate()
            server.wait(timeout=30)
            server_log.close()
    print("integration test passed")
    return 0


if __name__ == "__main__":
    sys.exit(main())
