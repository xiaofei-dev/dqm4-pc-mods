#pragma once
#include "swap_core.hpp"

namespace party {
// These offsets are local to the PC build identified in bridge.cpp. UE objects
// are supplied by the Lua world lookup, never enumerated on the idle path.
template<class T> inline T read(Ptr p,std::size_t delta=0) {
    return *reinterpret_cast<const T*>(p+delta);
}
inline Ptr at(Ptr p,std::size_t delta=0) { return read<Ptr>(p,delta); }
inline Byte flag(Ptr p,std::size_t delta) { return read<Byte>(p,delta); }
inline int number(Ptr p,std::size_t delta) { return read<int>(p,delta); }

struct Scene {
    int mode;
    Ptr owner,data;
    Ptr panel() const {return at(owner,0x80);}
};

// Read-only view used by the game's lineup validator. This build reads only
// [request+f8] and calls the view's accessor at vtable+8 (returns this+8).
// No native widget, editor session or retained references.
struct RosterView { Ptr methods; Party candidate; };
struct CheckRequest { std::array<Byte,0xf8> reserved; RosterView* view; };
static_assert(offsetof(CheckRequest,view)==0xf8 && offsetof(RosterView,candidate)==8);

template<class Host> struct Engine {
    Host& h;
    static constexpr int Playable=9,ChangeCharacter=14;
    // The field state manager queues a single transition. Never overwrite a
    // request for a menu, encounter, cutscene or level change.
    bool canRefresh(Scene s,Ptr manager) const {
        if (!manager || at(s.data,0xe0)!=manager || !h.live(manager) ||
            at(manager,0x30)!=s.data || number(manager,0x3c)!=Playable ||
            number(manager,0x38)!=0 || at(manager,0x40)) return false;
        const Ptr current=at(manager,0x28),player=at(s.data,0xc8);
        return h.live(current) && at(current,0x28)==s.data &&
            h.live(player) && at(player,0x330) && h.live(at(s.data,0xd8)) && at(s.data,0xe8);
    }
    int ready(Scene s) const {
        if (s.mode!=Field || !h.live(s.owner) || !h.live(s.data) ||
            at(s.data,0x110)!=s.owner || at(s.owner,0xc0)!=s.data) return NotReady;
        const Ptr panel=s.panel();
        if (!h.live(panel) || !h.isMethod(panel,0x4f0,0x5d5a040)) return NotReady;
        const Ptr edit=at(panel,0x100);
        if (edit && (!h.editorOK(edit) || flag(edit,8)!=9)) return Busy;
        return canRefresh(s,at(s.data,0xe0)) && h.fieldAllowed(s.owner) ? Accepted : NotReady;
    }
    int exchange(Scene s) const {
        const int state=ready(s);
        if (state!=Accepted) return state;
        const Ptr panel=s.panel();
        const Ptr manager=at(s.data,0xe0),playable=at(manager,0x28);
        const Ptr roster=h.fieldRoster(s.data);
        if (!roster || !h.currentRoster(roster) || h.displayRoster(s.data)!=roster) return Invalid;
        auto& live=*reinterpret_cast<Party*>(roster);
        const Party initial=live;
        const int eligible=initial.check();
        if (eligible!=Accepted) return eligible;
        const Party planned=initial.exchanged();
        RosterView view{h.viewMethods(),planned};
        CheckRequest request{{},&view};
        if (!h.validate(request) || !view.candidate.same(planned)) return Declined;
        if (ready(s)!=Accepted || panel!=s.panel() || manager!=at(s.data,0xe0) ||
            playable!=at(manager,0x28) || roster!=h.fieldRoster(s.data) || roster!=h.displayRoster(s.data) ||
            !h.currentRoster(roster) || !initial.same(live)) return Changed;

        // Transfer both rows as one permutation of the existing shared handles.
        // No owning assignment here: dropping the first row before acquiring it
        // for the second could release the last reference to a member.
        std::swap(live.front,live.back);
        if (!planned.same(live)) {
            std::swap(live.front,live.back);
            return Changed;
        }
        h.sync(roster);
        if (roster!=h.fieldRoster(s.data) || !h.currentRoster(roster) ||
            live.front!=planned.front || live.back!=planned.back ||
            live.mode!=initial.mode || (initial.context && initial.context!=live.context))
            return Unverified;
        // Sync updates the roster only. Ask the normal field state machine to
        // compare its follower actors with the new front and animate changes.
        if (!canRefresh(s,manager) || playable!=at(manager,0x28) || roster!=h.displayRoster(s.data))
            return RefreshFailed;
        h.requestState(manager,ChangeCharacter);
        return number(manager,0x38)==ChangeCharacter || number(manager,0x3c)==ChangeCharacter
            ? Finished : RefreshFailed;
    }
};
}
