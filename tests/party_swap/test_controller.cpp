#define WIN32_LEAN_AND_MEAN
#include <windows.h>
#include <Xinput.h>
#include <cassert>
#include <cstdio>
#include "../../native/PartySwap/pad_hold.hpp"

using Gate=party::PadHold;
static_assert(Gate::A==XINPUT_GAMEPAD_A);
struct Test {
    Gate g;
    unsigned index;
    DWORD packet{};
    unsigned last{};
    int rising{},fired{};
    bool granted=true,focus=true,active=true;
    Gate::Event e{};
    unsigned step(unsigned now,unsigned buttons,unsigned left=0,unsigned right=0) {
        XINPUT_STATE s{};
        s.dwPacketNumber=7; // unchanged hardware packet across the virtual release
        s.Gamepad.wButtons=WORD(buttons);
        s.Gamepad.bLeftTrigger=BYTE(left);
        s.Gamepad.bRightTrigger=BYTE(right);
        g.filter(index,s,now,focus);
        assert((s.Gamepad.wButtons&~Gate::A)==(buttons&~Gate::A));
        assert(s.Gamepad.bLeftTrigger==left && s.Gamepad.bRightTrigger==right);
        const unsigned a=s.Gamepad.wButtons & Gate::A;
        if(!last && a) ++rising;
        if(last && !a && active && granted && buttons==0) assert(packet!=s.dwPacketNumber);
        packet=s.dwPacketNumber;
        last=a;
        e=g.service(now,focus&&active,1000,false);
        if(e.ticket && !e.fire) g.decide(e.ticket,granted);
        if(e.fire) {++fired;assert(e.source==int(index)+2);}
        return a;
    }
};
int main(){
    constexpr unsigned a=Gate::A;
    for(unsigned i=0;i<4;++i){
        for(unsigned duration:{10u,20u,350u,990u,1000u,1010u,2000u,6000u}){
            Test t{{},i};
            t.step(0,0);
            for(unsigned n=10;n<=duration;n+=10){
                assert(!t.step(n,a));
                if(n<1010)assert(!t.fired);
            }
            t.step(duration+10,0); t.step(duration+20,0);t.step(duration+30,0);
            assert(t.rising==(duration<1000) && t.fired==(duration>=1000));
        }
        Test t{{},i};
        t.step(0,0);
        for(unsigned n=0;n<16;++n) if((1u<<n)!=a){
            t.step(10+n*20,1u<<n);t.step(20+n*20,0);
        }
        for(unsigned n=0;n<256;++n){
            t.step(340+n*2,0,n,0); t.step(341+n*2,0,0,n);
        }
        assert(!t.rising && !t.fired);
        for(int scenario=0;scenario<8;++scenario){
            Test s{{},i};
            if(scenario==1) s.active=false;
            s.step(0,0);
            for(unsigned n=10;n<=1600;n+=10){
                unsigned mask=a;
                if(scenario==0) s.granted=false;
                if(scenario==1) s.active=false;
                if(n==200){
                    if(scenario==2) s.focus=false;
                    if(scenario==3) s.g.disconnect(i);
                    if(scenario==4) mask|=XINPUT_GAMEPAD_B;
                    if(scenario==5) s.active=false;
                    if(scenario==6) s.g.service(n,true,1000,true);
                    if(scenario==7) s.g.lastService=0;
                }
                if(scenario==7 && n>=200 && n<500) continue;
                s.step(n,mask);
                s.focus=s.active=true;
            }
            s.step(1610,0);
            assert(s.fired==0);
            if(scenario==0 || scenario==1) assert(s.rising==1);
            if(scenario>=2) assert(s.rising==0);
        }
        Test quick{{},i};
        quick.granted=false; quick.step(0,0);quick.step(10,a);quick.step(20,0);quick.step(30,0);
        assert(quick.rising==1 && quick.last==0 && quick.fired==0);
    }
    puts("PASS: native XInput short A, 1s boundary, repeated holds, 4 slots, B, R3, triggers, unsupported screen, cancellation.");
}
