// Separate from the read-only release. Include after roster.cpp's Team definition.
#pragma once

struct FinalChoice {
    U64 first, second;
    std::string speciesHex;
    std::vector<std::string> skillHex;
    ParentEnhancement enhancement{};
    bool protectTeam=true,protectFavorite=true,onlyTwoSkills=true;
    // Snapshot in requested UID order. No per-parent bits means no consent.
    unsigned favoriteMask=0;

    // Slot authorization belongs to the Lua build policy. The native gate
    // binds its exception to one reviewed UID, value and offspring species.
    bool readBuild(std::string_view spec) {
        if (spec.size()<5 || spec[0]<'1' || spec[0]>'4' || spec[1]!=':') return false;
        const auto sep=spec.find(':',2);
        U64 uid{};
        int plus{};
        if (sep==spec.npos || !parseId(spec.substr(2,sep-2),uid) || (uid!=first && uid!=second) ||
            !spendInteger(spec.substr(sep+1),plus) || plus>100 || unsigned(plus)<=enhancement.maxPlus)
            return false;
        enhancement.body=uid;
        enhancement.bodyPlus=unsigned(plus);
        return true;
    }

    bool readPolicy(std::string_view flags) {
        if ((flags.size()!=2 && flags.size()!=3 && flags.size()!=5) ||
            flags.find_first_not_of("01")!=flags.npos) return false;
        protectTeam=flags[0]=='1';
        protectFavorite=flags[1]=='1';
        onlyTwoSkills=flags.size()==2 || flags[2]=='1';
        favoriteMask=0;
        if (flags.size()==5) {
            if (protectFavorite || flags.substr(3)=="00") return false;
            favoriteMask=(flags[3]=='1'?1u:0u) | (flags[4]=='1'?2u:0u);
        }
        return true;
    }
};
struct MatingReceipt { Ptr control=0, child=0; U64 childId=0; Ptr childOwner=0; };

template<class T> bool finalField(Ptr address,T expected) {
    T actual{};
    return read(address,actual) && actual==expected;
}

bool permittedPlus(Ptr object,U64 id,const FinalChoice& choice,TextFor kind) {
    uint32_t encoded[2]{};
    if (!read(object+0xc0,encoded) || !choice.enhancement.permits(id,encoded[0]^encoded[1])) return false;
    if (id!=choice.enhancement.body) return true;
    int species[2]{};
    std::string key;
    return kind && finalField(object+0x70,id) && read(object+0x50,species) &&
        appendName(key,kind,species[0]^species[1]) && key==choice.speciesHex;
}

// Revalidate the same two individuals before allocating SP, selecting either
// parent, choosing inherited skills, and submitting the final confirmation.
const char* checkPlannedParents(Ptr base,Ptr save,const FinalChoice& choice,Ptr (&parents)[2],TextFor kind) {
    const U64 requested[2]{choice.first,choice.second};
    Team active{};
    if (!requested[0] || !requested[1] || requested[0]==requested[1] ||
        (choice.protectFavorite && choice.favoriteMask) || choice.favoriteMask>3 ||
        !read(save+0x10,active)) return "invalid parent selection";
    for (unsigned index=0;index<2;++index) {
        const U64 id=requested[index];
        const Ptr parent=parents[index]=pairMember(save,id);
        uint8_t favorite=0;
        if (!finalField(parent,base+0x98b9de8) || !read(parent+0xc8,favorite) ||
            favorite!=((choice.favoriteMask>>index)&1u)) return "parent no longer eligible";
        if (!permittedPlus(parent,id,choice,kind)) return "roster parent exceeds the approved enhancement limit";
        for (auto& team:active.slots) for (auto member:team) if (choice.protectTeam && member==id) return "parent is on a team";
        int occupied=0, keys[3]{};
        for (int i=0;i<3;++i) {
            unsigned char talent[12];
            if (!copy(parent+0x98+12*i,talent,sizeof(talent)) || talent[8]>1) return "unreadable parent talents";
            if (!talent[8]) continue;
            int key=field<int>(talent,0);
            if (key<0) return "invalid parent talent";
            for (int slot=0;slot<occupied;++slot) if (keys[slot]==key) return "duplicate parent talent";
            keys[occupied++]=key;
        }
        if (!occupied || (choice.onlyTwoSkills && occupied!=2)) return "parent talent count differs from the approved filter";
    }
    return nullptr;
}

