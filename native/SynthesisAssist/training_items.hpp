// Included in roster.cpp. UIItemMenu's single-target, out-of-battle path.
// Never construct a result, alter a stat, or debit an inventory row ourselves.
#pragma once

namespace training {
// Item enum at 04640ED0. 48 is an EXP item, intentionally not exposed.
constexpr int first=41, last=70, book=56, small=69;
constexpr bool supported(int id) { return id>=first && id<=last && id!=48; }
constexpr int stat(int id) { return (id-first)%8; } // 0..5 stats, 6 SP

// 05883260 -> 05C6CF30 -> 05BB7D20 gives active save + 700h.
// 0588FA90 is map::operator[] and inserts on miss. Follow the same tree
// read-only for previews, including a missing key and a last unit used.
int stock(Ptr bag,int id) {
    Ptr head=0,node=0;
    size_t size=0;
    unsigned char nil=0;
    if (!supported(id) || !read(bag+8,head) || !head ||
        !read(bag+16,size) || size>0x1d2 || !read(head+0x19,nil) || nil!=1 ||
        !read(head+8,node)) return -1;
    for (size_t depth=0;node!=head;++depth) {
        int key=-1,count=-1;
        if (depth>=size || depth>=32 || !read(node+0x19,nil) || nil ||
            !read(node+0x1c,key) || key<0 || key>=0x1d2) return -1;
        if (key==id) return read(node+0x20,count) && count>=0 && count<=9999 ? count : -1;
        if (!read(node+(id<key ? 0 : 16),node)) return -1;
    }
    return 0;
}

struct Array { Ptr* data; int count,capacity; };
struct Detail {
    int id,action;
    unsigned char info[0x18],usable,padding[3],effect[0x24];
};
struct Result {
    unsigned char success,flags[7];
    Array targets;
    unsigned char info[0xd0],hasLevelResult,tail[7];
};
static_assert(sizeof(Array)==16 && sizeof(Detail)==0x48 && sizeof(Result)==0xf0);
struct Methods {
    Detail* (*describe)(Detail*,int,Ptr,bool);
    int (*reserve)(unsigned short,Array*,int*);
    void (*release)(void*);
    Result* (*use)(Result*,Ptr,Array*,Array*,int,bool);
    void (*destroyLevel)(void*);
    Ptr gameSlot,registrySlot,serviceTable,flush;
    unsigned char* (*open)(unsigned char*,Ptr);
    void (*close)(unsigned char*);
};

// Also validate the chosen item against the current enum and effect table.
// These are addresses of the original UTF-8 labels, independent of UI locale.
const char* methodsFor(Ptr base,int id,Methods& methods) {
    static constexpr Ptr labels[]={
        0x8f72490,0x8f724a8,0x8f724c0,0x8f724d8,0x8f724f0,0x8f72508,0x8f72520,0,
        0x8f72550,0x8f72570,0x8f72590,0x8f725a8,0x8f725c0,0x8f725e0,0x8f72600,
        0x8f72618,0x8f72628,0x8f72640,0x8f72660,0x8f72678,0x8f72698,0x8f726b8,
        0x8f726d0,0x8f726f0,0x8f72710,0x8f72728,0x8f72748,0x8f72760,0x8f72778,0x8f72790
    };
    static_assert(sizeof(labels)/sizeof(*labels)==last-first+1);
    auto same=[base](Ptr rva,const char* bytes) {
        unsigned char code[8];
        return copy(base+rva,code,8) && !std::memcmp(code,bytes,8);
    };
    Ptr table=0,effects=0;
    int category=0;
    if (!supported(id)) return "invalid";
    if (!base ||
        !same(0x4640ed0,"\x48\x89\x5c\x24\x08\x55\x48\x8d") ||
        !same(0x5c038d0,"\x48\x8b\xc4\x48\x89\x58\x08\x44") ||
        !same(0x5c03a43,"\xe8\x68\x43\xff\xff\x85\xc0\x0f") || // 05BF7DB0 eligibility
        !same(0x11dc6b0,"\x48\x89\x6c\x24\x18\x48\x89\x74") ||
        !same(0x1267f70,"\x48\x85\xc9\x74\x2e\x53\x48\x83") ||
        !same(0x5c05f70,"\x4c\x89\x4c\x24\x20\x4c\x89\x44") ||
        !same(0x5c06254,"\xe8\x47\x82\xc7\xff\x0f\xb6\x44") || // 0587E4A0 debit
        !same(0x5662830,"\x40\x53\x48\x83\xec\x20\x48\x8b") ||
        !same(0x5c06228,"\xe8\x73\xa5\xcb\xff\x4c\x8b\x08") ||
        !same(0x5c06233,"\x41\xff\x91\x80\x00\x00\x00\xba") ||
        !same(0x4685b9e,"\x48\x8b\x05\x53\xe5\x93\x06\x48")) return "signature";
    if (!read(base+0xabe0bb0,table) || !table || !read(base+0xabe0ba8,effects) || !effects ||
        !read(table+8+size_t(id)*0x98+0x30,category) || category!=2 ||
        reinterpret_cast<Ptr>(enumName(reinterpret_cast<TextFor>(base+0x4640ed0),id))!=
            base+labels[id-first]) return "catalog";
    methods={reinterpret_cast<decltype(methods.describe)>(base+0x5c038d0),
             reinterpret_cast<decltype(methods.reserve)>(base+0x11dc6b0),
             reinterpret_cast<decltype(methods.release)>(base+0x1267f70),
             reinterpret_cast<decltype(methods.use)>(base+0x5c05f70),
             reinterpret_cast<decltype(methods.destroyLevel)>(base+0x5662830),
             base+0xaffa648,base+0xafc40f8,base+0x98f1a58,base+0x58b6270,nullptr,nullptr};
    // A menu may already own a valid service. Only the temporary path
    // requires these additional constructor, owner and destructor checks.
    if (same(0x5ebcd4a,"\xe8\x71\xed\x9e\xff\x90\x33\xd2") &&
        same(0x5ebcf75,"\xe8\x26\x27\x9f\xff\x90\x48\x8b") &&
        same(0x58971f2,"\x48\x8b\x81\xe0\x02\x00\x00\x48") &&
        same(0x58abac0,"\x48\x89\x5c\x24\x10\x48\x89\x74") &&
        same(0x58af6a0,"\x48\x83\xec\x28\xe8\x77\xd2\x2f") &&
        same(0x58abf80,"\xe8\xab\x0f\x3c\x00\x48\x8b\x48") &&
        same(0x5905e3f,"\x4c\x89\x35\xb2\xe2\x6b\x05\x49") &&
        same(0x591390c,"\x48\xc7\x05\xe1\x07\x6b\x05\x00")) {
        methods.open=reinterpret_cast<decltype(methods.open)>(base+0x58abac0);
        methods.close=reinterpret_cast<decltype(methods.close)>(base+0x58af6a0);
    }
    return nullptr;
}

// Validate the actual action returned by the game, not just the display ID.
bool matches(const Detail& d,int id) {
    if (!supported(id) || d.id!=id || d.action!=3) return false;
    const auto e=d.effect;
    if (id>=book && id<small) return e[8]==0 && e[16]==1 && field<int>(e,12)==id-book;
    if (e[8]!=1 || e[16]!=0 || field<int>(e,4)!=(id>=small ? 9 : stat(id))) return false;
    const int delta=field<int>(e,0x14);
    return id>=small ? delta==(id==small ? -1 : 1) : delta>0;
}

int value(Ptr object,int id) {
    if (!supported(id)) return -1;
    int plain=-1,encoded[2]{};
    if (id>=book && id<small)
        return read(object+0xd8,plain) && plain>=0 && plain<13 ? plain : -1;
    if (id<book && stat(id)==6)
        return read(object+0xbc,plain) && plain>=0 ? plain : -1;
    if (!read(object+(id>=small ? 0x58 : 8+stat(id)*8),encoded)) return -1;
    plain=encoded[0]^encoded[1];
    return id>=small ? (plain==0 || plain==1 ? plain : -1) :
                       (plain>=1 && plain<=9999 ? plain : -1);
}

// After an L seed, 05CF2D14 calls 0587F430 to remove the affected UID
// from saved formations whose total now exceeds four. Protect these teams
// before consuming anything. Two members always fit, four never fit with
// an L member, and in a three-member team both remaining members must be S.
bool fitsPresets(Ptr save,U64 target) {
    std::unordered_set<U64> requireSmall;
    for (Ptr record=save+0x60;record<save+0x2e0;record+=0x40) {
        unsigned char active=0;
        if (!read(record+0x38,active) || active>1) return false;
        if (!active) continue;
        Ptr begin=0,end=0;
        if (!read(record+0x20,begin) || !read(record+0x28,end) || end<begin ||
            (end-begin)%0x18 || end-begin>4*0x18) return false;
        const size_t n=(end-begin)/0x18;
        if (n<3) continue;
        U64 ids[4]{};
        bool includes=false;
        for (size_t i=0;i<n;++i) {
            if (!read(begin+i*0x18,ids[i])) return false;
            if (ids[i]==target) {
                if (includes || n==4) return false;
                includes=true;
            }
        }
        if (includes) for (size_t i=0;i<n;++i) if (ids[i]!=target) requireSmall.insert(ids[i]);
    }
    if (requireSmall.empty()) return true;
    return walkRoster(save,nullptr,nullptr,[&](Ptr member,U64 key) {
        if (!requireSmall.erase(key)) return true;
        U64 found=0;
        return read(member+0x70,found) && found==key && value(member,small)==0;
    }) && requireSmall.empty();
}

// As in 05CEFB3C and 05CF0B81. The game destroys both argument arrays
// inside UseItem; stack arrays or a second free would corrupt its allocator.
bool one(Array& a,Ptr p,const Methods& methods) {
    if (methods.reserve(0x808,&a,&a.capacity)!=0 || !a.data || a.capacity<1) return false;
    a.data[0]=p;
    a.count=1;
    return true;
}

const char* invoke(Ptr bag,Ptr object,int id,const Methods& methods) {
    Detail d{};
    Result result{};
    Array items{},targets{};
    bool started=false;
    __try {
        if (methods.describe(&d,id,object,false)!=&d || !matches(d,id)) return "catalog";
        if (d.usable!=1) return "noeffect";
        if (!one(items,reinterpret_cast<Ptr>(&d),methods) || !one(targets,object,methods)) {
            if (items.data) methods.release(items.data);
            if (targets.data) methods.release(targets.data);
            return "allocation";
        }
        started=true;
        // 05CF276F. Single unit, normal field mode. No EXP or level-up items.
        const bool returned=methods.use(&result,bag,&items,&targets,1,false)==&result;
        const bool applied=returned && result.success==1 && result.targets.count==1 &&
            result.targets.data && result.targets.data[0]==object;
        if (result.hasLevelResult) methods.destroyLevel(result.info+0xb8);
        if (result.targets.data) methods.release(result.targets.data);
        return applied ? nullptr : "uncertain";
    }
    __except (GetExceptionCode()==EXCEPTION_ACCESS_VIOLATION ?
              EXCEPTION_EXECUTE_HANDLER : EXCEPTION_CONTINUE_SEARCH) {
        // Never replay a partially executed original operation.
        return started ? "uncertain" : "unavailable";
    }
}

// UseItem calls service->flush (05C06233) after applying the effect and
// BEFORE the debit. Its map walker (04685B90) dereferences the registry
// even on an empty map. Check both before giving the game any arguments.
struct Owners {
    Ptr game=0,save=0,companion=0,service=0,registry=0;
    bool operator==(const Owners&) const = default;
    bool capture(const Methods& m) {
        return read(m.gameSlot,game) && game && read(game+0x5c8,save) &&
               read(game+0x5d0,companion) && read(game+0x5d8,service) &&
               read(m.registrySlot,registry);
    }
    const char* check(const Methods& m) const {
        Ptr table=0,flush=0,head=0,callback=0,parentRegistry=0;
        Ptr links[3]{};
        size_t count=0;
        unsigned char nil=0;
        if (!service || !read(service,table) || table!=m.serviceTable ||
            !read(table+0x80,flush) || flush!=m.flush ||
            !read(service+0x198,head) || !head || !read(service+0x1a0,count) ||
            !read(head,links) || !read(head+0x19,nil) || nil!=1) return "service";
        // Flush copies staged unit state into the game's party (046A88C0,
        // 04676E00). Do not commit pending changes from another operation.
        if (count || links[0]!=head || links[1]!=head || links[2]!=head) return "registry";
        // Both the menu and the scoped constructor install the registry
        // through the companion's owner slot (058C8EB7).
        if (!registry || !companion || !read(companion+8,parentRegistry) ||
            parentRegistry!=registry || !read(registry+8,callback)) return "registry";
        return nullptr;
    }
};

struct ItemProof {
    Team team;
    U64 uid;
    int value,count;
};

// The field command at 05B12B88 scopes this exact owner around a single
// synchronous operation (05EBCD4A and 05EBCF75). Its constructor replaces
// global owners, so only enter from a completely idle state. Pass the
// existing active team (05883400 -> 058970D0), never create or edit one.
const char* invokeWithService(Ptr save,Ptr object,int id,const Methods& m,const ItemProof& proof) {
    Owners before{},owned{},now{};
    if (!before.capture(m)) return "service";
    if (before.save!=save) return "stale";
    if (before.service) {
        if (const auto issue=before.check(m)) return issue;
        return invoke(save+0x700,object,id,m);
    }
    if (before.companion || before.registry) return "service";
    if (!m.open || !m.close) return "signature";
    Ptr party=0;
    unsigned char original[0x90]{},current[0x90]{};
    if (!read(save+0x2e0,party) || !party || (party&7) ||
        !read(party,original) || field<Ptr>(original,0x88)!=save) return "service";
    // 05C6B77E and 05C6B7B9 allocate and release one byte for this owner.
    unsigned char token=0;
    __try {
        if (m.open(&token,party)!=&token || !owned.capture(m) ||
            owned.game!=before.game || owned.save!=save) return "uncertain";
        const char* issue=owned.check(m);
        Ptr activeParty=0;
        Team team{};
        U64 uid=0;
        if (!issue && (!read(save+0x2e0,activeParty) || activeParty!=party ||
            !read(activeParty,current) || std::memcmp(original,current,sizeof(original)) ||
            !read(save+0x10,team) || std::memcmp(&team,&proof.team,sizeof(team)) ||
            !read(object+0x70,uid) || uid!=proof.uid || value(object,id)!=proof.value ||
            stock(save+0x700,id)!=proof.count)) issue="stale";
        if (!issue) issue=invoke(save+0x700,object,id,m);
        // The destructor clears the current global slot. Never let it
        // destroy another owner's service, even after an interrupted use.
        if (!now.capture(m) || now!=owned) return "uncertain";
        m.close(&token);
        return now.capture(m) && now==before ? issue : "uncertain";
    }
    __except (GetExceptionCode()==EXCEPTION_ACCESS_VIOLATION ?
              EXCEPTION_EXECUTE_HANDLER : EXCEPTION_CONTINUE_SEARCH) {
        return "uncertain";
    }
}

template<class ActiveSave>
const char* useOne(Ptr save,ActiveSave currentSave,Ptr object,int id,int expected,const Methods& methods) {
    if (!supported(id)) return "invalid";
    U64 uid=0,afterUid=0;
    Team team{};
    if (!save || currentSave()!=save || !read(object+0x70,uid) || !uid || !read(save+0x10,team) ||
        expected<0 || expected!=value(object,id)) return "stale";
    if (id>=book && expected==id-(id>=small ? small : book)) return "noeffect";
    if (id>=small && (team.contains(0,uid) || team.contains(1,uid))) return "unsafe";
    if (id==small+1 && !fitsPresets(save,uid)) return "preset";
    const Ptr bag=save+0x700;
    const int before=stock(bag,id);
    if (before<=0) return before==0 ? "empty" : "unavailable";
    if (const auto error=invokeWithService(save,object,id,methods,{team,uid,expected,before})) return error;
    if (currentSave()!=save || !read(object+0x70,afterUid) || afterUid!=uid ||
        stock(bag,id)!=before-1) return "uncertain";
    const int after=value(object,id);
    const bool changed=id>=book ? after==id-(id>=small ? small : book) : after>expected;
    return changed ? "ok" : "uncertain";
}
} // namespace training
