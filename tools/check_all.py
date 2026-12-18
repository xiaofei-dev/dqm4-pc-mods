"""Run the Windows release checks. Never launch the game or change its settings."""
import argparse
import os
from pathlib import Path
import shutil
import subprocess
import sys
import unittest

ROOT = Path(__file__).resolve().parents[1]


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--win64", type=Path, required=True, help="Game Binaries/Win64 directory")
    parser.add_argument("--hub-scripts", type=Path, help="Override the installed Hub for an isolated SDK test")
    args = parser.parse_args()
    win64 = args.win64.resolve()
    hub = (args.hub_scripts or win64 / "ue4ss/Mods/ModHub/Scripts").resolve()
    os.chdir(ROOT)
    if not __debug__ or os.name != "nt" or not shutil.which("cl") or not shutil.which("dumpbin"):
        parser.error("Use a Windows x64 MSVC shell and Python without -O")
    for required in (hub / "mh/registry.lua", hub / "modhub/client.lua", hub / "mh/online.lua",
                     win64 / "ue4ss/UE4SS.dll", win64 / "DragonQuestMonsters4-Win64-Shipping.exe",
                     Path("build/deps/include/LuaMadeSimple/LuaMadeSimple.hpp")):
        if not required.is_file():
            parser.error(f"Missing {required}. Check docs/building.md")
    os.environ["DQM4_HUB_SCRIPTS"] = str(hub)
    os.environ["PYTHONDONTWRITEBYTECODE"] = "1"
    os.environ.pop("PARTY_SWAP_TEST_SCRIPTS", None)

    def run(*cmd):
        print("+", *cmd, flush=True)
        subprocess.run(cmd, check=True)

    def py(*cmd):
        run(sys.executable, "-B", *cmd)

    py("tools/check_incident.py")
    py("tools/review_source.py")
    py("tools/check_release.py")
    py("tools/check_hub_languages.py", "mods/GamePace", "mods/MinimapExplorer", "--hub-scripts", hub)
    py("tools/check_synthesis_hub.py", "--hub-scripts", hub)
    py("tools/build_party.py", "--host", win64 / "ue4ss/UE4SS.dll", "--headers", "build/deps/include")
    run(shutil.which("pwsh") or "powershell.exe", "-NoProfile", "-File", "native/DQM4Launcher/build.ps1", "-Test")
    party = Path("tests/party_swap")
    for case in ("test_lua", "test_shop_ui", "test_input_pipeline"):
        py(party / (case + ".py"))
    py(party / "test_hub_online.py", hub)
    py(party / "test_startup.py", win64, "native/DQM4Launcher/out/Tests.exe", hub)
    py(party / "verify_package.py", win64)
    suite = unittest.defaultTestLoader.discover("tests", pattern="test_*.py")
    result = unittest.TextTestRunner(verbosity=2).run(suite)
    if not result.testsRun or not result.wasSuccessful() or result.skipped:
        raise SystemExit("Incomplete suite. Review the failures and skipped tests above.")
    print(f"PASS: {result.testsRun} tests, no skips. Offline checks only.")


if __name__ == "__main__":
    main()
