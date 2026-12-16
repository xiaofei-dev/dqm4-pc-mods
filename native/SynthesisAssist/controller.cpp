// Two separate binaries: a read-only view and the standard local UI actions.
#define ROSTER_FIXTURE
#include "roster.cpp"
#include "controller_scope.hpp"
namespace {
#include "final_confirmation.hpp"
#include "controller_skills.hpp"
#include "controller_select.hpp"
#include "controller_snapshot.hpp"

struct ActionRow {
    FinalChoice choice{};
    std::string child;
    std::vector<int> points;
};
#if defined(SYNTHESIS_UI_ACTIONS)
#include "birth_identity.hpp"
struct PendingBirth {
    Ptr save{};
    MatingReceipt receipt{};
    std::string plan;
    U64 resolvedUid{};
    U64 submittedAt{};
    std::unordered_set<U64> rosterBefore;
    Team teamBefore{};
    bool completed=false;
    bool allowContinue=true;
    Ptr closingDirection=0;
    bool skipIssued=false;
};
PendingBirth pendingBirth;
bool rosterIdentities(Ptr save,std::unordered_set<U64>& ids) {
    Ptr head{},start{};
    size_t count=0;
    if (!read(save,head) || !read(save+8,count) || !count || count>maxRows ||
        !finalField(head+0x19,uint8_t{1}) || !read(head+8,start)) return false;
    std::vector<Ptr> remaining{start};
    while (!remaining.empty()) {
        const Ptr node=remaining.back();
        remaining.pop_back();
        if (node==head) continue;
        unsigned char item[0x30];
        if (!copy(node,item,sizeof(item)) || item[0x19]!=0 || ids.size()>=count) return false;
        const U64 uid=field<U64>(item,0x20);
        if (!uid || !ids.insert(uid).second || !finalField(field<Ptr>(item,0x28)+0x70,uid)) return false;
        remaining.push_back(field<Ptr>(item,0)); remaining.push_back(field<Ptr>(item,0x10));
    }
    return ids.size()==count;
}
const char* matchNewborn(Ptr base,Ptr save,const ActionRow& row,U64 requested,PendingBirth& pending,bool recheck) {
    // A preview UID is sometimes zero. Accept a later ID only after the two
    // selected individuals are gone and the before/after roster has one birth.
    if (!requested) return nullptr;
    if (pending.resolvedUid && pending.resolvedUid!=requested) return "newborn individual ID changed";
    if (pending.rosterBefore.contains(requested)) return "newborn ID was already present before synthesis";
    if (!recheck && pending.resolvedUid==requested) return nullptr;
    std::unordered_set<U64> after;
    if (!rosterIdentities(save,after) || !uniqueBirth(pending.rosterBefore,after,row.choice.first,row.choice.second,requested))
        return "newborn roster identity unavailable or ambiguous";
    const auto species=reinterpret_cast<TextFor>(base+0x4644d90),skill=reinterpret_cast<TextFor>(base+0x46492c0);
    U64 uid{};
    if (auto error=checkFinalChild(base,pairMember(save,requested),species,skill,row.choice,uid)) return error;
    if (uid!=requested) return "newborn roster identity changed";
    pending.resolvedUid=requested;
    return nullptr;
}
#endif

bool wireKey(std::string_view hex) {
    return !hex.empty() && hex.size()<=510 && !(hex.size()%2) &&
        hex.find_first_not_of("0123456789abcdef")==hex.npos;
}
bool parseAction(std::string_view raw,ActionRow& row) {
    if (raw.empty() || raw.size()>2304) return false;
    std::string_view build;
    if (raw.front()=='@') {
        const auto slash=raw.find('/');
        const auto colon=raw.find(':');
        if (slash==raw.npos || colon<2 || colon>4 || slash<=colon) return false;
        const auto flags=raw.substr(colon+1,slash-colon-1);
        if (!row.choice.readPolicy(flags)) return false;
        const auto number=raw.substr(1,colon-1);
        unsigned cap=0;
        const auto parsed=std::from_chars(number.data(),number.data()+number.size(),cap);
        if (parsed.ec!=std::errc{} || parsed.ptr!=number.data()+number.size() || cap>100) return false;
        row.choice.enhancement.maxPlus=cap;
        raw.remove_prefix(slash+1);
        // An older controller expects a hex UID here, and rejects '!'.
        if (raw.starts_with('!')) {
            const auto end=raw.find('/');
            if (end==raw.npos || end<=1) return false;
            build=raw.substr(1,end-1);
            raw.remove_prefix(end+1);
        }
    }
    std::vector<std::string_view> tokens;
    for (;;) {
        const auto sep=raw.find(',');
        if (tokens.size()>=6) return false;
        tokens.push_back(raw.substr(0,sep));
        if (sep==raw.npos) break;
        raw.remove_prefix(sep+1);
    }
    if (tokens.size()<4 || !parseId(tokens[0],row.choice.first) || !parseId(tokens[1],row.choice.second) ||
        row.choice.first==row.choice.second || !wireKey(tokens[2])) return false;
    if (!build.empty() && !row.choice.readBuild(build)) return false;
    row.choice.speciesHex=tokens[2];
    for (size_t i=0;i<tokens[2].size();i+=2) {
        unsigned int byte=0;
        auto begin=tokens[2].data()+i;
        std::from_chars(begin,begin+2,byte,16);
        if (!byte) return false;
        row.child.push_back(static_cast<char>(byte));
    }
    std::unordered_set<std::string> seen;
    for (size_t i=3;i<tokens.size();++i) {
        const auto sep=tokens[i].find(':');
        if (sep==tokens[i].npos || !wireKey(tokens[i].substr(0,sep))) return false;
        auto value=tokens[i].substr(sep+1);
        if (value.empty() || value.size()>4) return false;
        int points=-1;
        auto readPoints=std::from_chars(value.data(),value.data()+value.size(),points);
        if (readPoints.ec!=std::errc{} || readPoints.ptr!=value.data()+value.size() || points<0 || points>999) return false;
        std::string key(tokens[i].substr(0,sep));
        if (!seen.insert(key).second) return false;
        row.choice.skillHex.push_back(key);row.points.push_back(points);
    }
    return true;
}
int finish(RC::LuaMadeSimple::Lua& lua,const char* error,std::string_view result,std::string_view detail={}) {
    if (error) {lua.set_nil();lua.set_string(std::string_view(error));return 2;}
    lua.set_string(result);
    if (!detail.empty()) {lua.set_string(detail);return 2;}
    return 1;
}
Ptr localSave(Ptr base) {
    Ptr game{},save{};
    return read(base+0xaffa648,game) && game && read(game+0x5c8,save)?save:0;
}
enum class Operation { Current,Parents,Skills,Confirm };
int runController(lua_State* state,Operation op) {
    RC::LuaMadeSimple::Lua lua(state);
    static const Ptr base=image();
    if (!base || !lua.is_string(1)) return finish(lua,"unavailable local synthesis room",{});
    const char* error=nullptr;
    const std::string argument(lua.get_string(1));
    const std::string_view payload(argument);
    const auto sep=payload.find('\n');
    if ((op==Operation::Current)!=(sep==payload.npos)) return finish(lua,"invalid synthesis UI request",{});
    Ptr root=resolveMatingRoot(base,payload.substr(0,sep),error);
    if (!root) return finish(lua,error,{});
    const auto kind=reinterpret_cast<TextFor>(base+0x4644d90);
    const auto talent=reinterpret_cast<TextFor>(base+0x46492c0);
    CurrentSelection actual{};
    if ((error=currentSelection(base,root,kind,talent,actual))) return finish(lua,error,{});
    if (op==Operation::Current) return finish(lua,nullptr,selectionWire(actual));
#if defined(SYNTHESIS_UI_ACTIONS)
    const Ptr save=localSave(base);
    if (!save) return finish(lua,"no active local roster",{});
    ActionRow row;
    if (!parseAction(payload.substr(sep+1),row)) return finish(lua,"invalid confirmed synthesis plan",{});
    if (actual.phase!=int(op)-1) return finish(lua,"native synthesis stage changed",{});
    if (!actual.ready) return finish(lua,nullptr,"wait",
        actual.waitReason?actual.waitReason:"等待配种界面就绪");
    if (op==Operation::Parents) {
        auto step=normalSelectionStep(base,root,save,row.choice,row.child,kind,true,true);
        return finish(lua,nullptr,step.status,step.detail);
    }
    if (op==Operation::Skills) {
        error=selectSkillsForFinal(base,save,root,row.choice,row.points,kind,talent);
        return finish(lua,error,"skills_selected");
    }
    if (actual.skills.size()!=row.points.size()) return finish(lua,"final skill count differs",{});
    for (size_t i=0;i<row.points.size();++i) {
        bool found=false;
        for (const auto& [key,points]:actual.skills) if (key==row.choice.skillHex[i] && points==row.points[i]) found=true;
        if (!found) return finish(lua,"final inherited skill points differ",{});
    }
    MatingReceipt confirmed{};
    std::unordered_set<U64> before;
    Team teamBefore{};
    if (!rosterIdentities(save,before) || !read(save+0x10,teamBefore))
        return finish(lua,"unable to verify identities before birth",{});
    error=confirmFinal(base,save,root,row.choice,kind,talent,&confirmed);
    std::string receipt="submitted";
    if (!error) {
        pendingBirth={save,confirmed,std::string(payload.substr(sep+1)),confirmed.childId,GetTickCount64(),std::move(before),teamBefore};
        if (confirmed.childId) {receipt+='\t';num(receipt,confirmed.childId,16);}
    }
    return finish(lua,error,receipt);
#else
    return finish(lua,"read-only selection module",{});
#endif
}
}
#if defined(SYNTHESIS_UI_ACTIONS)
extern "C" __declspec(dllexport) int mating_parents(lua_State* s) {return runController(s,Operation::Parents);}
extern "C" __declspec(dllexport) int mating_skills(lua_State* s) {return runController(s,Operation::Skills);}
extern "C" __declspec(dllexport) int mating_confirm(lua_State* s) {return runController(s,Operation::Confirm);}
#include "controller_allocate.hpp"
#include "controller_birth_entry.hpp"
#else
extern "C" __declspec(dllexport) int mating_current(lua_State* s) {return runController(s,Operation::Current);}
#endif
