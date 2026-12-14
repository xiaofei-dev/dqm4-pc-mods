// Exercise both production readers on a synthetic in-process roster.
#define ROSTER_TEST_ONLY
#define ROSTER_FIXTURE
#include "roster.cpp"
#include <cassert>

namespace {
template<class T> void put(unsigned char* p, size_t offset, T value) {
    std::memcpy(p+offset, &value, sizeof(value));
}
Ptr ptr(const void* p) { return reinterpret_cast<Ptr>(p); }
int calls=0;
const char* kind(const int* id) {
    ++calls;
    return *id==0 ? "kind" : nullptr;
}
int level(Ptr, Ptr, int) { return 10; }
int levels=0;
int fromXP(Ptr base, Ptr object, int experience) {
    ++levels;
    if (experience==555) {
        put(reinterpret_cast<unsigned char*>(base),0x10,U64{1});
        return 55;
    }
    if (experience==777) {
        put(reinterpret_cast<unsigned char*>(object),0x38,778);
        return 77;
    }
    return experience;
}
}

int main() {
    unsigned char save[0x5c0]{}, head[0x30]{}, node[0x30]{}, memberData[0x120]{};
    unsigned char logHead[0x1c]{}, owned[0x1c]{}, seen[0x1c]{};
    constexpr U64 uid=0xf123456789abcdefULL;
    Ptr ancestors[2]{};
    put(save,0,ptr(head)); put(save,8,size_t{1});
    head[0x19]=1; put(head,8,ptr(node));
    put(node,0,ptr(head)); put(node,0x10,ptr(head));
    put(node,0x20,uid); put(node,0x28,ptr(memberData));
    put(memberData,0x70,uid);
    put(memberData,0x50,int{0x1234}); put(memberData,0x54,int{0x1234});
    put(memberData,0x90,size_t{15}); put(memberData,0x118,ptr(ancestors));
    put(save,0x5a8,ptr(logHead)); put(save,0x5b0,size_t{2});
    put(logHead,0,ptr(owned)); put(owned,0,ptr(seen));
    put(owned,0x10,0); put(owned,0x14,2);
    put(seen,0,ptr(logHead)); put(seen,0x10,1); put(seen,0x14,1);

    ScoutNames names;
    Trainees tracked;
    RosterProof prior;
    U64 seq=0;
    std::string wire;
    auto sample=[&] {
        RosterProof current;
        if (!scoutRoster(wire,ptr(save),kind,names,current,tracked,ptr(save),fromXP)) return false;
        appendScoutSession(wire,current,prior,seq);
        return true;
    };
    auto full=[&] {
        RosterProof current;
        wire="ROSTER2\n";
        if (!monsters(wire,ptr(save),kind,kind,0,level,nullptr,&current) ||
            !bestiary(wire,ptr(save),kind)) return false;
        appendProof(wire,current,prior,seq);
        return true;
    };
    assert(sample() && calls==1);
    const std::string ranch="SCOUT3\nM\tf123456789abcdef\t6b696e64\t-\t0\t0\t0\nK\t6b696e64\nS\t1\n";
    assert(wire==ranch);
    assert(full() && prior.generation==1 && prior.parents.at(uid).generation==2);
    const std::string original=wire;
    assert(original=="ROSTER2\nM\tf123456789abcdef\t6b696e64\t0\t0\t0\t0\t0\t0\t\t10\n"
                     "K\t6b696e64\nS\t1\nI\tf123456789abcdef\t2\n");
    const int afterFull=calls;
    // Flags must change even with no trainee IDs. Talents are never read.
    memberData[0xa0]=2;
    memberData[0xc8]=2; assert(!sample());
    memberData[0xc8]=1;
    put(save,0x10+3*sizeof(U64),uid);
    assert(sample() && wire=="SCOUT3\nM\tf123456789abcdef\t6b696e64\t-\t1\t1\t0\nK\t6b696e64\nS\t1\n");
    put(save,0x10+7*sizeof(U64),uid);
    assert(!sample());
    put(save,0x10+3*sizeof(U64),U64{0});
    memberData[0xc8]=0;
    assert(sample() && wire=="SCOUT3\nM\tf123456789abcdef\t6b696e64\t-\t0\t0\t1\nK\t6b696e64\nS\t1\n");
    put(save,0x10+7*sizeof(U64),U64{0});
    assert(sample() && wire==ranch && calls==afterFull);
    memberData[0xa0]=0;
    assert(full() && wire==original && seq==2);
    assert(levels==0);
    assert(scoutTrainees("f123456789abcdef,3e8",tracked) && tracked.size()==2);
    for (auto bad:{"","0","-1","1,","1,1","1,,2","g","ffffffffffffffff1"}) {
        Trainees malformed;
        assert(!scoutTrainees(bad,malformed));
    }
    // Neither the field reader nor the XP query may trust the level cache.
    put(memberData,0x64,99);
    put(memberData,0x38,17^321); put(memberData,0x3c,321);
    assert(sample() && levels==1 && seq==2 && prior.parents.at(uid).generation==2);
    assert(wire=="SCOUT3\nM\tf123456789abcdef\t6b696e64\t17\t0\t0\t0\nK\t6b696e64\nS\t1\n");
    put(memberData,0x3c,0);
    for (int xp:{-1,0,101,777}) {
        put(memberData,0x38,xp);
        assert(sample() && wire==ranch);
    }
    assert(levels==4 && field<int>(memberData,0x64)==99);
    put(memberData,0x38,555);
    assert(!sample() && seq==2 && prior.parents.at(uid).generation==2);
    put(save,0x10,U64{0});
    put(memberData,0x38,0);
    assert(full() && wire==original && seq==2);
    tracked.clear();
    put(seen,0x14,3); assert(!sample()); put(seen,0x14,1);
    put(save,0x5b0,size_t{1}); assert(!sample()); put(save,0x5b0,size_t{2});
    put(memberData,0x50,int{0x1234 ^ 0x26b}); assert(!sample());
    put(memberData,0x50,int{0x1234});
    put(memberData,0x70,U64{1}); assert(!sample()); put(memberData,0x70,uid);
    put(node,0x10,ptr(node)); assert(!sample()); put(node,0x10,ptr(head));
    put(save,8,size_t{2}); assert(!sample()); put(save,8,size_t{1});
    assert(full() && wire==original);
    // A new save or tree invalidates all cached parent identities.
    prior.save+=1;
    assert(sample() && prior.generation==3 && prior.parents.empty());
    prior.sentinel+=1;
    assert(sample() && prior.generation==4 && prior.parents.empty());
    assert(full() && prior.generation==4 && prior.parents.at(uid).generation==5);

    std::vector<std::array<unsigned char,0x30>> nodes(1000);
    std::vector<std::array<unsigned char,0xc9>> members(1000);
    put(save,8,nodes.size());
    put(head,8,ptr(nodes.front().data()));
    for (size_t i=0; i<nodes.size(); ++i) {
        auto row=nodes[i].data();
        auto mon=members[i].data();
        put(row,0,ptr(head));
        put(row,0x10,(i+1<nodes.size()) ? ptr(nodes[i+1].data()) : ptr(head));
        put(row,0x20,U64{i+1}); put(row,0x28,ptr(mon)); put(mon,0x70,U64{i+1});
    }
    const auto before=calls;
    assert(sample() && calls==before && prior.generation==4);
    assert(wire.ends_with("M\t3e8\t6b696e64\t-\t0\t0\t0\nK\t6b696e64\nS\t4\n"));
    assert(scoutTrainees("3e8",tracked));
    put(members.back().data(),0x38,100);
    put(save,0x10,U64{1}); put(save,0x30,U64{1000}); members.back()[0xc8]=1;
    assert(sample() && levels==6 && calls==before);
    assert(wire.starts_with("SCOUT3\nM\t1\t6b696e64\t-\t0\t1\t0\n"));
    assert(wire.ends_with("M\t3e8\t6b696e64\t100\t1\t0\t1\nK\t6b696e64\nS\t4\n"));
}
