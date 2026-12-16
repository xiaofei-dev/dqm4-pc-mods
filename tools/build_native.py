"""Build the six Windows runtime DLLs in an x64 Visual Studio Developer Command Prompt."""
import argparse
from pathlib import Path
import subprocess
from tempfile import TemporaryDirectory


ROOT = Path(__file__).resolve().parents[1]
PREFIXES = ("??0Lua@LuaMadeSimple@", "??1Lua@LuaMadeSimple@", "?get_string@Lua@LuaMadeSimple@",
            "?is_string@Lua@LuaMadeSimple@", "?set_bool@Lua@LuaMadeSimple@", "?set_nil@Lua@LuaMadeSimple@",
            "?set_integer@Lua@LuaMadeSimple@", "?set_string@Lua@LuaMadeSimple@",
            "?FindAllOf@UObjectGlobals@Unreal@RC@@YAXPEB_W", "?GetFullName@UObject@Unreal@RC@@QEBA",
            "?GetInternalIndex@UObjectBase@Unreal@RC@@QEAA", "?GetUObject@FUObjectItem@",
            "?GetNumElements@FUObjectArray@", "?IndexToObject@FUObjectArray@", "?IsInGameThread@Unreal@",
            "?IsUnreachable@FUObjectItem@", "?IsPendingKill@FUObjectItem@")


def build(host, headers, minhook, output, *, synthesis_only=False):
    output.mkdir(parents=True, exist_ok=True)
    with TemporaryDirectory() as staging:
        stage = Path(staging)
        def run(*command):
            subprocess.run(command, cwd=stage, check=True)

        exports = subprocess.check_output(["dumpbin", "/nologo", "/exports", host]).decode("mbcs", "replace")
        symbols = {word for word in exports.split() if word.startswith(PREFIXES)}
        missing = [prefix for prefix in PREFIXES if not any(s.startswith(prefix) for s in symbols)]
        if missing:
            raise ValueError("Incompatible UE4SS DLL; missing exports: " + ", ".join(missing))
        (stage / "host.def").write_text("LIBRARY UE4SS.dll\nEXPORTS\n" + "\n".join(sorted(symbols)), encoding="ascii")
        run("lib", "/nologo", "/machine:x64", "/def:host.def", "/out:host.lib")

        def compile_dll(mod, source, dll, *extra):
            dest = output / mod
            dest.mkdir(exist_ok=True)
            run("cl", "/nologo", "/O2", "/W4", "/MD", "/EHsc", "/LD", "/utf-8", "/std:c++latest",
                "/I" + str(headers), *extra, ROOT / "native" / mod / source, "host.lib",
                "/link", "/Brepro", "/INCREMENTAL:NO", "/OUT:" + str(dest / dll), "/IMPLIB:helper.lib")

        if not synthesis_only:
            compile_dll("MinimapExplorer", "chest_flags.cpp", "minimap_chest_rewards_v2.dll")
        compile_dll("SynthesisAssist", "roster.cpp", "synthesis_roster.dll")
        compile_dll("SynthesisAssist", "batch_backup.cpp", "synthesis_backup.dll")
        compile_dll("SynthesisAssist", "controller.cpp", "synthesis_selection.dll")
        compile_dll("SynthesisAssist", "controller.cpp", "synthesis_controller.dll", "/DSYNTHESIS_UI_ACTIONS")
        if synthesis_only:
            return
        files = [minhook / "src" / name for name in ("buffer.c", "hook.c", "trampoline.c", "hde/hde64.c")]
        run("cl", "/nologo", "/O2", "/MD", "/c", *files)
        (stage / "minhook-license.txt").write_bytes((minhook / "LICENSE.txt").read_bytes())
        (stage / "notices.rc").write_text('MINHOOK_LICENSE RCDATA "minhook-license.txt"\n', encoding="ascii")
        run("rc", "/nologo", "notices.rc")
        compile_dll("GamePace", "throw_guard.cpp", "scout_throw_guard_104.dll", "/I" + str(minhook / "include"),
                    *(f.stem + ".obj" for f in files), "notices.res")


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--ue4ss", type=Path, required=True, help="path to the matching installed UE4SS.dll")
    parser.add_argument("--headers", type=Path, required=True, help="include root for Lua, LuaMadeSimple and fmt")
    parser.add_argument("--synthesis-only", action="store_true", help="build only the four synthesis helpers, without MinHook")
    parser.add_argument("--minhook", type=Path, help="root of the MinHook v1.3.4 source tree")
    parser.add_argument("--output", type=Path, default=ROOT / "build/native")
    args = parser.parse_args()
    if not args.synthesis_only and not args.minhook:
        parser.error("--minhook is required for a full build")
    build(args.ue4ss.resolve(), args.headers.resolve(), args.minhook and args.minhook.resolve(),
          args.output.resolve(), synthesis_only=args.synthesis_only)
