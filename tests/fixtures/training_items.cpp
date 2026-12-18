// Stand-ins for the game's original functions. No process or savedata access.
#define ROSTER_TEST_ONLY
#define ROSTER_FIXTURE
#include "roster.cpp"
#include <cassert>

namespace {
using namespace training;
template<class T> void put(unsigned char* p,size_t offset,T value) {
    std::memcpy(p+offset,&value,sizeof(value));
}
Ptr ptr(const void* p) { return reinterpret_cast<Ptr>(p); }
unsigned char save[0x720]{},head[0x30]{},stockNode[0x30]{},body[0x120]{};
alignas(8) unsigned char party[0x90]{};
unsigned char session[0x5e0]{},service[0x1a8]{},serviceTable[0x88]{},companion[16]{};
unsigned char registry[16]{},pendingHead[0x20]{},pendingNode[0x20]{};
Ptr gameSlot=ptr(session),registrySlot=0;
int opens=0,closes=0;
unsigned char* activeToken=nullptr;
bool badRegistry=false,changeOwner=false,failGrowth=false;
void (*duringOpen)()=nullptr;
void attach() {
    put(session,0x5d8,ptr(service));
    put(session,0x5d0,ptr(companion));
    put(companion,8,ptr(registry));
    registrySlot=badRegistry ? 0 : ptr(registry);
}
void detach() {
    put(session,0x5d8,Ptr{});
    put(session,0x5d0,Ptr{});
    registrySlot=0;
    activeToken=nullptr;
}
unsigned char* openService(unsigned char* token,Ptr roster) {
    assert(roster==ptr(party) && !activeToken && !registrySlot);
    assert(!field<Ptr>(session,0x5d8) && !field<Ptr>(session,0x5d0));
    ++opens;
    activeToken=token;
    attach();
    if (duringOpen) duringOpen();
    return token;
}
void closeService(unsigned char* token) {
    assert(token && token==activeToken && field<Ptr>(session,0x5d8)==ptr(service));
    ++closes;
    detach();
}
constexpr U64 fixtureUid=0xf123456789abcdefULL;
bool deny=false,wrong=false,skipDebit=false,skipEffect=false;
int used=0,allocations=0;
Detail* describe(Detail* d,int id,Ptr p,bool battle) {
    assert(p==ptr(body) && !battle);
    d->id=id;
    d->action=3;
    d->usable=!deny;
    if (id>=56 && id<=68) {
        d->effect[16]=1;
        put(d->effect,12,id-56);
    } else {
        d->effect[8]=1;
        put(d->effect,4,id>=69 ? 9 : id<49 ? id-41 : id-49);
        put(d->effect,0x14,id==69 ? -1 : id==70 ? 1 : 3);
    }
    if (wrong) ++d->effect[8];
    return d;
}
int grow(unsigned short layout,Array* a,int* cap) {
    assert(layout==0x808 && !a->count && !a->capacity && !a->data && cap==&a->capacity);
    if (failGrowth && allocations==1) return -1;
    ++allocations;
    a->data=new Ptr[4];
    *cap=4;
    return 0;
}
void release(void* p) { assert(p); --allocations; delete[] static_cast<Ptr*>(p); }
Result* consume(Result* r,Ptr bag,Array* items,Array* targets,int count,bool special) {
    assert(registrySlot==ptr(registry) && field<Ptr>(session,0x5d8)==ptr(service));
    assert(bag==ptr(save)+0x700 && items->count==1 && targets->count==1 &&
        targets->data[0]==ptr(body) && count==1 && !special);
    const int id=reinterpret_cast<Detail*>(items->data[0])->id;
    assert(stock(bag,id)>0);
    ++used;
    if (!skipEffect) {
        if (id>=69) put(body,0x58,id-69);
        else if (id>=56) put(body,0xd8,id-56);
        else if (id==47 || id==55) ++body[0xbc];
        else ++body[8+(id<49 ? id-41 : id-49)*8];
    }
    if (!skipDebit) --stockNode[0x20];
    release(items->data);
    release(targets->data);
    grow(0x808,&r->targets,&r->targets.capacity);
    r->targets.data[0]=ptr(body);
    r->targets.count=1;
    r->success=1;
    if (changeOwner) put(session,0x5d8,ptr(body));
    return r;
}
}

