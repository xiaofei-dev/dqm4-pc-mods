"""Offline, deterministic checks for the shipped input helper and its Lua bindings."""
from pathlib import Path
import os
import shutil
import subprocess
from tempfile import TemporaryDirectory
import unittest


ROOT = Path(__file__).resolve().parents[1]
DLL = ROOT / "mods/SynthesisAssist/Scripts/synthesis_pad.dll"
HEADERS = ROOT / "build/deps/include"


class NativePadTests(unittest.TestCase):
    def test_binary_has_lua_entry_point_and_no_static_controller_dependency(self):
        image = DLL.read_bytes()
        self.assertEqual(image[:2], b"MZ")
        start = int.from_bytes(image[60:64], "little")
        self.assertEqual(image[start:start + 6], b"PE\x00\x00\x64\x86")
        self.assertIn(b"luaopen_synthesis_pad\x00", image)
        self.assertIn(b"XInputGetState\x00", image)
        self.assertIn(b"pointer\x00", image)
        self.assertIn(b"GetAsyncKeyState\x00", image)
        self.assertIn(b"WindowFromPoint\x00", image)
        self.assertNotIn(b"SetWindowsHookEx", image)
        self.assertNotIn(b"SendInput", image)
        self.assertNotIn(b"XInputSetState", image)
        if os.name == "nt" and shutil.which("dumpbin"):
            deps = subprocess.check_output(["dumpbin", "/nologo", "/dependents", DLL]).lower()
            self.assertIn(b"ue4ss.dll", deps)
            self.assertNotIn(b"xinput", deps)
            self.assertNotIn(b"steam_api", deps)

    @unittest.skipUnless(os.name == "nt" and shutil.which("cl") and
                         (HEADERS / "LuaMadeSimple/LuaMadeSimple.hpp").is_file(),
                         "requires x64 MSVC and the native headers from fetch_native_deps.py")
    def test_binding_pointer_ownership_and_pad_disconnect(self):
        # Compile the real module against its pinned C++ declarations. The small
        # in-process stand-in records Lua writes without loading the game or Steam.
        with TemporaryDirectory() as temp:
            stage = Path(temp)
            fixture = stage / "fixture.cpp"
            fixture.write_text(FIXTURE, encoding="utf-8")
            subprocess.run(["cl", "/nologo", "/O2", "/MD", "/EHsc", "/W4", "/utf-8", "/std:c++latest",
                            "/I" + str(HEADERS), "/I" + str(ROOT / "native/SynthesisAssist"),
                            fixture, "user32.lib", "/Fe:fixture.exe"], cwd=stage, check=True)
            subprocess.run([stage / "fixture.exe"], cwd=stage, check=True, timeout=20)


