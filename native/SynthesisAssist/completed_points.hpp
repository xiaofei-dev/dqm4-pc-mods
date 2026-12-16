// Single-monster training shares the synthesis allocation parser, projection,
// native game calls, readback and failure rollback. It never chooses a parent.
#pragma once
#include "skill_spend_commit.hpp"

template<class ActiveSave>
const char* completedPoints(std::string_view request,const RosterProof& last,ActiveSave currentSave,
                            Ptr base,LevelFor getLevel,TextFor kind,TextFor skill,
                            Ptr table,SpendingMethods methods) {
    const auto split=request.find('\n');
    if (split==request.npos || request.size()-split>1601) return "invalid completed skill request";
    ProjectedParent projected[1]{};
    ParentSpend plan[1]{};
    auto& p=projected[0];
    U64 uid=0;
    unsigned char favorite=0;
    const auto proof=request.substr(0,split+1);
    Team before{},now{};
    if (!verifiedBuildMember(proof,last,currentSave,base,getLevel,kind,skill,p.live) ||
        !read(p.live+0xc8,favorite) || favorite!=1 || !read(p.live+0x70,uid) ||
        !read(last.save+0x10,before) || (before.contains(0,uid) && before.contains(1,uid)))
        return "completed favorite no longer matches";
    if (!parseParentSpend(request.substr(split+1),uid,plan[0]) ||
        !read(p.live+0x98,p.before) || !planSkillBank(p,plan[0],skill,table,methods) ||
        p.after.unspent>=p.before.unspent)
        return "completed skill projection did not match";
    // Active and standby slots only reference the UID. Reconfirm all eight
    // slots, the live object and its original M line after the dry run.
    Ptr again=0;
    if (!verifiedBuildMember(proof,last,currentSave,base,getLevel,kind,skill,again) || again!=p.live ||
        !read(last.save+0x10,now) || std::memcmp(&before,&now,sizeof(now)))
        return "completed team changed during allocation";
    return commitSkillSpend(projected,plan,methods);
}
