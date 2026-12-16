#pragma once
#include <cstdint>
#include <array>

// Only used for one game's own XInput samples. No UE calls or Lua callbacks
// run on the input reader. The game thread grants each press separately.
namespace party {
struct PadHold {
    using Time=std::uint64_t;
    static constexpr unsigned A=0x1000;
    enum Phase { Pass, Idle, Ask, Forward, Held, Due, Swallow, Up };
    struct Slot {
        Phase phase=Pass;
        Time last{},start{};
        unsigned serial{},offset{},lastPacket{};
        bool other{},lastShow{};
    };
    struct Event { int source{}; unsigned ticket{}; bool fire{}; };
    std::array<Slot,4> slot{};
    Time lastService{},duration=1000;
    unsigned next{};
    bool enabled=false;

    static bool pending(const Slot& s) {
        return s.phase==Ask || s.phase==Held || s.phase==Due;
    }
    static void invalidate(Slot& s) {
        if(pending(s)) s.phase=Swallow;
    }
    void disconnect(unsigned index) {
        slot[index]={};
        if(enabled) slot[index].phase=Swallow;
    }
    // The caller forwards the original axes, triggers and all other buttons.
    template<class State> void filter(unsigned index,State& raw,Time now,bool focused) {
        auto& s=slot[index];
        auto& g=raw.Gamepad;
        const bool a=(g.wButtons&A)!=0;
        const bool other=(g.wButtons&~A)!=0 || g.bLeftTrigger>40 || g.bRightTrigger>40;
        const bool eligible=enabled && focused && now-lastService<=250;
        if(!enabled && s.phase==Swallow && s.last==0) s.phase=Pass;
        if(!eligible || now-s.last>300) {
            invalidate(s);
            if(s.phase==Forward || s.phase==Up) s.phase=Swallow;
        }
        s.last=now;
        s.other=other;
        bool show=a;
        if(other && pending(s)) invalidate(s);
        switch(s.phase){
        case Pass: // first sample, held on reconnect, or a non-swap screen
            if(!a && !other) s.phase=Idle;
            break;
        case Idle:
            if(other || !eligible) { if(a || other) s.phase=Pass; break; }
            if(a) {
                s.phase=Ask;s.start=now;
                if(++next==0) ++next;
                s.serial=next;
                show=false;
            }
            break;
        case Ask:
            if(!a) { show=true;s.phase=Up; }
            else if(now-s.start>180) s.phase=Pass;
            else show=false;
            break;
        case Forward:
            show=true;
            s.phase=a ? Pass : Up;
            break;
        case Held:
            show=false;
            if(now-s.start>=duration) s.phase=Due;
            else if(!a) { show=true;s.phase=Up; }
            break;
        case Due:
            show=false;
            break;
        case Swallow:
            show=false;
            if(!a) s.phase=other ? Pass : Idle;
            break;
        case Up:
            // Always give the game a key-up after a synthetic one-frame tap.
            show=false;
            if(a && !other && eligible) {
                s.phase=Ask;s.start=now;
                if(++next==0) ++next;
                s.serial=next;
            } else s.phase=(a || other) ? Pass : Idle;
            break;
        }
        if(show) g.wButtons|=A;
        else g.wButtons&=static_cast<unsigned short>(~A);
        // Even when the physical packet did not advance, make delayed edges
        // visible to readers that deduplicate by dwPacketNumber.
        if(show!=s.lastShow && raw.dwPacketNumber+s.offset==s.lastPacket) ++s.offset;
        s.lastShow=show;
        raw.dwPacketNumber+=s.offset;
        s.lastPacket=raw.dwPacketNumber;
    }
    bool decide(unsigned ticket,bool allow) {
        for(auto& s:slot) if(s.phase==Ask && s.serial==ticket) {
            s.phase=allow ? Held : Forward;
            return allow;
        }
        return false;
    }
    Event service(Time now,bool active,Time delay,bool cancel) {
        const bool interrupted=now-lastService>250;
        lastService=now; enabled=active;
        duration=delay;
        int count=0;
        bool mixed=false;
        for(auto& s:slot){
            if(!active || interrupted || now-s.last>250) invalidate(s);
            if(now-s.last<=250 && s.other) mixed=true;
            if(pending(s)) ++count;
        }
        if(mixed || count>1 || (cancel && count)) {
            for(auto& s:slot) invalidate(s);
            return {-2};
        }
        for(unsigned i=0;i<slot.size();++i){
            auto& s=slot[i];
            if(!pending(s)) continue;
            const bool fire=s.phase==Due;
            if(fire) s.phase=Swallow;
            return {int(i)+2,s.serial,fire};
        }
        return {};
    }
};
} // namespace party
