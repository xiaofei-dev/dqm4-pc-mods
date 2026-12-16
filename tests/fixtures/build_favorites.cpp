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
SkillBank* liveBank;
unsigned char* changeTeam=nullptr;
bool failBalance=false;
int treeCalls=0;
int addTree(SkillBank* bank,int amount,int skill) {
    if (bank==liveBank) ++treeCalls;
    if (amount>bank->unspent) return 0;
    for (auto& s:bank->slots) if (s.present && s.id==skill) {
        s.points+=amount;
        return amount;
    }
    return 0;
}
void addBalance(SkillBank* bank,int amount) {
    if (changeTeam && bank!=liveBank) {
        *changeTeam^=1;
        changeTeam=nullptr;
    }
    if (!failBalance || bank!=liveBank) bank->unspent+=amount;
}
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

    // Re-use the same proven UID, now with a second talent and 140 free SP.
    unsigned char table[0x300]{};
    int steps[5]={100};
    for (int skill=0;skill<2;++skill) {
        const size_t offset=8+size_t(skill)*0x108+0x30;
        put(table,offset,ptr(steps));
        put(table,offset+8,ptr(steps+5));
        put(table,offset+16,ptr(steps+5));
    }
    SkillBank bank{};
    bank.slots[0]={0,10,1,{}};
    bank.slots[1]={1,20,1,{}};
    bank.unspent=140;
    put(body,0x98,bank);
    liveBank=reinterpret_cast<SkillBank*>(body+0x98);
    std::memcpy(expected,body,sizeof(body));
    std::string header;
    num(header,prior.generation,16); header+='\t';
    num(header,prior.parents.at(uid).generation,16); header+='\t';
    assert(member(header,ptr(body),uid,Team{},name,name,base,level));
    auto spend=[&](std::string wire) {
        return completedPoints(wire,prior,active,base,level,name,name,ptr(table),{addTree,addBalance});
    };
    const auto prefix=header+"f123456789abcdef,140,";
    const auto valid=prefix+"62,20,80,61,10,60";
    assert(spend(request+"f123456789abcdef,140,62,20,80,61,10,60"));
    assert(spend(header+"2,140,62,20,80,61,10,60"));
    assert(spend(prefix+"62,20,80,61,10,61"));  // exceeds balance
    assert(spend(prefix+"62,20,81,61,10,10"));  // exceeds tree cap
    assert(spend(prefix+"62,19,80,61,10,60"));  // stale points
    assert(spend(prefix+"62,20,80,62,20,60"));  // duplicate key
    assert(spend(prefix+"62,20,80"));           // omits an existing tree
    assert(spend(prefix+"62,20,0,61,10,0"));
    body[0xc8]=0;
    std::string unmarked=header.substr(0,header.find("M\t"));
    assert(member(unmarked,ptr(body),uid,Team{},name,name,base,level));
    assert(spend(unmarked+"f123456789abcdef,140,62,20,80,61,10,60"));
    body[0xc8]=1;
    assert(treeCalls==0);
    failBalance=true;
    assert(spend(valid) && treeCalls==2);
    assert(!std::memcmp(expected,body,sizeof(body))); // rollback on failed readback
    failBalance=false;
    assert(!spend(valid) && treeCalls==4);
    bank.slots[0].points=70;
    bank.slots[1].points=100;
    bank.unspent=0;
    put(expected,0x98,bank);
    assert(!std::memcmp(expected,body,sizeof(body)) && !sibling[0xc8]);
    assert(spend(valid) && treeCalls==4);         // no replay
    // SP and favorite change the M line, not the roster/object/pedigree token.
    const U64 oldSession=prior.generation, oldMember=prior.parents.at(uid).generation;
    RosterProof fresh;
    std::string refreshed;
    assert(monsters(refreshed,ptr(save),name,name,base,level,nullptr,&fresh));
    appendProof(refreshed,fresh,prior,seq);
    assert(prior.generation==oldSession && prior.parents.at(uid).generation==oldMember);
    assert(refreshed.find("61:70\t62:100\n")!=std::string::npos);
    // No team move is required to train a favorite. Verify both sides,
    // including a stale flag and a slot change during the native projection.
    auto makeRequest=[&](const Team& team) {
        std::string wire=header.substr(0,header.find("M\t"));
        assert(member(wire,ptr(body),uid,team,name,name,base,level));
        return wire+"f123456789abcdef,5,61,"+std::to_string(bank.slots[0].points)+",5,62,100,0";
    };
    for (int side=0;side<2;++side) {
        const int calls=treeCalls;
        bank.unspent=5;
        put(body,0x98,bank);
        Team team{};
        team.slots[side][0]=uid;
        put(save,0x10,team);
        assert(spend(makeRequest(Team{})) && treeCalls==calls);
        auto incoming=makeRequest(team);
        changeTeam=save+0x18;
        assert(spend(incoming) && treeCalls==calls);
        put(save,0x10,team);
        assert(!spend(incoming) && treeCalls==calls+1);
        bank.slots[0].points+=5;
        bank.unspent=0;
        put(expected,0x98,bank);
        assert(!std::memcmp(expected,body,sizeof(body)));
        assert(!std::memcmp(&team,save+0x10,sizeof(team)));
    }
    Team both{};
    both.slots[0][0]=both.slots[1][0]=uid;
    put(save,0x10,both);
    bank.unspent=5;
    put(body,0x98,bank);
    assert(spend(makeRequest(both)) && treeCalls==6 && !sibling[0xc8]);

    // Unknown flags must not be normalized or toggled.
    body[0xc8]=3;
    assert(!setBuildFavorite(ptr(body)) && body[0xc8]==3);
}
