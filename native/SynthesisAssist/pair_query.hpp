// Included inside roster.cpp's unnamed namespace. This query has the same
// two parent objects and "currently available" flag as the game's search UI.
#pragma once

struct ChildSpeciesVector {
    uint32_t* first;
    uint32_t* last;
    uint32_t* end;
};
using EnumerateChildren = void (*)(ChildSpeciesVector*, Ptr, Ptr, bool);

Ptr pairMember(Ptr save, U64 key) {
    Ptr sentinel, cursor;
    size_t count;
    unsigned char nil;
    if (!read(save,sentinel) || !read(save+8,count) || count < 2 || count > maxRows ||
        !read(sentinel+0x19,nil) || nil != 1 || !read(sentinel+8,cursor)) return 0;
    // MSVC's red-black tree has height at most 2*log2(n+1).
    for (int depth=0; cursor != sentinel && depth<32; ++depth) {
        unsigned char node[0x30];
        if (!copy(cursor,node,sizeof(node)) || node[0x19] != 0) return 0;
        U64 nodeKey=field<U64>(node,0x20);
        if (key == nodeKey) {
            Ptr object=field<Ptr>(node,0x28);
            U64 id;
            return read(object+0x70,id) && id==key ? object : 0;
        }
        cursor=field<Ptr>(node,key<nodeKey ? 0 : 0x10);
    }
    return 0;
}

bool canQueryParent(Ptr object, Ptr expectedVtable) {
    Ptr vtable, pedigreeHolder;
    Ptr pedigreeAlternatives[2];
    // The roster deserializer constructs this exact derived type. Its
    // preview getters read the species, level, plus and pedigree at +118h.
    return object && read(object,vtable) && vtable == expectedVtable &&
           read(object+0x118,pedigreeHolder) && read(pedigreeHolder,pedigreeAlternatives);
}

int pairLevel(Ptr base, Ptr object, int experience) {
    // Calculate directly from the XP table used by the game. Unlike the UI's
    // vfunc+58h wrapper, vfunc+78h does not overwrite the cached level at +64h.
    Ptr tables[2],plusCurve,vtable,fn;
    if (!base || experience<0 || !read(base+0xabe0b30,tables) || !tables[0] || !tables[1] ||
        !read(base+0xabf6798,plusCurve) || !plusCurve ||
        !read(object,vtable) || vtable!=base+0x98b9de8 ||
        !read(vtable+0x78,fn) || fn!=base+0x5671d00) return 0;
    using LevelFromXP=int(*)(Ptr,int);
    // The original eligibility check (RVA 0562F3A0) adds one before the
    // displayed Lv10 threshold. Zero is reserved here for an unavailable read.
    __try {
        int raw=reinterpret_cast<LevelFromXP>(fn)(object,experience);
        return raw>=0 && raw<=99 ? raw+1 : 0;
    }
    __except (GetExceptionCode()==EXCEPTION_ACCESS_VIOLATION ?
              EXCEPTION_EXECUTE_HANDLER : EXCEPTION_CONTINUE_SEARCH) { return 0; }
}

struct ParentValues { Ptr monster; int32_t species, level, plus; int32_t reserved; };
struct PairValues { ParentValues a,b; bool legalOnly; };
static_assert(sizeof(ParentValues)==0x18 && offsetof(PairValues,legalOnly)==0x30);
bool previewValues(Ptr base, Ptr monster, ParentValues& values, int& cached) {
    unsigned char row[0xc8];
    if (!canQueryParent(monster,base+0x98b9de8) || !copy(monster,row,sizeof(row))) return false;
    const auto decoded=[&](size_t p) { return field<int>(row,p)^field<int>(row,p+4); };
    cached=field<int>(row,0x64);
    values={monster,decoded(0x50),pairLevel(base,monster,decoded(0x38))-1,decoded(0xc0),0};
    return values.species>=0 && values.species<0x26b && values.level>=9 &&
           values.level<=99 && values.plus>=0 && values.plus<=100;
}

bool queryWithLevels(Ptr base, PairValues& pair, ChildSpeciesVector& result) {
    // Same core as the game's search wrapper; both actual parents stay present
    // for the four-grandparent branch. The UI ordinarily updates each cache
    // before constructing this input. Build it locally when a cache is stale.
    using EnumeratePair=void(*)(const PairValues*,ChildSpeciesVector*);
    __try { reinterpret_cast<EnumeratePair>(base+0x562f500)(&pair,&result); return true; }
    __except (GetExceptionCode()==EXCEPTION_ACCESS_VIOLATION ?
              EXCEPTION_EXECUTE_HANDLER : EXCEPTION_CONTINUE_SEARCH) { return false; }
}
bool invokeChildren(EnumerateChildren enumerate, ChildSpeciesVector& result, Ptr first, Ptr second) {
    __try { enumerate(&result,first,second,true); return true; }
    __except (GetExceptionCode() == EXCEPTION_ACCESS_VIOLATION ?
              EXCEPTION_EXECUTE_HANDLER : EXCEPTION_CONTINUE_SEARCH) { return false; }
}

