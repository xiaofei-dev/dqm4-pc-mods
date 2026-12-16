#pragma once
namespace {
bool restoreSkillBank(Ptr address,const SkillBank& before) {
    // Called only on a failed native action in this same game-thread callback.
    // The verified game functions only touch this inline value-type container.
    __try { std::memcpy(reinterpret_cast<void*>(address),&before,sizeof(before)); return true; }
    __except (GetExceptionCode()==EXCEPTION_ACCESS_VIOLATION ? EXCEPTION_EXECUTE_HANDLER : EXCEPTION_CONTINUE_SEARCH) { return false; }
}
template<size_t N>
const char* commitSkillSpend(ProjectedParent (&p)[N],const ParentSpend (&plans)[N],SpendingMethods methods) {
    for (const auto& parent:p) {
        SkillBank now{};
        if (!read(parent.live+0x98,now) || std::memcmp(&now,&parent.before,sizeof(now)))
            return "parent points changed before allocation";
    }
    for (size_t i=0;i<N;++i) {
        const Ptr bank=p[i].live+0x98;
        SkillBank now{};
        if (applySkillSpend(reinterpret_cast<SkillBank*>(bank),plans[i],methods) &&
            read(bank,now) && !std::memcmp(&now,&p[i].after,sizeof(now))) continue;
        bool restored=true;
        for (size_t j=0;j<=i;++j) {
            SkillBank restoredValue{};
            const Ptr dest=p[j].live+0x98;
            if (!restoreSkillBank(dest,p[j].before) || !read(dest,restoredValue) ||
                std::memcmp(&restoredValue,&p[j].before,sizeof(restoredValue))) restored=false;
        }
        if (restored) return "allocation failed; original points restored";
        return N==1?"allocation interrupted; inspect the completed monster before continuing":
                    "allocation interrupted; inspect both parents before continuing";
    }
    return nullptr;
}
const char* commitAllocation(ProjectedParent (&p)[2],const SpendPlan& plan,SpendingMethods methods) {
    return commitSkillSpend(p,plan.parents,methods);
}
}
