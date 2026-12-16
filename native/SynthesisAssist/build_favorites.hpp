// Inside roster.cpp. An explicit one-way action for a completed build only.
// All addresses come from the live game and the last full roster proof.
#pragma once

bool setBuildFavorite(Ptr object) {
    // Same single-byte field as member(), scoutRoster() and final confirmation.
    // Never toggle, clear, or overwrite an unexpected value.
    __try {
        auto flag=reinterpret_cast<volatile char*>(object+0xc8);
        return _InterlockedCompareExchange8(flag,1,0)==0 && *flag==1;
    }
    __except (GetExceptionCode()==EXCEPTION_ACCESS_VIOLATION ?
              EXCEPTION_EXECUTE_HANDLER : EXCEPTION_CONTINUE_SEARCH) { return false; }
}

template<class ActiveSave>
bool verifiedBuildMember(std::string_view request,const RosterProof& last,ActiveSave currentSave,
                         Ptr base,LevelFor getLevel,TextFor kind,TextFor skill,Ptr& live) {
    if (request.size()>4096 || !last.save || !last.sentinel || currentSave()!=last.save) return false;
    auto token=[&](U64& value) {
        auto end=request.find('\t');
        if (end==request.npos || !parseId(request.substr(0,end),value)) return false;
        request.remove_prefix(end+1);
        return true;
    };
    U64 session=0,generation=0,uid=0;
    if (!token(session) || session!=last.generation || !token(generation) ||
        !request.starts_with("M\t") || request.back()!='\n') return false;
    const auto expected=request;
    request.remove_prefix(2);
    if (!token(uid)) return false;
    auto it=last.parents.find(uid);
    if (it==last.parents.end() || it->second.generation!=generation) return false;
    const auto& refs=it->second.refs;
    Ptr object=0;
    RosterProof proof;
    if (!walkRoster(last.save,nullptr,&proof,[&](Ptr found,U64 key) {
        if (key!=uid) return true;
        if (object || !found || found!=refs[0]) return false;
        object=found;
        return true;
    }) || !object || proof.sentinel!=last.sentinel || !canQueryParent(object,base+0x98b9de8)) return false;
    Team team{};
    std::string actual;
    if (!read(last.save+0x10,team) || !member(actual,object,uid,team,kind,skill,base,getLevel) ||
        actual!=expected) return false;
    Ptr head=0,pedigree=0,parents[2]{};
    U64 liveId=0;
    if (currentSave()!=last.save || !read(last.save,head) || head!=last.sentinel ||
        !read(object+0x70,liveId) || liveId!=uid ||
        !read(object+0x118,pedigree) || pedigree!=refs[1] || !read(pedigree,parents) ||
        parents[0]!=refs[2] || parents[1]!=refs[3]) return false;
    if (it->second.traits.empty() || liveBuildTraits(object,refs)!=it->second.traits) return false;
    live=object;
    return true;
}

template<class ActiveSave>
bool favoriteBuild(std::string_view request,const RosterProof& last,ActiveSave currentSave,
                   Ptr base,LevelFor getLevel,TextFor kind,TextFor skill) {
    Ptr live=0;
    return verifiedBuildMember(request,last,currentSave,base,getLevel,kind,skill,live) &&
        setBuildFavorite(live);
}
