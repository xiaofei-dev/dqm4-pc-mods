"""Run in an x64 MSVC developer shell with UE4SS.dll and its matching headers."""
import argparse
from pathlib import Path
import subprocess, tempfile, shutil

root=Path(__file__).resolve().parents[1]
symbols = ("??0Lua@LuaMadeSimple@", "??1Lua@LuaMadeSimple@",
           "?prepare_new_table@Lua@LuaMadeSimple@", "?set_bool@Lua@LuaMadeSimple@",
           "?set_integer@Lua@LuaMadeSimple@", "?get_integer@Lua@LuaMadeSimple@",
           "?set_string@Lua@LuaMadeSimple@", "?fuse_pair@Table@Lua@LuaMadeSimple@",
           "?make_local@Table@Lua@LuaMadeSimple@", "?set_has_userdata@Table@Lua@LuaMadeSimple@",
           "?add_function_value_internal@Table@Lua@LuaMadeSimple@",
           "?GetUObject@FUObjectItem@", "?GetNumElements@FUObjectArray@", "?IndexToObject@FUObjectArray@",
           "?IsInGameThread@Unreal@", "?IsUnreachable@FUObjectItem@", "?IsPendingKill@FUObjectItem@")
def build(host,headers):
    scripts=root/"build/native/PartySwap"
    scripts.mkdir(parents=True,exist_ok=True)
    binding=subprocess.check_output(["dumpbin","/nologo","/exports",host]).decode("mbcs","replace")
    exports=sorted({name for name in binding.split() if name.startswith(symbols)})
    for p in symbols:
        if not any(name.startswith(p) for name in exports): raise RuntimeError(p)
    with tempfile.TemporaryDirectory() as directory:
        tmp=Path(directory)
        def run(*args):
            subprocess.run(args,cwd=tmp,check=True)
        (tmp/"host.def").write_text("LIBRARY UE4SS.dll\nEXPORTS\n"+"\n".join(exports),encoding="ascii")
        run("lib","/nologo","/machine:x64","/def:host.def","/out:host.lib")
        cl=("cl","/nologo","/MD","/O2","/W4","/EHsc","/utf-8","/std:c++latest")
        run(*cl,"/LD","/I"+str(headers),root/"native/PartySwap/bridge.cpp","host.lib","user32.lib",
            "/link","/Brepro","/INCREMENTAL:NO","/OUT:party_swap_117.dll")
        run(*cl,"/WX",root/"tests/party_swap/test_engine.cpp","/Fe:test_engine.exe")
        run(tmp/"test_engine.exe")
        run(*cl,"/WX",root/"tests/party_swap/test_controller.cpp","/Fe:test_controller.exe")
        run(tmp/"test_controller.exe")
        run(*cl,"/WX",root/"tests/party_swap/test_extras.cpp","/Fe:test_extras.exe")
        run(tmp/"test_extras.exe")
        shutil.copyfile(tmp/"party_swap_117.dll",scripts/"party_swap_117.dll")

if __name__=="__main__":
    parser=argparse.ArgumentParser()
    parser.add_argument("--host",type=Path,required=True)
    parser.add_argument("--headers",type=Path,required=True)
    args=parser.parse_args()
    build(args.host.resolve(),args.headers.resolve())
