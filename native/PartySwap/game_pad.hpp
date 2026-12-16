#pragma once
#include "pad_hold.hpp"

// Limit the adapter to this title's delay-loaded controller reader. Do not
// change XInput itself, the bindings file, Steam Input, or other mods' polls.
namespace gamepad {
using Reader=DWORD(WINAPI*)(DWORD,XINPUT_STATE*);
inline Reader original=nullptr;
inline party::PadHold gate;
inline SRWLOCK lock=SRWLOCK_INIT;
struct Guard {
    Guard(){AcquireSRWLockExclusive(&lock);}
    ~Guard(){ReleaseSRWLockExclusive(&lock);}
};
inline DWORD WINAPI sample(DWORD index,XINPUT_STATE* state) {
    auto result=original(index,state);
    if(index>=4 || !state) return result;
    const auto now=GetTickCount64();
    const bool focus=result==ERROR_SUCCESS && foreground();
    Guard guard;
    if(result==ERROR_SUCCESS) gate.filter(index,*state,now,focus);
    else gate.disconnect(index);
    return result;
}
inline bool validated=false;
inline int connect() {
    // The loader must have resolved the game's original import first.
    auto** slot=reinterpret_cast<void**>(base+0xace06c0);
    if(validated) return *slot==std::bit_cast<void*>(&sample) ? 1 : -1;
    if(!supported() || party::read<unsigned short>(base,0x7bdb004)!=0x25ff
        || party::read<int>(base,0x7bdb006)!=0xace06c0-0x7bdb00a) return -1;
    auto mod=GetModuleHandleW(L"xinput1_4.dll");
    if(!mod || *slot==reinterpret_cast<void*>(base+0x7bdb083)) return 0;
    const auto reader=GetProcAddress(mod,"XInputGetState");
    if(!reader || *slot!=std::bit_cast<void*>(reader)) return -1;
    MEMORY_BASIC_INFORMATION region{};
    if(!VirtualQuery(slot,&region,sizeof(region)) || region.State!=MEM_COMMIT ||
        region.AllocationBase!=reinterpret_cast<void*>(base) ||
        (region.Protect!=PAGE_READWRITE && region.Protect!=PAGE_WRITECOPY)) return -1;
    // The callback must survive UE4SS script reload. If the Lua heartbeat
    // stops, the reader automatically goes back to normal game input.
    HMODULE self=nullptr;
    if(!GetModuleHandleExW(GET_MODULE_HANDLE_EX_FLAG_FROM_ADDRESS | GET_MODULE_HANDLE_EX_FLAG_PIN,
        std::bit_cast<LPCWSTR>(&sample),&self)) return -1;
    original=std::bit_cast<Reader>(reader);
    void* old=std::bit_cast<void*>(reader);
    validated=InterlockedCompareExchangePointer(slot,std::bit_cast<void*>(&sample),old)==old;
    return validated ? 1 : -1;
}
inline int status=0;
inline party::PadHold::Event service(Tick now,bool enable,Tick delay,bool cancel) {
    static Tick nextTry{};
    if(enable && (validated || now>=nextTry)){
        status=connect();
        nextTry=now+1000;
    }
    Guard guard;
    return gate.service(now,enable && status==1,delay,cancel);
}
inline bool decide(unsigned ticket,bool allow) {
    Guard guard;
    return gate.decide(ticket,allow);
}
}