const char* checkFinalParents(Ptr base,Ptr save,Ptr selection,const FinalChoice& choice,TextFor kind=nullptr) {
    Ptr parents[2]{};
    if (auto error=checkPlannedParents(base,save,choice,parents,kind)) return error;
    Ptr vector[3]{};
    if (!read(selection,vector) || !vector[0] || vector[1]-vector[0]!=0x20 ||
        vector[2]<vector[1]) return "invalid parent selection";
    U64 selected[2]{};
    for (int i=0;i<2;++i) {
        Ptr display=0;
        if (!read(vector[0]+i*0x10,display) || !finalField(display,base+0x98b9de8) ||
            !read(display+0x70,selected[i]) || !selected[i]) return "unrecognized selected parent";
        if (!permittedPlus(display,selected[i],choice,kind)) return "displayed parent exceeds the approved enhancement limit";
    }
    if (!((selected[0]==choice.first && selected[1]==choice.second) ||
          (selected[0]==choice.second && selected[1]==choice.first))) return "selected parent IDs differ";
    return nullptr;
}

const char* checkFinalChild(Ptr base,Ptr candidate,TextFor kind,TextFor skill,const FinalChoice& choice,U64& childId) {
    unsigned char row[0xd0];
    if (!copy(candidate,row,sizeof(row)) || field<Ptr>(row,0)!=base+0x98b9de8) return "unrecognized selected child";
    childId=field<U64>(row,0x70);
    if (childId==choice.first || childId==choice.second) return "invalid child individual ID";
    const int species=field<int>(row,0x50)^field<int>(row,0x54);
    std::string label;
    if (!appendName(label,kind,species) || label!=choice.speciesHex) return "selected child species differs";
    std::unordered_set<std::string> expected(choice.skillHex.begin(),choice.skillHex.end());
    if (expected.empty() || expected.size()>3 || expected.size()!=choice.skillHex.size()) return "invalid planned talents";
    for (int i=0;i<3;++i) {
        const auto slot=row+0x98+i*12;
        if (slot[8]>1) return "unreadable child talents";
        if (!slot[8]) continue;
        label.clear();
        if (!appendName(label,skill,field<int>(slot,0)) || expected.erase(label)!=1) return "selected child talents differ";
    }
    return expected.empty()?nullptr:"selected child lacks a planned talent";
}

// UUIMonsterMating's existing getter chooses the active parent screen and
// returns the address of its child shared_ptr, following the two parent entries.
bool finalSelection(Ptr base,Ptr control,Ptr& selection,Ptr& candidate) {
    using Getter=Ptr(*)(Ptr);
    __try {
        const Ptr childSlot=reinterpret_cast<Getter>(base+0x5b85610)(control);
        selection=childSlot-0x18;
        return childSlot>0x10000 && read(childSlot,candidate) && candidate;
    } __except (GetExceptionCode()==EXCEPTION_ACCESS_VIOLATION ?
               EXCEPTION_EXECUTE_HANDLER : EXCEPTION_CONTINUE_SEARCH) { return false; }
}

const char* finalReadiness(Ptr base,Ptr root,Ptr& control,bool* waiting=nullptr) {
    Ptr rootVt=0,owner=0,final=0,gate=0,selector=0,rootOwner=0;
    int elapsed=0, mode=-1;
    if (waiting) *waiting=false;
    if (!read(root,rootVt) || !finalField(rootVt+0x4e0,base+0x5b88630) ||
        !read(root+0xd8,control) || !finalField(control,base+0x99116a8) ||
        !read(root+0xf8,rootOwner) || !read(control+0x68,owner) || owner!=rootOwner ||
        !read(owner+0xe8,final) || !finalField(final,base+0x990f540)) return "not the active local mating screen";
    if (!finalField(control+0x20,int32_t{2}) || !finalField(control+0x320,uint8_t{}) ||
        !finalField(control+0xf0,uint8_t{1}) || !read(control+0x38,mode) || (mode!=0 && mode!=6))
        return "当前画面与本地普通配种的最终确认页不符";
    const auto rootSlot=mode==0?0xe8:0x118;
    const auto controlSlot=mode==0?0x58:0x88;
    const auto modelSlot=mode==0?0xf0:0xe8;
    const Ptr table=base+(mode==0?0x990f908:0x990f7c8);
    if (!read(root+rootSlot,rootOwner) || !read(control+controlSlot,owner) || owner!=rootOwner ||
        !read(owner+modelSlot,selector) || !finalField(selector,table)) return "parent selection screen differs";
    if (!read(control+0xb8,gate) || !finalField(gate,base+0x9944e60) ||
        !read(control+0x30,elapsed)) return "无法读取配种按钮状态";
    if (!finalField(control+8,int32_t{}) || !finalField(control+0x14,uint8_t{}) ||
        !finalField(control+0x2c,uint8_t{}) || elapsed<1) {
        if (waiting) *waiting=true;
        return "等待最终确认页完成切换";
    }
    // The game's final page queues its opening transition on the first tick.
    // The next ticks accept input only once both gate slots have cleared.
    Ptr transition{},dialog{};
    if (!read(gate+0x68,transition) || !read(gate+0xa8,dialog)) return "无法读取最终确认页的切换状态";
    if (transition || dialog) {
        if (waiting) *waiting=true;
        return "等待游戏结束最终确认页的过渡动画或弹窗";
    }
    return nullptr;
}

