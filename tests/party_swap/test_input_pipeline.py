"""Run the packaged Lua state machine against the C++ pad reader, without the game."""
from pathlib import Path
import ctypes
import subprocess
import tempfile
from lupa.lua54 import LuaRuntime

root = Path(__file__).resolve().parents[2]
source = r'''
#define WIN32_LEAN_AND_MEAN
#include <windows.h>
#include <Xinput.h>
#include "pad_hold.hpp"
party::PadHold gate;
extern "C" __declspec(dllexport) int readInput(unsigned t,int buttons,int *out){
    XINPUT_STATE s{};
    s.Gamepad.wButtons=WORD(buttons);
    gate.filter(0,s,t,true);
    auto e=gate.service(t,true,1000,false);
    out[0]=e.source;out[1]=e.ticket;out[2]=e.fire;
    return s.Gamepad.wButtons;
}
extern "C" __declspec(dllexport) int decide(unsigned n,int ok){
    return gate.decide(n,ok!=0);
}
'''
with tempfile.TemporaryDirectory() as d:
    path=Path(d)
    (path/"test.cpp").write_text(source,encoding="utf-8")
    subprocess.run(["cl","/nologo","/LD","/O2","/W4","/WX","/std:c++latest",
                    "/I"+str(root/"native/PartySwap"),"test.cpp"],cwd=d,check=True)
    dll=ctypes.CDLL(str(path/"test.dll"))
    vm=LuaRuntime(unpack_returned_tuples=True)
    words=(ctypes.c_int*3)()
    vm.globals().logic=vm.execute((root/"mods/PartySwap/Scripts/party_logic.lua").read_text())
    def poll(t,mask):
        game_buttons=dll.readInput(t,mask,words)
        return game_buttons,words[0],words[1],bool(words[2])
    vm.globals().sample=poll
    vm.globals().grant=lambda n,b: bool(dll.decide(n,int(b)))
    vm.execute(r'''
        local gestures,confirms,mode,ms,last=0,0,1,100,0
        local step=logic.new(function()
            if mode==0 then return nil,"dialogue" end
            return {mode=mode,data=9,state=mode,owner=mode}
        end,function(scene)
            assert(scene.mode==mode)
            gestures=gestures+1
            return 2
        end,function()end,1000,function(n,s) return grant(n,s~=nil) end)
        local function frames(n,mask)
            for i=1,n do
                ms=ms+10
                local seen,src,ticket,fire=sample(ms,mask)
                assert(seen&0xefff==mask&0xefff)
                if seen&0x1000~=0 and last&0x1000==0 then confirms=confirms+1 end
                last=seen
                step(ms,src,ticket,fire)
            end
        end
        frames(5,0)
        for stage=1,3 do
            mode=stage
            for _,duration in ipairs({1,2,20,99,100,101,220,620}) do
                local c,o=confirms,gestures
                frames(duration,0x1000)
                assert(confirms==c)
                if duration>100 then assert(gestures==o+1) end
                frames(12,0)
                assert(confirms==c+(duration<100 and 1 or 0))
                assert(gestures==o+(duration>=100 and 1 or 0))
            end
        end
        local c,o=confirms,gestures
        mode=0;frames(180,0x1000);frames(10,0)
        assert(confirms==c+1 and gestures==o)
        mode=2;frames(50,0x1000);mode=1;frames(78,0x1000);frames(10,0)
        frames(150,0x2000);frames(10,0)
        assert(confirms==c+1 and gestures==o)
        print("PASS: C++ -> Lua, 24 short/long A gestures across 3 modes, dialogue pass-through, menu exit cancels, B untouched.")
    ''')
    import _ctypes
    _ctypes.FreeLibrary(dll._handle)
