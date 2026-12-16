#pragma once
#include "skill_spend_commit.hpp"
extern "C" __declspec(dllexport) int mating_allocate(lua_State* s) {
    RC::LuaMadeSimple::Lua lua(s);
    const Ptr base=image();
    if (!base || !lua.is_string(1)) return finish(lua,"no active synthesis room",{});
    const std::string text(lua.get_string(1));
    const std::string_view data(text);
    const auto split=data.find('\n');
    if (split==data.npos) return finish(lua,"allocation is missing the room context",{});
    const auto request=data.substr(split+1);
    const auto second=request.find('\n');
    ActionRow row;
    SpendPlan plan{};
    if (second==request.npos || !parseAction(request.substr(0,second),row) ||
        !parseSpend(request.substr(second+1),row.choice.first,row.choice.second,plan))
        return finish(lua,"invalid confirmed allocation plan",{});
    if (row.choice.onlyTwoSkills && (plan.parents[0].trees.size()!=2 || plan.parents[1].trees.size()!=2))
        return finish(lua,"parent count differs from the two-talent filter",{});
    const char* error=nullptr;
    Ptr root=resolveMatingRoot(base,data.substr(0,split),error);
    if (!root) return finish(lua,error,{});
    const auto kind=reinterpret_cast<TextFor>(base+0x4644d90), skill=reinterpret_cast<TextFor>(base+0x46492c0);
    CurrentSelection active{};
    if ((error=currentSelection(base,root,kind,skill,active))) return finish(lua,error,{});
    if (active.phase!=0 || !active.ready || !active.parents.empty())
        return finish(lua,"open the ordinary synthesis menu with no parents selected before allocating points",{});
    const Ptr save=localSave(base);
    Ptr table{};
    SpendingMethods methods{};
    if (!save || !spendingMethods(base,methods,table)) return finish(lua,"local skill allocation unavailable",{});
    Ptr parents[2]{};
    if ((error=checkPlannedParents(base,save,row.choice,parents,kind))) return finish(lua,error,{});
    // Re-run the exact native preview on isolated parent copies before spending.
    int slots=0;
    ProjectedParent projected[2];
    std::string available;
    if (!readSkills(base,save,row.choice.first,row.choice.second,row.choice.speciesHex,
                    kind,skill,slots,available,error,&plan,&projected,row.choice.enhancement)) return finish(lua,error,{});
    available.insert(0,1,'\n');
    for (size_t i=0;i<row.points.size();++i) {
        const std::string wanted="\n"+row.choice.skillHex[i]+":"+std::to_string(row.points[i])+"\n";
        if (available.find(wanted)==available.npos) return finish(lua,"projected inheritance changed",{});
    }
    return finish(lua,commitAllocation(projected,plan,methods),"allocated");
}