struct PreviewParent { ParentValues values{}; int cachedLevel{}; };
struct PairBatchCache {
    std::unordered_map<U64,PreviewParent> parents;
    std::unordered_map<unsigned,std::string> speciesNames;
};

bool pairResults(std::string& wire, const ChildSpeciesVector& result, uint32_t* storage,
                 size_t capacity, TextFor kind, PairBatchCache& cache) {
    if (result.first!=storage || result.end!=storage+capacity ||
        result.last<storage || result.last>storage+capacity || result.last==storage) return false;
    std::string ordered;
    bool seen[1024]{};
    for (auto p=storage; p!=result.last; ++p) {
        unsigned species=*p & 0x3ffu;
        if ((*p & 0x1fc000u) || seen[species]) return false;
        auto name=cache.speciesNames.find(species);
        if (name==cache.speciesNames.end()) {
            std::string key;
            if (!appendName(key,kind,species)) return false;
            name=cache.speciesNames.emplace(species,std::move(key)).first;
        }
        ordered+=name->second;
        seen[species]=true;
        ordered+='\n';
    }
    wire+=ordered;
    return true;
}

bool previewReady(Ptr base) {
    // The caller first verifies the executable via image(). Check the preview
    // wrapper's entry, its dispatch instruction and all four recipe tables.
    constexpr unsigned char entry[]={0x48,0x89,0x5c,0x24,0x08,0x48,0x89,0x6c,0x24,0x10};
    constexpr unsigned char dispatch[]={0xe8,0x79,0xf8,0xff,0xff};
    unsigned char signature[sizeof(entry)], call[sizeof(dispatch)];
    Ptr tables[4];
    return base && copy(base+0x562fc00,signature,sizeof(signature)) &&
        !std::memcmp(signature,entry,sizeof(entry)) &&
        copy(base+0x562fc82,call,sizeof(call)) && !std::memcmp(call,dispatch,sizeof(dispatch)) &&
        read(base+0xabf6228,tables) && tables[0] && tables[1] && tables[2] && tables[3];
}

template<class ReadParent>
const PreviewParent* cachedParent(PairBatchCache& cache, U64 id, ReadParent readParent) {
    auto found=cache.parents.find(id);
    if (found==cache.parents.end()) {
        PreviewParent parent;
        if (!readParent(id,parent)) return nullptr;
        found=cache.parents.emplace(id,parent).first;
    }
    return &found->second;
}

bool queryBatchChildren(Ptr base, Ptr save, U64 first, U64 second, Ptr& a, Ptr& b,
                        ChildSpeciesVector& result, PairBatchCache& cache, const char*& error) {
    const auto readParent=[base,save](U64 id,PreviewParent& parent) {
        return previewValues(base,pairMember(save,id),parent.values,parent.cachedLevel);
    };
    const auto* left=cachedParent(cache,first,readParent);
    const auto* right=cachedParent(cache,second,readParent);
    if (!left || !right || left->values.monster==right->values.monster) {
        error="native preview needs two available level 10+ parents";
        return false;
    }
    a=left->values.monster;
    b=right->values.monster;
    PairValues pair{left->values,right->values,true};
    auto start=result.first;
    auto end=result.end;
    bool complete=(pair.a.level==left->cachedLevel && pair.b.level==right->cachedLevel)
        ? invokeChildren(reinterpret_cast<EnumerateChildren>(base+0x562fc00),result,a,b)
        : queryWithLevels(base,pair,result);
    if (!complete ||
        result.first!=start || result.end!=end || result.last<=start || result.last>end) {
        error="incomplete native child preview";
        return false;
    }
    return true;
}

bool queryChildren(Ptr base, Ptr save, U64 first, U64 second, Ptr& a, Ptr& b,
                   ChildSpeciesVector& result, const char*& error) {
    if (!previewReady(base)) { error="native child preview unavailable"; return false; }
    PairBatchCache cache;
    return queryBatchChildren(base,save,first,second,a,b,result,cache,error);
}

bool readPair(Ptr base, Ptr save, U64 first, U64 second, TextFor kind, PairBatchCache& cache,
              std::string& wire, const char*& error) {
    // Output is deduplicated by 10-bit species. Preallocating the whole key
    // domain prevents the game's vector from replacing or freeing this memory.
    uint32_t storage[1024];
    ChildSpeciesVector result{storage,storage,storage+1024};
    Ptr a,b;
    if (!queryBatchChildren(base,save,first,second,a,b,result,cache,error)) return false;
    if (pairResults(wire,result,storage,1024,kind,cache)) return true;
    error="unrecognized native child preview";
    return false;
}
