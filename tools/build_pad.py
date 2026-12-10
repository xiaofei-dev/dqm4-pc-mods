"""Build the optional read-only pad helper in an x64 VS Developer Command Prompt."""
import argparse
from pathlib import Path
import subprocess
from tempfile import TemporaryDirectory


ROOT = Path(__file__).resolve().parents[1]
PREFIXES = (
    "??0Lua@LuaMadeSimple@", "??1Lua@LuaMadeSimple@",
    "?prepare_new_table@Lua@LuaMadeSimple@", "?set_bool@Lua@LuaMadeSimple@",
    "?set_integer@Lua@LuaMadeSimple@", "?set_string@Lua@LuaMadeSimple@",
    "?fuse_pair@Table@Lua@LuaMadeSimple@", "?make_local@Table@Lua@LuaMadeSimple@",
    "?set_has_userdata@Table@Lua@LuaMadeSimple@", "?add_function_value_internal@Table@Lua@LuaMadeSimple@",
)


def build(host, headers, output):
    exports = subprocess.check_output(["dumpbin", "/nologo", "/exports", host]).decode("mbcs", "replace")
    symbols = {word for word in exports.split() if word.startswith(PREFIXES)}
    missing = [p for p in PREFIXES if not any(sym.startswith(p) for sym in symbols)]
    if missing:
        raise ValueError("Missing UE4SS exports: " + ", ".join(missing))
    output.mkdir(parents=True, exist_ok=True)
    dll = output / "synthesis_pad.dll"
    with TemporaryDirectory() as temp:
        stage = Path(temp)
        (stage / "host.def").write_text("LIBRARY UE4SS.dll\nEXPORTS\n" + "\n".join(sorted(symbols)), encoding="ascii")
        subprocess.run(["lib", "/nologo", "/machine:x64", "/def:host.def", "/out:host.lib"], cwd=stage, check=True)
        subprocess.run(["cl", "/nologo", "/O2", "/W4", "/MD", "/EHsc", "/LD", "/utf-8", "/std:c++latest",
                        "/I" + str(headers), ROOT / "native/SynthesisAssist/pad.cpp", "host.lib", "user32.lib",
                        "/link", "/Brepro", "/INCREMENTAL:NO", "/OUT:" + str(dll), "/IMPLIB:helper.lib"],
                       cwd=stage, check=True)
    return dll


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--ue4ss", type=Path, required=True, help="matching installed UE4SS.dll")
    parser.add_argument("--headers", type=Path, default=ROOT / "build/deps/include")
    parser.add_argument("--output", type=Path, default=ROOT / "build/native/SynthesisAssist")
    args = parser.parse_args()
    print(build(args.ue4ss.resolve(), args.headers.resolve(), args.output.resolve()))
