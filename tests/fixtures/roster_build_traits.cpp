// Exercise the read-only extension on synthetic memory, no game process.
#define ROSTER_TEST_ONLY
#define ROSTER_FIXTURE
#include "roster.cpp"
#include <cassert>

namespace {
template<class T> void put(unsigned char* p,size_t offset,T value) {
    std::memcpy(p+offset,&value,sizeof(value));
}
Ptr ptr(const void* p) { return reinterpret_cast<Ptr>(p); }
const char* name(const int*) { return "x"; }
int level(Ptr,Ptr,int) { return 10; }
}

int main() {
    constexpr Ptr base=0x100000;
    constexpr U64 uid=0x9;
    unsigned char save[0x790]{},head[0x30]{},node[0x30]{},body[0x120]{};
    Ptr alternatives[2]{};
    put(save,0,ptr(head)); put(save,8,size_t{1});
    head[0x19]=1; put(head,8,ptr(node));
    put(node,0,ptr(head)); put(node,0x10,ptr(head));
    put(node,0x20,uid); put(node,0x28,ptr(body));
    put(body,0,base+0x98b9de8); put(body,0x70,uid);
    put(body,0x90,size_t{15}); put(body,0x118,ptr(alternatives));
    put(body,0x58,0xa9); put(body,0x5c,0xa9); put(body,0xd8,6);
    RosterProof last;
    U64 seq=0;
    auto snapshot=[&](bool accessories=true) {
        RosterProof current;
        std::string buffer;
        assert(monsters(buffer,ptr(save),name,name,base,level,nullptr,&current,accessories));
        appendProof(buffer,current,last,seq);
        return buffer;
    };
    assert(snapshot().ends_with("B\t9\tS\t6\t0\n"));
    assert(snapshot().find("V\t")==std::string::npos); // unknown, no zero placeholders
    assert(snapshot(false).find("E\t")==std::string::npos); // old Lua reader
    assert(snapshot().find("E\t9\tnone\n")!=std::string::npos);
    const auto beforeGear=last.parents.at(uid).generation;
    unsigned char gearHead[0x30]{},root[0x30]{},child[0x30]{},gear[0x28]{};
    put(save,0x780,ptr(gearHead)); put(save,0x788,size_t{2});
    gearHead[0x19]=1; put(gearHead,8,ptr(root));
    put(root,0,ptr(gearHead)); put(root,0x10,ptr(child)); put(root,0x20,U64{4});
    constexpr U64 gearUid=0x100000004;
    put(child,0,ptr(gearHead)); put(child,0x10,ptr(gearHead));
    put(child,0x20,gearUid); put(child,0x28,ptr(gear));
    put(body,0xd0,gearUid); put(gear,0,gearUid); put(gear,8,13);
    put(gear,0xc,37); put(gear,0x14,38); // stale values ignored for empty slots
    assert(snapshot().find("E\t9\t13\n")!=std::string::npos);
    gear[0x10]=1;
    assert(snapshot().find("E\t9\t13\t37\n")!=std::string::npos);
    gear[0x18]=1;
    assert(snapshot().find("E\t9\t13\t37\t38\n")!=std::string::npos);
    assert(last.parents.at(uid).generation==beforeGear);
    auto unknown=[&]() { assert(snapshot().find("E\t")==std::string::npos); };
    put(gear,0,U64{4}); unknown(); put(gear,0,gearUid); // different item despite same low bits
    put(gear,8,66); unknown(); put(gear,8,13);
    put(gear,0xc,121); unknown(); put(gear,0xc,37);
    put(gear,0x14,37); unknown(); put(gear,0x14,38);
    gear[0x10]=0; unknown(); gear[0x10]=1;
    gear[0x18]=2; unknown(); gear[0x18]=1;
    put(child,0x28,Ptr{0}); unknown(); put(child,0x28,ptr(gear));
    put(root,0x10,ptr(root)); unknown(); put(root,0x10,ptr(child));
    put(save,0x788,size_t{maxRows+1}); unknown(); put(save,0x788,size_t{2});
    put(body,0xd0,U64{1}); unknown(); // other items in inventory do not count
    put(body,0xd0,U64{0});
    const int values[6]={312,410,277,235,529,1362};
    for (size_t i=0;i<6;++i) {
        put(body,8+i*8,0xfa871abcU);
        put(body,12+i*8,0xfa871abcU^values[i]);
    }
    put(body,0x40,2); put(body,0x48,3); // remaining HP and MP are unrelated
    assert(snapshot().find("V\t9\t312\t410\t277\t235\t529\t1362\n")!=std::string::npos);
    auto initial=last.parents.at(uid).generation;
    for (int bad : {-1,0,10000}) {
        put(body,12+5*8,0xfa871abcU^bad);
        assert(snapshot().find("V\t")==std::string::npos);
    }
    put(body,12+5*8,0xfa871abcU^100);
    assert(snapshot().find("V\t9\t312\t410\t277\t235\t529\t100\n")!=std::string::npos);
    assert(last.parents.at(uid).generation==initial); // normal growth does not change identity
    unsigned char pedigree[8+6*0x60]{};
    for (int i=0;i<6;++i) pedigree[8+i*0x60]=static_cast<unsigned char>('a'+i);
    alternatives[1]=ptr(pedigree);
    auto complete=snapshot();
    assert(complete.ends_with("B\t9\tS\t6\t6\t61\t62\t63\t64\t65\t66\n"));
    auto gen=last.parents.at(uid).generation;
    std::string request;
    num(request,last.generation,16); request+='\t'; num(request,gen,16); request+='\t';
    assert(member(request,ptr(body),uid,Team{},name,name,base,level));
    auto rejectsStale=[&]() {
        assert(!favoriteBuild(request,last,[&]() { return ptr(save); },base,level,name,name));
        assert(!body[0xc8]);
    };
    put(body,0xd8,4); rejectsStale(); put(body,0xd8,6);
    put(body,0x5c,0xa8); rejectsStale(); put(body,0x5c,0xa9);
    pedigree[8+0x2e]='N'; // nickname is deliberately outside the species key
    assert(snapshot()==complete && last.parents.at(uid).generation==gen);
    pedigree[8+0x60*3]=0;
    rejectsStale();
    assert(snapshot().ends_with("B\t9\tS\t6\t6\t61\t62\t63\t\t65\t66\n"));
    assert(last.parents.at(uid).generation!=gen);
    gen=last.parents.at(uid).generation;
    put(body,0xd8,0);
    assert(snapshot().find("B\t9\tS\t0\t6")!=std::string::npos);
    assert(last.parents.at(uid).generation!=gen);
    gen=last.parents.at(uid).generation;
    put(body,0x5c,0xa8);
    assert(snapshot().find("B\t9\tL\t0\t6")!=std::string::npos);
    assert(last.parents.at(uid).generation!=gen);
    alternatives[0]=1; // failed primary read must not borrow secondary data
    assert(snapshot().ends_with("B\t9\tL\t0\t-\n"));
    alternatives[0]=ptr(pedigree);
    alternatives[1]=1;
    put(body,0x5c,0x00); put(body,0xd8,13);
    assert(snapshot().find("B\t9\t-\t-\t6")!=std::string::npos);
    std::memset(pedigree+8,'a',0x2e);
    assert(snapshot().ends_with("B\t9\t-\t-\t-\n"));
    pedigree[8]=0xff; pedigree[9]=0;
    assert(snapshot().ends_with("B\t9\t-\t-\t-\n"));
}
