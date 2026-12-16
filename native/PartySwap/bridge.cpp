#define WIN32_LEAN_AND_MEAN
#define NOMINMAX
#include <windows.h>
#include <Xinput.h>
#include <bit>
#include <cstring>
#include <LuaMadeSimple/LuaMadeSimple.hpp>
#include "engine.hpp"
#include "extras.hpp"
#include "pad_hold.hpp"

namespace RC::Unreal {
__declspec(dllimport) bool IsInGameThread();
class UObject;
struct FUObjectItem {
    __declspec(dllimport) UObject* GetUObject() const;
    __declspec(dllimport) bool IsPendingKill() const;
    __declspec(dllimport) bool IsUnreachable() const;
};
struct FUObjectArray {
    static __declspec(dllimport) FUObjectItem* IndexToObject(int);
    static __declspec(dllimport) int GetNumElements();
};
}

namespace {
using namespace party;
using Lua=RC::LuaMadeSimple::Lua;
const Ptr base=reinterpret_cast<Ptr>(GetModuleHandleW(nullptr));
template<class F> F proc(Ptr rva) { return reinterpret_cast<F>(base+rva); }
bool supported() {
    const auto* dos=reinterpret_cast<const IMAGE_DOS_HEADER*>(base);
    const auto* nt=reinterpret_cast<const IMAGE_NT_HEADERS64*>(base+dos->e_lfanew);
    return nt->Signature==IMAGE_NT_SIGNATURE && nt->FileHeader.TimeDateStamp==0x6aec8094 &&
        nt->OptionalHeader.SizeOfImage==0x25b6b000 &&
        at(base,0x9770a58)==base+0x5d5a040 && at(base,0x96642b0)==base+0x5b328c0 &&
        at(base,0x93d62b0)==base+0x5956dd0 && at(base,0x9932740)==base+0x5d64940 &&
        at(base,0x9934378)==base+0x453aeb0 &&
        read<unsigned>(base,0x5d50e50)==0x245c8948 && read<unsigned>(base,0x5d50e5a)==0xf8898b48 &&
        read<unsigned>(base,0x453aeb0)==0x08418d48 && read<unsigned>(base,0x5d4c95f)==0x014890ff &&
        read<unsigned>(base,0x5c6cf30)==0x28ec8348 && read<unsigned>(base,0x587a740)==0x83485340 &&
        read<unsigned>(base,0x58971f2)==0xe0818b48 && read<unsigned>(base,0x5d64ce3)==0xb15a58e8;
}
bool foreground() {
    HWND win=GetForegroundWindow();
    DWORD pid=0;
    wchar_t cls[64]{};
    return win && GetWindowThreadProcessId(win,&pid) && pid==GetCurrentProcessId() &&
        GetClassNameW(win,cls,64) && !wcscmp(cls,L"UnrealWindow") &&
        IsWindowEnabled(win) && IsWindowVisible(win) && !IsIconic(win);
}
bool down(int code) { return code && (GetAsyncKeyState(code)&0x8000)!=0; }

#include "game_pad.hpp"

struct Host {
    bool live(Ptr obj) const {
        using namespace RC::Unreal;
        if (!obj || (obj&7) || (read<unsigned>(obj,8)&0xc0000030u)) return false;
        const int i=number(obj,0xc);
        if (i<0 || i>=FUObjectArray::GetNumElements()) return false;
        const auto* item=FUObjectArray::IndexToObject(i);
        return item && !item->IsUnreachable() && !item->IsPendingKill() &&
            reinterpret_cast<Ptr>(item->GetUObject())==obj;
    }
    bool isMethod(Ptr p,int slot,Ptr fn) const { return at(at(p),slot)==base+fn; }
    bool editorOK(Ptr p) const {return at(p)==base+0x9932738;}
    Ptr fieldRoster(Ptr data) const {
        const Ptr accessor=data+0x278;
        return reinterpret_cast<Ptr(*)(Ptr)>(at(at(accessor)))(accessor);
    }
    Ptr displayRoster(Ptr data) const {
        // ChangeCharacter uses the read-only accessor, not the editor's.
        const Ptr accessor=data+0x278;
        return reinterpret_cast<Ptr(*)(Ptr)>(at(at(accessor),8))(accessor);
    }
    void requestState(Ptr manager,int state) const {
        // Same null state argument as the game's field command at 5b12bdd.
        Ptr argument=0;
        proc<void(*)(Ptr,int,Ptr*)>(0x5ab6a20)(manager,state,&argument);
    }
    bool fieldAllowed(Ptr f) const {return proc<bool(*)(Ptr)>(0x5af7020)(f);}

