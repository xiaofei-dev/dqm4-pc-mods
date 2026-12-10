// Only included in the transaction DLL. The read-only module has no birth action.
namespace {
#include "post_birth.hpp"
}
extern "C" __declspec(dllexport) int mating_post_birth(lua_State* state) {
    RC::LuaMadeSimple::Lua lua(state);
    static const Ptr base=image();
    if (!base || !RC::Unreal::IsInGameThread() || !lua.is_string(1)) return finish(lua,"birth controller unavailable",{});
    const Ptr save=localSave(base);
    if (!save || save!=pendingBirth.save || !pendingBirth.receipt.child ||
        GetTickCount64()-pendingBirth.submittedAt>180000) return finish(lua,"no matching outstanding local birth",{});
    const std::string argument(lua.get_string(1));
    const std::string_view wire(argument);
    const auto sep=wire.find('\n');
    if (wire.size()<5 || wire[1]!=',' || (wire[0]!='0' && wire[0]!='1') ||
        sep==wire.npos || sep<3 || wire.substr(sep+1)!=pendingBirth.plan)
        return finish(lua,"different synthesis receipt or invalid birth plan",{});
    const auto id=wire.substr(2,sep-2);
    U64 uid{};
    if (id!="0" && !parseId(id,uid)) return finish(lua,"invalid newborn individual ID",{});
    ActionRow row;
    if (!parseAction(pendingBirth.plan,row)) return finish(lua,"malformed birth receipt",{});
    Team active{};
    if (!read(save+0x10,active)) return finish(lua,"could not read team slots during birth",{});
    const U64 child=uid ? uid : pendingBirth.resolvedUid;
    const auto placement=birthPlacement(pendingBirth.teamBefore,active,row.choice.first,row.choice.second,
                                        row.choice.protectTeam,child);
    const char* completed=birthCompletion(placement);
    if (!completed) return finish(lua,"unexpected team change during birth",{});
    // Even a nonzero preview UID must be verified against the resulting live
    // roster before we accept a team placement or act on its birth screen.
    if (auto error=matchNewborn(base,save,row,child,pendingBirth,placement!=BirthPlacement::Ranch))
        return finish(lua,error,{});
    if (pendingBirth.completed) return finish(lua,nullptr,completed);
    pendingBirth.allowContinue=pendingBirth.allowContinue && wire[0]=='1';
    const auto candidates=directionCandidates();
    const auto result=handleBirth(base,save,candidates,pendingBirth.receipt.child,pendingBirth.resolvedUid,row.choice,
                                  reinterpret_cast<TextFor>(base+0x4644d90),reinterpret_cast<TextFor>(base+0x46492c0),
                                  pendingBirth.allowContinue,pendingBirth.receipt.childOwner,pendingBirth.skipIssued,placement);
    if (!result.stage) return finish(lua,"unknown native birth stage",{});
    const std::string_view stage(result.stage);
    if (stage=="stopped") return finish(lua,result.detail?result.detail:"native post-birth check failed",{});
    if (stage=="choice_sent") pendingBirth.closingDirection=result.direction;
    bool directionPresent=false;
    for (const auto live:candidates) if (live==pendingBirth.closingDirection) directionPresent=true;
    if (stage=="wait" && pendingBirth.closingDirection && !directionPresent && uid && pendingBirth.resolvedUid==uid) {
        // Synchronous teardown can free the whole direction before its next
        // tick. Require both the earlier accepted decision and the exact birth
        // in the live roster, with both parents gone and every other ID intact.
        // The before/after team comparison above applies even without a screen.
        std::unordered_set<U64> after;
        if (rosterIdentities(save,after) && uniqueBirth(pendingBirth.rosterBefore,after,row.choice.first,row.choice.second,uid)) {
            pendingBirth.completed=true;
            return finish(lua,nullptr,completed);
        }
    }
    pendingBirth.completed=stage=="birth_finished";
    return finish(lua,nullptr,pendingBirth.completed?completed:result.stage,result.detail?result.detail:"");
}