const char* inspectFinal(Ptr base,Ptr save,Ptr root,const FinalChoice& choice,TextFor kind,TextFor skill,MatingReceipt& receipt) {
    Ptr selection=0;
    const char* error=finalReadiness(base,root,receipt.control);
    if (error) return error;
    if (!finalSelection(base,receipt.control,selection,receipt.child)) return "current pair unavailable";
    int references=0;
    if (!read(selection+0x20,receipt.childOwner) || !receipt.childOwner ||
        !read(receipt.childOwner+8,references) || references<1) return "unavailable provisional child owner";
    error=checkFinalParents(base,save,selection,choice,kind);
    if (error) return error;
    for (auto id:{choice.first,choice.second}) {
        ParentValues values{};
        int cache{};
        if (!previewValues(base,pairMember(save,id),values,cache)) return "parent no longer meets the native breeding level";
    }
    error=checkFinalChild(base,receipt.child,kind,skill,choice,receipt.childId);
    if (error) return error;
    if (receipt.childId && pairMember(save,receipt.childId)) return "child already exists in the roster";
    return nullptr;
}

// This is the game's own Yes callback. Like the normal button's accepted
// branch, it dispatches the selected transaction and schedules phase 11 for
// the next native UI tick. It owns party, pedigree, inheritance and birth.
// Only call after explicit batch confirmation and a fresh viewport check.
// A callback failure is ambiguous. Never retry it or another row automatically.
const char* confirmFinal(Ptr base,Ptr save,Ptr root,const FinalChoice& choice,TextFor kind,TextFor skill,
                         MatingReceipt* observed=nullptr) {
    constexpr unsigned char original[]={0x40,0x53,0x48,0x83,0xec,0x20,0x83,0x3a,0x00,0x48,0x8b,0xd9,0x75,0x21,
        0x48,0x8b,0x09,0xe8,0x3a,0xb0,0x00,0x00,0x48,0x8b,0x0b,0xc7,0x44,0x24,0x38,0x0b,0x00,0x00,0x00,
        0xc6,0x44,0x24,0x3c,0x01,0x48,0x8b,0x44,0x24,0x38,0x48,0x89,0x41,0x28,0x48,0x83,0xc4,0x20,0x5b,0xc3};
    unsigned char bytes[sizeof(original)];
    if (!base || !copy(base+0x5b82350,bytes,sizeof(bytes)) || std::memcmp(bytes,original,sizeof(bytes)))
        return "unsupported local mating callback";
    MatingReceipt receipt;
    if (auto error=inspectFinal(base,save,root,choice,kind,skill,receipt)) return error;
    const int yes=0;
    using Callback=void(*)(Ptr*,const int*);
    __try { reinterpret_cast<Callback>(base+0x5b82350)(&receipt.control,&yes); }
    __except (GetExceptionCode()==EXCEPTION_ACCESS_VIOLATION ?
              EXCEPTION_EXECUTE_HANDLER : EXCEPTION_CONTINUE_SEARCH) { return "submission result unknown; stop batch"; }
    if (!finalField(receipt.control+0x28,int32_t{11}) || !finalField(receipt.control+0x2c,uint8_t{1}))
        return "native transition unconfirmed; stop batch";
    if (observed) *observed=receipt;
    return nullptr;
}