FIXTURE = r"""
#define WIN32_LEAN_AND_MEAN
#define NOMINMAX
#include <windows.h>
#include <cassert>
#include <map>
#include <string>
#define RC_LMS_API
namespace desktop {
HWND game = reinterpret_cast<HWND>(1), other = reinterpret_cast<HWND>(2);
HWND focus = nullptr, hit = game;
DWORD owner = GetCurrentProcessId();
bool visible = true, minimized = false, enabled = true, swapped = false;
bool cursorValid = true, geometryValid = true, loseFocus = false, cover = false;
const wchar_t* name = L"UnrealWindow";
POINT cursor{-100, 30};
int keyReads = 0;
SHORT bits = 0;
HWND foreground() { return focus; }
DWORD thread(HWND h, DWORD* id) { assert(h==game || h==other); *id=owner; return 3; }
int className(HWND, wchar_t* output, int size) {
    if (!name) return 0;
    wcscpy_s(output, size, name);
    return static_cast<int>(wcslen(output));
}
BOOL getPoint(POINT* pt) { *pt = cursor; return cursorValid; }
HWND atPoint(POINT pt) { assert(pt.x==cursor.x && pt.y==cursor.y); return hit; }
BOOL toClient(HWND, POINT* pt) { pt->x+=100; pt->y-=30; return geometryValid; }
BOOL rect(HWND, RECT* out) { *out={0,0,80,60}; return geometryValid; }
int metric(int code) { assert(code==SM_SWAPBUTTON); return swapped; }
SHORT keyState(int key) {
    assert(key==(swapped ? VK_RBUTTON : VK_LBUTTON));
    ++keyReads;
    if (loseFocus) focus=other;
    if (cover) hit=other;
    return bits;
}
}
#define GetForegroundWindow desktop::foreground
#define GetWindowThreadProcessId desktop::thread
#define IsWindowVisible(h) desktop::visible
#define IsIconic(h) desktop::minimized
#define IsWindowEnabled(h) desktop::enabled
#define GetClassNameW desktop::className
#define GetCursorPos desktop::getPoint
#define WindowFromPoint desktop::atPoint
#define ScreenToClient desktop::toClient
#define GetClientRect desktop::rect
#define GetSystemMetrics desktop::metric
#define GetAsyncKeyState desktop::keyState
#include "pad.cpp"
#undef GetForegroundWindow
#undef GetWindowThreadProcessId
#undef IsWindowVisible
#undef IsIconic
#undef IsWindowEnabled
#undef GetClassNameW
#undef GetCursorPos
#undef WindowFromPoint
#undef ScreenToClient
#undef GetClientRect
#undef GetSystemMetrics
#undef GetAsyncKeyState

struct lua_State {
    std::string key;
    std::map<std::string,int64_t> numbers;
    std::map<std::string,bool> flags;
    std::map<std::string,Lua::LuaFunction> functions;
};
namespace RC::LuaMadeSimple {
Lua::Registry::Registry(const Lua& lua) : m_lua_instance(lua) {}
Lua::Lua(lua_State* s) : m_lua_state(s), m_registry(*this) {}
Lua::~Lua() = default;
Lua::Table::Table(const Lua& lua) : m_lua_instance(lua) {}
Lua::Table Lua::prepare_new_table(int32_t, int32_t) const {
    m_lua_state->numbers.clear(); m_lua_state->flags.clear();
    return Table(*this);
}
void Lua::set_string(std::string_view key) const { m_lua_state->key = key; }
void Lua::set_integer(int64_t value) const { m_lua_state->numbers[m_lua_state->key] = value; }
void Lua::set_bool(bool value) const { m_lua_state->flags[m_lua_state->key] = value; }
void Lua::Table::add_function_value_internal(LuaFunction fn) const {
    auto& s = *m_lua_instance.m_lua_state;
    s.functions[s.key] = fn;
}
void Lua::Table::set_has_userdata(bool value) { m_has_userdata = value; }
void Lua::Table::fuse_pair() { m_lua_instance.m_lua_state->key.clear(); }
void Lua::Table::make_local() {}
}

static unsigned connected, reads;
static DWORD WINAPI fake(DWORD slot, XINPUT_STATE* state) {
    ++reads;
    assert(slot < 4);
    state->Gamepad = {WORD(1u << slot), 255, 127, -32768, 32767, -17, 19};
    return (connected & (1u << slot)) ? ERROR_SUCCESS : ERROR_DEVICE_NOT_CONNECTED;
}
int main() {
    lua_State state;
    Lua lua(&state);
    assert(luaopen_synthesis_pad(&state) == 1 && state.functions.size() == 3);
    assert(state.functions.at("poll")(lua) == 1);
    assert(!state.flags.at("foreground") && !state.flags.at("connected"));
    assert(state.numbers.at("slot") == -1 && state.numbers.at("ms") >= 0);
    assert(state.functions.at("showKeyboard")(lua) == 1 && !state.flags.at(""));
    {
        using namespace desktop;
        auto expect = [&](int value, int expectedReads=0) {
            state.numbers.clear(); keyReads=0;
            assert(state.functions.at("pointer")(lua)==1);
            assert(state.numbers.size()==1 && state.numbers.at("")==value);
            assert(keyReads==expectedReads);
        };
        expect(-1);
        focus=game;
        ++owner; expect(-1); --owner;
        visible=false; expect(-1); visible=true;
        minimized=true; expect(-1); minimized=false;
        enabled=false; expect(-1); enabled=true;
        name=L"Dialog"; expect(-1); name=nullptr; expect(-1); name=L"UnrealWindow";
        cursorValid=false; expect(-1); cursorValid=true;
        geometryValid=false; expect(-1); geometryValid=true;
        hit=other; expect(-1); hit=nullptr; expect(-1); hit=game;
        cursor={-101,30}; expect(-1);
        cursor={-20,30}; expect(-1);
        cursor={-100,29}; expect(-1);
        cursor={-100,90}; expect(-1);
        cursor={-100,30}; bits=1; expect(0,1);
        cursor={-21,89}; bits=-32768; expect(1,1); // high bit only
        swapped=true; bits=-32767; expect(1,1); // high and low bits set
        bits=0; expect(0,1);
        loseFocus=true; expect(-1,1); loseFocus=false; focus=game;
        cover=true; expect(-1,1); cover=false; hit=game;
        focus=nullptr;
    }
    Reader pad;
    auto neutral = [&](Sample s, bool focused) {
        returnSample(lua, s, 0x100000033ull);
        assert(state.flags.at("foreground") == focused && !state.flags.at("connected"));
        assert(state.numbers.size() == 9 && state.numbers.at("slot") == -1);
        assert(state.numbers.at("ms") == 0x100000033ll);
        for (auto key : {"mask","lx","ly","rx","ry","lt","rt"}) assert(state.numbers.at(key) == 0);
    };
    neutral(pad.sample(true, 0, nullptr), true);
    neutral(pad.sample(true, 0, fake), true);
    assert(reads == 4);
    connected = 4;
    neutral(pad.sample(true, 499, fake), true);
    assert(reads == 4);
    returnSample(lua, pad.sample(true, 500, fake), 500);
    assert(state.flags.at("foreground") && state.flags.at("connected"));
    assert(state.numbers.at("slot") == 2 && state.numbers.at("mask") == 4);
    assert(state.numbers.at("lx") == -32768 && state.numbers.at("ly") == 32767);
    assert(state.numbers.at("rx") == -17 && state.numbers.at("ry") == 19);
    assert(state.numbers.at("lt") == 255 && state.numbers.at("rt") == 127);
    connected |= 1;
    neutral(pad.sample(false, 510, fake), false);
    assert(reads == 7);
    const auto active = pad.sample(true, 520, fake);
    assert(active.slot == 2 && active.pad.wButtons == 4 && reads == 8);
    connected = 1;
    neutral(pad.sample(true, 530, fake), true);
    neutral(pad.sample(true, 531, fake), true);
    assert(reads == 9);
    assert(pad.sample(true, 1030, fake).slot == 0);
}
"""


if __name__ == "__main__":
    unittest.main()