    bool currentRoster(Ptr p) const;
    Ptr viewMethods() const {return base+0x9934370;}
    bool validate(CheckRequest& request) const {
        Byte reason[8]{0,1};
        return proc<void*(*)(CheckRequest*,void*)>(0x5d50e50)(&request,reason)==reason && !reason[1];
    }
    void sync(Ptr roster) const {
        // Refresh team membership through the normal post-commit routine.
        proc<void(*)(Ptr)>(0x587a740)(roster);
    }
};

Host host;
#include "game_extras.hpp"
bool Host::currentRoster(Ptr p) const {
    if ((p&7) || !features::accessible(p,sizeof(Party),true)) return false;
    // Mirror the native sync's context lookup. Reject temporary field teams
    // or stale data without initializing another team via the lazy getter.
    const Ptr manager=proc<Ptr(*)()>(0x5c6cf30)();
    if (!features::accessible(manager,16)) return false;
    const Ptr active=at(manager,8), context=at(p,0x88);
    return (!context || context==active) && features::accessible(active,0x2e8) && at(active,0x2e0)==p;
}
Engine<Host> engine{host};
bool disabled=false;
int run(int op,Scene s) {
    if (s.mode!=Field || disabled || !foreground() || !RC::Unreal::IsInGameThread()) return NotReady;
    __try {
        if (!supported()) return Unsupported;
        if (read<unsigned>(base,0x5b12bda)!=0xe80e578d ||
            read<Ptr>(base,0x5b12bdd)!=0x8b4890fffa3e3ee8ull ||
            read<unsigned>(base,0x5aa6668+13*4)!=0x5aa63de ||
            read<unsigned>(base,0x5aa6668+8*4)!=0x5aa6161 ||
            at(base,0x94a5c98)!=base+0x5aaf440 || at(base,0x94a5ca0)!=base+0x5ab1690)
            return Unsupported;
        if (op==3) return engine.ready(s);
        if (op==1) return engine.exchange(s);
        return NotReady;
    } __except(EXCEPTION_EXECUTE_HANDLER) {
        disabled=true;
        return Fault;
    }
}
int action(const Lua& lua) {
    const int op=int(lua.get_integer(1));
    // LuaMadeSimple removes each consumed argument from the stack.
    Scene s{int(lua.get_integer(1)),Ptr(lua.get_integer(1)),Ptr(lua.get_integer(1))};
    const int result=run(op,s);
    lua.set_integer(result);
    return 1;
}
int poll(const Lua& lua) {
    const int key=int(lua.get_integer(1));
    const unsigned mask=unsigned(lua.get_integer(1));
    const auto delay=std::clamp<Tick>(Tick(lua.get_integer(1)),1000,5000);
    const Tick now=GetTickCount64();
    const bool focus=foreground();
    const bool keyboard=focus && down(key);
    const bool conflict=focus && (down(VK_MENU)||down(VK_CONTROL)||down(VK_SHIFT)||down(VK_LWIN)||
        down(VK_RWIN)||down(VK_LBUTTON)||down(VK_RBUTTON)||down(VK_RETURN)||down(VK_ESCAPE));
    const auto event=gamepad::service(now,focus && mask==PadHold::A && !disabled,
        delay,conflict || keyboard);
    const int source=!focus ? -1 : (conflict || event.source<0) ? -2 : keyboard ? 1 : event.source;
    lua.set_integer(now);
    lua.set_integer(source);
    lua.set_integer(event.ticket);
    lua.set_bool(event.fire);
    lua.set_integer(gamepad::status);
    return 5;
}
int decide(const Lua& lua) {
    const unsigned ticket=unsigned(lua.get_integer(1));
    Scene s{int(lua.get_integer(1)),Ptr(lua.get_integer(1)),Ptr(lua.get_integer(1))};
    const bool allowed=s.mode==4 ? features::allowed(s.owner,s.data) : s.mode==Field && run(3,s)==Accepted;
    lua.set_bool(gamepad::decide(ticket,allowed));
    return 1;
}
int version(const Lua& lua) { lua.set_bool(supported());return 1; }
}

extern "C" __declspec(dllexport) int luaopen_party_swap(lua_State* state) {
    Lua lua(state);
    auto mod=lua.prepare_new_table(0,6);
    mod.set_has_userdata(false);
    lua.set_string("poll");mod.add_value(&poll);mod.fuse_pair();
    lua.set_string("decide");mod.add_value(&decide);mod.fuse_pair();
    lua.set_string("action");mod.add_value(&action);mod.fuse_pair();
    lua.set_string("supported");mod.add_value(&version);mod.fuse_pair();
    lua.set_string("shop");mod.add_value(&features::shop);mod.fuse_pair();
    lua.set_string("dlc");mod.add_value(&features::dlc);mod.fuse_pair();
    mod.make_local();
    return 1;
}