int main() {
    Methods game={describe,grow,release,consume,nullptr,ptr(&gameSlot),ptr(&registrySlot),
                  ptr(serviceTable),Ptr{0x12345},openService,closeService};
    put(session,0x5c8,ptr(save));
    put(save,0x2e0,ptr(party)); put(party,0x88,ptr(save));
    put(service,0,ptr(serviceTable)); put(serviceTable,0x80,game.flush);
    put(service,0x198,ptr(pendingHead)); pendingHead[0x19]=1;
    for (int offset : {0,8,16}) put(pendingHead,offset,ptr(pendingHead));
    attach(); // A game-owned menu is already live.
    put(save,0x708,ptr(head)); put(save,0x710,size_t{1});
    head[0x19]=1; put(head,8,ptr(stockNode));
    put(stockNode,0,ptr(head)); put(stockNode,16,ptr(head));
    put(body,0x70,fixtureUid);
    auto current=[](){return ptr(save);};
    auto use=[&](int id,int expected)->std::string_view{
        return useOne(ptr(save),current,ptr(body),id,expected,game);
    };
    assert(use(48,1)=="invalid" && use(40,1)=="invalid" && use(71,1)=="invalid");
    for (int id=41;id<=70;++id) {
        if (id==48) continue;
        put(stockNode,0x1c,id); put(stockNode,0x20,1);
        put(body,0x58,id==69 ? 1 : 0);
        put(body,0xd8,id==56 ? 2 : 0);
        for (int i=0;i<6;++i) put(body,8+i*8,500+i);
        const int prior=value(ptr(body),id);
        assert(use(id,prior)=="ok" && !allocations && stock(ptr(save)+0x700,id)==0);
        assert(use(id,prior)=="stale");
    }
    assert(used==29);
    assert(use(70,1)=="noeffect");
    put(body,0x58,0); put(stockNode,0x20,1);
    for (auto slot:{0x10,0x48}) {
        put(save,slot,fixtureUid);
        assert(use(70,0)=="unsafe");
        put(save,slot,U64{0});
    }
    // Preserve registered formations, including the last of ten. Two
    // other members can be retained only if both have size S.
    unsigned char preset[4*0x18]{}, sentinel[0x30]{}, oneNode[0x30]{}, twoNode[0x30]{};
    unsigned char allyA[0x80]{},allyB[0x80]{};
    constexpr int record=0x60+9*0x40;
    put(save,record+0x38,(unsigned char)1);
    put(save,record+0x20,ptr(preset));
    put(save,record+0x28,ptr(preset)+sizeof(preset));
    put(preset,0,U64{101}); put(preset,0x18,fixtureUid);
    put(preset,0x30,U64{102}); put(preset,0x48,U64{103});
    assert(use(70,0)=="preset" && used==29);
    put(preset,0x18,U64{104}); assert(fitsPresets(ptr(save),fixtureUid));
    put(preset,0x18,fixtureUid);
    put(save,record+0x28,ptr(preset)+2*0x18); assert(fitsPresets(ptr(save),fixtureUid));
    put(save,record+0x28,ptr(preset)+3*0x18);
    assert(use(70,0)=="preset"); // Unverifiable other slots.
    put(save,0,ptr(sentinel)); put(save,8,size_t{2});
    sentinel[0x19]=1; put(sentinel,8,ptr(oneNode));
    put(oneNode,0,ptr(sentinel)); put(oneNode,0x10,ptr(twoNode));
    put(twoNode,0,ptr(sentinel)); put(twoNode,0x10,ptr(sentinel));
    put(oneNode,0x28,ptr(allyA)); put(oneNode,0x20,U64{101}); put(allyA,0x70,U64{101});
    put(twoNode,0x28,ptr(allyB)); put(twoNode,0x20,U64{102}); put(allyB,0x70,U64{102});
    assert(fitsPresets(ptr(save),fixtureUid));
    put(allyB,0x58,1);
    assert(use(70,0)=="preset" && stock(ptr(save)+0x700,70)==1 && used==29);
    put(save,record+0x38,(unsigned char)0);
    assert(use(41,500)=="empty");
    deny=true; assert(use(70,0)=="noeffect"); deny=false;
    wrong=true; assert(use(70,0)=="catalog"); wrong=false;
    put(stockNode,0,ptr(stockNode)); assert(use(41,500)=="unavailable"); put(stockNode,0,ptr(head));
    assert(used==29 && !allocations);
    skipDebit=true; assert(use(70,0)=="uncertain"); skipDebit=false;
    put(body,0x58,0); skipEffect=true; assert(use(70,0)=="uncertain");
    assert(used==31 && !allocations);
    assert(!opens && !closes && registrySlot==ptr(registry));

    // The super MP fruit in the report. Exercise the very same operation
    // with an already-open menu, conflicting owners, and no menu at all.
    skipEffect=false;
    put(stockNode,0x1c,50); put(stockNode,0x20,3);
    put(body,16,867);
    registrySlot=0;
    assert(use(50,867)=="registry");
    registrySlot=ptr(registry);
    put(session,0x5d0,Ptr{});
    assert(use(50,867)=="registry");
    put(session,0x5d0,ptr(companion)); put(companion,8,ptr(body));
    assert(use(50,867)=="registry");
    put(companion,8,ptr(registry));
    put(registry,8,ptr(body));
    put(service,0x1a0,size_t{1});
    assert(use(50,867)=="registry"); // Never flush another operation.
    put(service,0x1a0,size_t{0});
    for (int offset : {0,8,16}) {
        put(pendingHead,offset,ptr(pendingNode));
        assert(use(50,867)=="registry");
        put(pendingHead,offset,ptr(pendingHead));
    }
    put(serviceTable,0x80,Ptr{});
    assert(use(50,867)=="service");
    put(serviceTable,0x80,game.flush);
    assert(use(50,867)=="ok" && used==32 && registrySlot==ptr(registry));
    put(session,0x5d8,Ptr{});
    assert(use(50,868)=="service");
    registrySlot=0;
    assert(use(50,868)=="service"); // Existing companion must survive.
    detach();
    registrySlot=ptr(registry);
    assert(use(50,868)=="service"); // Existing registry must survive.
    detach();
    put(save,0x2e0,Ptr{});
    assert(use(50,868)=="service");
    put(save,0x2e0,ptr(party)); put(party,0x88,ptr(body));
    assert(use(50,868)=="service");
    put(party,0x88,ptr(save));
    game.close=nullptr;
    assert(use(50,868)=="signature");
    game.close=closeService;
    assert(use(50,867)=="stale" && use(42,868)=="empty");
    assert(!opens && !closes && used==32);
    badRegistry=true; assert(use(50,868)=="registry"); badRegistry=false;
    deny=true; assert(use(50,868)=="noeffect"); deny=false;
    wrong=true; assert(use(50,868)=="catalog"); wrong=false;
    failGrowth=true; assert(use(50,868)=="allocation"); failGrowth=false;
    assert(opens==4 && closes==4 && !registrySlot && !allocations && used==32);
    // The constructor is native code. Even a valid service cannot
    // authorize use if any of the original selection changed.
    auto rejectChange=[&](void (*change)(),std::string_view result) {
        duringOpen=change;
        const int previous=opens;
        assert(use(50,868)==result);
        assert(opens==previous+1 && closes==opens && !registrySlot && !allocations && used==32);
        duringOpen=nullptr;
    };
    rejectChange([](){put(session,0x5d0,Ptr{});},"registry");
    rejectChange([](){put(companion,8,ptr(body));},"registry");
    rejectChange([](){put(service,0x1a0,size_t{1});},"registry"); put(service,0x1a0,size_t{0});
    rejectChange([](){put(save,0x2e0,ptr(body));},"stale"); put(save,0x2e0,ptr(party));
    rejectChange([](){put(party,0x88,Ptr{});},"stale"); put(party,0x88,ptr(save));
    rejectChange([](){put(party,0,ptr(body));},"stale"); put(party,0,Ptr{});
    rejectChange([](){put(save,0x10,fixtureUid);},"stale"); put(save,0x10,U64{});
    rejectChange([](){put(body,0x70,fixtureUid+1);},"stale"); put(body,0x70,fixtureUid);
    rejectChange([](){put(body,16,869);},"stale"); put(body,16,868);
    rejectChange([](){put(stockNode,0x20,1);},"stale"); put(stockNode,0x20,2);
    const int checked=opens;
    assert(use(50,868)=="ok" && value(ptr(body),50)==869 && stockNode[0x20]==1);
    assert(opens==checked+1 && closes==opens && !registrySlot && !allocations && used==33);
    skipDebit=true; assert(use(50,869)=="uncertain"); skipDebit=false;
    assert(opens==checked+2 && closes==opens && !registrySlot && !allocations && used==34);
    changeOwner=true; assert(use(50,870)=="uncertain");
    assert(opens==checked+3 && closes==opens-1 && field<Ptr>(session,0x5d8)==ptr(body) && used==35);
}
