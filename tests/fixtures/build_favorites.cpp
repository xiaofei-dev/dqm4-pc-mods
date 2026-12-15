// The actual game-thread action against two synthetic roster entries.
#define ROSTER_TEST_ONLY
#define ROSTER_FIXTURE
#include "roster.cpp"
#include <cassert>

namespace {
template<class T> void put(unsigned char* p, size_t offset, T value) {
    std::memcpy(p+offset,&value,sizeof(value));
}
Ptr ptr(const void* p) { return reinterpret_cast<Ptr>(p); }
const char* name(const int* id) { return *id==0 ? "a" : "b"; }
int level(Ptr,Ptr,int) { return 1; }
}

int main() {
    unsigned char save[0x70]{},head[0x30]{},node[0x30]{},other[0x30]{};
    unsigned char body[0x120]{},sibling[0x120]{};
    constexpr U64 uid=0xf123456789abcdefULL;
    constexpr Ptr base=0x100000;
    Ptr parents[2]{};
    put(save,0,ptr(head)); put(save,8,size_t{2});
    head[0x19]=1; put(head,8,ptr(node));
    put(node,0,ptr(other)); put(node,0x10,ptr(head));
    put(node,0x20,uid); put(node,0x28,ptr(body));
    put(other,0,ptr(head)); put(other,0x10,ptr(head));
    put(other,0x20,U64{2}); put(other,0x28,ptr(sibling));
    put(body,0,base+0x98b9de8); put(body,0x70,uid);
    put(body,0x90,size_t{15}); put(body,0x118,ptr(parents));
    body[0xa0]=1; body[0xc0]=100;
    std::memcpy(sibling,body,sizeof(body)); put(sibling,0x70,U64{2});
    unsigned char expected[sizeof(body)]{};
    std::memcpy(expected,body,sizeof(body));

    RosterProof proof,prior;
    U64 seq=0;
    std::string buffer,request;
    assert(monsters(buffer,ptr(save),name,name,base,level,nullptr,&proof));
    appendProof(buffer,proof,prior,seq);
    num(request,prior.generation,16); request+='\t';
    num(request,prior.parents.at(uid).generation,16); request+='\t';
    assert(member(request,ptr(body),uid,Team{},name,name,base,level));
    auto active=[&]() { return ptr(save); };
    auto apply=[&](std::string_view s) { return favoriteBuild(s,prior,active,base,level,name,name); };
    assert(!apply("") && !apply(request.substr(0,request.size()-1)) && !apply(request+"\n"));
    assert(!apply("9"+request));
    ++prior.parents[uid].generation; assert(!apply(request)); --prior.parents[uid].generation;
    unsigned checks=0;
    assert(!favoriteBuild(request,prior,[&]() { return ++checks==1 ? ptr(save) : Ptr{0}; },base,level,name,name));
    put(node,0x28,ptr(sibling)); assert(!apply(request)); put(node,0x28,ptr(body));
    ++parents[0]; assert(!apply(request)); --parents[0];
    for (auto offset : {0,0x50,0x70,0x98,0x9c,0xc0,0xc8}) {
        body[offset]^=1; assert(!apply(request)); body[offset]^=1;
    }
    assert(!std::memcmp(expected,body,sizeof(body)) && !sibling[0xc8]);
    assert(apply(request));
    expected[0xc8]=1;
    assert(!std::memcmp(expected,body,sizeof(body)) && !sibling[0xc8]);
    assert(!apply(request) && body[0xc8]==1);
    assert(!setBuildFavorite(ptr(body)) && body[0xc8]==1);
    // Unknown flags must not be normalized or toggled.
    body[0xc8]=3;
    assert(!setBuildFavorite(ptr(body)) && body[0xc8]==3);
}
