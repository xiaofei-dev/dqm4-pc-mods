// Production native skill list used by the game's selection screen. Include
// within roster.cpp's namespace, after pair_query.hpp.
#pragma once
#include "point_allocation.hpp"

struct InheritedSkill { int32_t id, points; };
static_assert(sizeof(InheritedSkill)==8);
struct SkillVector { Ptr first, last, end; };
using EnumerateSkills = SkillVector* (*)(SkillVector*,int,Ptr,Ptr,bool*);
using ReleaseBuffer = void (*)(void*,size_t);

bool invokeSkills(EnumerateSkills enumerate, int species, Ptr a, Ptr b, SkillVector& out) {
    bool evolved=false; // Additional UI state is separate from the returned rows.
    __try { return enumerate(&out,species,a,b,&evolved)==&out; }
    __except (GetExceptionCode()==EXCEPTION_ACCESS_VIOLATION ?
              EXCEPTION_EXECUTE_HANDLER : EXCEPTION_CONTINUE_SEARCH) { return false; }
}

bool releaseSkillBuffer(ReleaseBuffer release, const SkillVector& data) {
    if (!data.first) return data.last==0 && data.end==0;
    if (data.first>data.end || data.first>data.last || data.last>data.end ||
        (data.end-data.first)%sizeof(InheritedSkill) != 0 || data.end-data.first>0x10000) return false;
    Ptr allocation=data.first;
    size_t bytes=data.end-data.first;
    // Exactly the vector cleanup used by the original caller (RVA 05B8EAB8).
    if (bytes>=0x1000) {
        if (!read(data.first-sizeof(Ptr),allocation) || allocation>=data.first ||
            data.first-allocation-sizeof(Ptr)>0x1f) return false;
        bytes+=0x27;
    }
    __try { release(reinterpret_cast<void*>(allocation),bytes); return true; }
    __except (GetExceptionCode()==EXCEPTION_ACCESS_VIOLATION ?
              EXCEPTION_EXECUTE_HANDLER : EXCEPTION_CONTINUE_SEARCH) { return false; }
}

bool inheritedRows(const SkillVector& result, TextFor skill, std::string& wire) {
    if (!result.first || result.last<=result.first || result.last>result.end ||
        result.last-result.first>0x10000 || (result.last-result.first)%sizeof(InheritedSkill)) return false;
    std::unordered_set<int> seen;
    std::string all;
    for (Ptr cursor=result.first; cursor<result.last; cursor+=sizeof(InheritedSkill)) {
        InheritedSkill row;
        if (!read(cursor,row) || row.points<0 || !seen.insert(row.id).second ||
            !appendName(all,skill,row.id)) return false;
        all+=':';
        num(all,row.points);
        all+='\n';
    }
    wire+=all;
    return true;
}

bool readSkills(Ptr base, Ptr save, U64 first, U64 second, std::string_view childHexKey,
                TextFor kind, TextFor skill, int& slots, std::string& wire, const char*& error,
                SpendPlan* spend=nullptr,ProjectedParent (*capture)[2]=nullptr,ParentEnhancement limits={100}) {
    Ptr a,b;
    uint32_t species[1024];
    ChildSpeciesVector children{species,species,species+1024};
    if (!queryChildren(base,save,first,second,a,b,children,error)) return false;
    int child=-1;
    for (const auto* entry=species; entry!=children.last; ++entry) {
        const int id=*entry & 0x3ff;
        std::string key;
        if ((*entry & 0x1fc000) || !appendName(key,kind,id)) break;
        if (key==childHexKey) { child=id; break; }
    }
    if (child<0) { error="selected child is no longer available"; return false; }
    constexpr unsigned char head[]={0x48,0x89,0x5c,0x24,0x18,0x48,0x89,0x74,0x24,0x20};
    constexpr unsigned char freeHead[]={0x48,0x83,0xec,0x28,0xe8,0x47,0xd1,0xc4,0xfb};
    constexpr unsigned char limitThree[]={0x83,0xf8,0x03,0x7d,0x41};
    unsigned char entry[sizeof(head)], release[sizeof(freeHead)], limit[sizeof(limitThree)];
    Ptr skillData, speciesData;
    if (!copy(base+0x562fd80,entry,sizeof(entry)) || std::memcmp(entry,head,sizeof(head)) ||
        !copy(base+0x561ae20,release,sizeof(release)) || std::memcmp(release,freeHead,sizeof(freeHead)) ||
        !copy(base+0x5662af9,limit,sizeof(limit)) || std::memcmp(limit,limitThree,sizeof(limitThree)) ||
        !read(base+0xabe0b30,speciesData) || !speciesData ||
        !read(base+0xabe0c40,skillData) || !skillData) {
        error="native inheritance table unavailable";
        return false;
    }
    ProjectedParent scratch[2];
    if (spend) {
        auto& projection=capture?*capture:scratch;
        SpendingMethods methods{};
        if (!prepareSpend(base,save,a,b,*spend,skill,projection,methods,limits)) {
            error="parent eligibility, skill tree, cap or balance changed";
            return false;
        }
        a=reinterpret_cast<Ptr>(projection[0].object.data());
        b=reinterpret_cast<Ptr>(projection[1].object.data());
    }
    SkillVector native{};
    std::string rows;
    const bool complete=invokeSkills(reinterpret_cast<EnumerateSkills>(base+0x562fd80),child,a,b,native) &&
                        inheritedRows(native,skill,rows);
    if (!releaseSkillBuffer(reinterpret_cast<ReleaseBuffer>(base+0x561ae20),native) || !complete) {
        error="incomplete native skill preview";
        return false;
    }
    slots=3;
    wire+=rows;
    return true;
}
