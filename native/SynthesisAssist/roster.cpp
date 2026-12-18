// Game-thread snapshot and native breeding preview for the active local party.
#define NOMINMAX
#define WIN32_LEAN_AND_MEAN
#include <windows.h>
#include <intrin.h>
#include <array>
#include <charconv>
#include <cstdint>
#include <cstring>
#include <string>
#include <unordered_map>
#include <unordered_set>
#include <vector>
#ifndef ROSTER_TEST_ONLY
#include <LuaMadeSimple/LuaMadeSimple.hpp>
#endif

namespace {
using Ptr = uintptr_t;
using U64 = uint64_t;
using TextFor = const char* (*)(const int*);
constexpr int maxRows = 8192;

// Never pass a client-supplied address into this module.
bool copy(Ptr address, void* out, size_t size) {
    if (address < 0x10000 || address > UINTPTR_MAX - size) return false;
    __try { std::memcpy(out, reinterpret_cast<const void*>(address), size); return true; }
    __except (GetExceptionCode() == EXCEPTION_ACCESS_VIOLATION ?
              EXCEPTION_EXECUTE_HANDLER : EXCEPTION_CONTINUE_SEARCH) { return false; }
}
template<typename T> bool read(Ptr address, T& value) { return copy(address, &value, sizeof(value)); }
template<typename T> T field(const unsigned char* record, size_t offset) {
    T value;
    std::memcpy(&value, record + offset, sizeof(value));
    return value;
}
Ptr image() {
    HMODULE game = GetModuleHandleW(L"DragonQuestMonsters4-Win64-Shipping.exe");
    if (!game || game != GetModuleHandleW(nullptr)) return 0;
    auto base = reinterpret_cast<Ptr>(game);
    auto dos = reinterpret_cast<const IMAGE_DOS_HEADER*>(base);
    auto pe = reinterpret_cast<const IMAGE_NT_HEADERS64*>(base + dos->e_lfanew);
    if (pe->Signature != IMAGE_NT_SIGNATURE || pe->FileHeader.TimeDateStamp != 0x6aec8094 ||
        pe->OptionalHeader.SizeOfImage != 0x25b6b000) return 0;
    const auto same = [base](size_t offset, const char* bytes, size_t n) {
        return std::memcmp(reinterpret_cast<const void*>(base + offset), bytes, n) == 0;
    };
    if (!same(0x5bac920, "\x48\x8b\x05\x21\xdd\x44\x05\xc3", 8) ||
        !same(0x4644d90, "\x48\x89\x5c\x24\x08\x55\x48\x8d\xac\x24\x50\xed", 12) ||
        !same(0x46492c0, "\x48\x89\x5c\x24\x08\x55\x48\x8d\xac\x24\xc0\xf6", 12)) return 0;
    return base;
}

const char* enumName(TextFor get, int value) {
    if (value < 0 || value >= maxRows) return nullptr;
    __try { return get(&value); }
    __except (GetExceptionCode() == EXCEPTION_ACCESS_VIOLATION ?
              EXCEPTION_EXECUTE_HANDLER : EXCEPTION_CONTINUE_SEARCH) { return nullptr; }
}

void hexText(std::string& wire, const unsigned char* bytes, size_t n) {
    constexpr char h[] = "0123456789abcdef";
    for (size_t i = 0; i < n; ++i) {
        wire.push_back(h[bytes[i] >> 4]);
        wire.push_back(h[bytes[i] & 15]);
    }
}
bool appendName(std::string& wire, TextFor get, int id) {
    auto address = reinterpret_cast<Ptr>(enumName(get, id));
    if (!address) return false;
    for (size_t i = 0; i < 256; ++i) {
        unsigned char c;
        if (!read(address+i,c)) return false;
        if (!c) return i != 0;
        hexText(wire,&c,1);
    }
    return false;
}

template<class T> void num(std::string& out, T value, int radix=10) {
    std::array<char,32> buffer{};
    auto result = std::to_chars(buffer.data(),buffer.data()+buffer.size(),value,radix);
    out.append(buffer.data(),result.ptr);
}
#include "pair_query.hpp"
#include "skill_query.hpp"

bool parseId(std::string_view text, U64& id) {
    if (text.empty() || text.size()>16) return false;
    auto last=text.data()+text.size();
    auto r=std::from_chars(text.data(),last,id,16);
    return r.ec==std::errc{} && r.ptr==last && id!=0;
}

template<class Query>
bool pairBatch(std::string_view input, Query query, std::string& out, const char*& error) {
    constexpr size_t maxPairs=64;
    if (input.empty() || input.size()>maxPairs*34) { error="invalid preview batch"; return false; }
    size_t count=0;
    while (!input.empty()) {
        const auto end=input.find('\n');
        const auto row=input.substr(0,end);
        const auto sep=row.find(',');
        U64 first=0,second=0;
        if (++count>maxPairs || sep==row.npos || !parseId(row.substr(0,sep),first) ||
            !parseId(row.substr(sep+1),second) || first==second) { error="invalid preview IDs"; return false; }
        out+="P\n";
        if (!query(first,second,out,error)) return false;
        if (end==input.npos) break;
        input.remove_prefix(end+1);
    }
    return true;
}

struct Team {
    U64 slots[2][4];
    bool contains(int side,U64 uid) const {
        for (U64 id : slots[side]) if (id==uid) return true;
        return false;
    }
};

struct ReadIssue {
    U64 member=0;
    int slot=0;
    std::string message;
};
template<class... Values>
bool readFailed(ReadIssue* issue, const char* fieldName, Values... values) {
    if (issue) {
        auto& message=issue->message;
        message=fieldName;
        if (issue->member) { message+=" member="; num(message,issue->member,16); }
        if (issue->slot) { message+=" slot="; num(message,issue->slot); }
        if constexpr(sizeof...(values)>0) {
            message+=" observed=";
            ((num(message,values),message.push_back('/')),...);
            message.pop_back();
        }
    }
    return false;
}

using LevelFor = int (*)(Ptr,Ptr,int);
bool member(std::string& out, Ptr addr, U64 key, const Team& team, TextFor kind, TextFor skill,
            Ptr base, LevelFor getLevel, ReadIssue* issue=nullptr,bool withBaseStats=false) {
    if (issue) { issue->member=key; issue->slot=0; }
    unsigned char row[0xd0];
    if (!copy(addr,row,sizeof(row))) return readFailed(issue,"roster.member.read");
    if (field<U64>(row,0x70)!=key) return readFailed(issue,"roster.member.uid");
    auto decoded = [&](size_t offset) { return field<int>(row,offset) ^ field<int>(row,offset+4); };
    const int exp = decoded(0x38), species = decoded(0x50), plus = decoded(0xc0);
    const int unspent = field<int>(row,0xbc);
    if (exp<0) return readFailed(issue,"roster.member.experience",exp);
    if (plus<0) return readFailed(issue,"roster.member.plus",plus);
    if (unspent<0) return readFailed(issue,"roster.member.unspent",unspent);
    if (row[0xc8]>1) return readFailed(issue,"roster.member.favorite",int(row[0xc8]));
    const int level=getLevel(base,addr,exp);
    if (level<1 || level>100) {
        return readFailed(issue,"roster.member.level(actual/cache/xp/species)",level,field<int>(row,0x64),exp,species);
    }
    const bool party=team.contains(0,key), reserve=team.contains(1,key);
    out += "M\t"; num(out,key,16); out+='\t';
    if (!appendName(out,kind,species)) return readFailed(issue,"roster.member.species_key",species);
    out+='\t'; num(out,exp); out+='\t'; num(out,plus); out+='\t'; num(out,unspent);
    out+='\t'; num(out,int(row[0xc8])); out+='\t'; num(out,int(party)); out+='\t'; num(out,int(reserve));
    out+='\t';
    const size_t length=field<size_t>(row,0x88), capacity=field<size_t>(row,0x90);
    if (capacity<15 || length>capacity || length>256) return readFailed(issue,"roster.member.nickname_layout(length/capacity)",length,capacity);
    if (length && capacity>=16) {
        unsigned char text[256];
        if (!copy(field<Ptr>(row,0x78),text,length)) return readFailed(issue,"roster.member.nickname_read",length);
        hexText(out,text,length);
    } else hexText(out,row+0x78,length);
    out+='\t'; num(out,level);
    for (int index=0; index<3; ++index) {
        const auto slot=row+0x98+12*index;
        if (issue) issue->slot=index+1;
        if (slot[8]>1) return readFailed(issue,"roster.member.skill_present",int(slot[8]));
        if (!slot[8]) continue;
        int id=field<int>(slot,0), points=field<int>(slot,4);
        if (points<0) return readFailed(issue,"roster.member.skill_points",points);
        out+='\t';
        if (!appendName(out,skill,id)) return readFailed(issue,"roster.member.skill_key",id);
        out+=':'; num(out,points);
    }
    out+='\n';
    // The +80h getter on this roster type returns object+8 (0453AEB0).
    // 05667A1D takes these six values *before* the optional cap clamp
    // (046A3810), skill bonuses and equipment. Order from 0456B9C0:
    // max HP, max MP, attack, defence, agility, wisdom. These are current
    // growth values, not caps. Keep the favorite proof's exact M line intact.
    if (withBaseStats && base && field<Ptr>(row,0)==base+0x98b9de8) {
        int values[6];
        bool valid=true;
        for (size_t i=0;i<6;++i) {
            values[i]=decoded(8+i*8);
            if (values[i]<1 || values[i]>9999) valid=false;
        }
        if (valid) {
            out+="V\t"; num(out,key,16);
            for (int value : values) { out+='\t'; num(out,value); }
            out+='\n';
        }
    }
    if (issue) { issue->member=0; issue->slot=0; }
    return true;
}

// Only generation numbers leave the DLL. Object and pedigree references are
// compared within this game process; neither is a persistent save-slot ID.
struct ParentProof {
    std::array<Ptr,4> refs{};
    U64 generation=0;
    std::string traits;
};

// The character serializer at RVA 05667CE0 (image() above) uses the size
// enum at +58h/+5Ch and the personality enum at +D8h. The original enum
// tables at 0456B8D0 / 0456C050 are S,L and 13 personalities respectively.
// No native stat calculation, cached UI values or equipment are consulted.
std::string liveBuildTraits(Ptr object,const std::array<Ptr,4>& refs) {
    int sizes[2], nature;
    if (!read(object+0x58,sizes) || !read(object+0xd8,nature)) return {};
    int size=sizes[0]^sizes[1];
    std::string traits=size==0 ? "S\t" : size==1 ? "L\t" : "-\t";
    if (nature>=0 && nature<13) num(traits,nature);
    else traits+='-';

    // RVA 0566D9D0 prefers the first non-null alternative. RVA 05670D00
    // indexes 2 parents, then 4 grandparents, at +8h in 60h-byte slots.
    // Only the first 2Eh bytes are the NUL-terminated species enum key
    // (056719E0, 05667F42). Do not read the nickname or deeper generations.
    const Ptr pedigree=refs[2] ? refs[2] : refs[3];
    if (!pedigree) return traits+"\t0"; // confirmed founder
    std::string slots;
    for (size_t i=0;i<6;++i) {
        unsigned char key[0x2e];
        if (pedigree>UINTPTR_MAX-(8+i*0x60) ||
            !copy(pedigree+8+i*0x60,key,sizeof(key))) return traits+"\t-";
        auto end=static_cast<const unsigned char*>(std::memchr(key,0,sizeof(key)));
        if (!end || (end!=key && !MultiByteToWideChar(CP_UTF8,MB_ERR_INVALID_CHARS,
                reinterpret_cast<const char*>(key),static_cast<int>(end-key),nullptr,0))) return traits+"\t-";
        slots+='\t';
        hexText(slots,key,end-key);
    }
    return traits+"\t6"+slots;
}
struct RosterProof {
    Ptr save=0, sentinel=0;
    U64 generation=0;
    std::unordered_map<U64,ParentProof> parents;
};
void appendProof(std::string& wire,RosterProof& current,RosterProof& previous,U64& next) {
    const bool same=current.save==previous.save && current.sentinel==previous.sentinel;
    current.generation=same ? previous.generation : ++next;
    wire+="S\t"; num(wire,current.generation,16); wire+='\n';
    for (auto& [uid,p] : current.parents) {
        auto prior=previous.parents.find(uid);
        p.generation=same && prior!=previous.parents.end() && prior->second.refs==p.refs &&
            prior->second.traits==p.traits
            ? prior->second.generation : ++next;
        wire+="I\t"; num(wire,uid,16); wire+='\t'; num(wire,p.generation,16); wire+='\n';
        if (!p.traits.empty()) {
            wire+="B\t"; num(wire,uid,16); wire+='\t'; wire+=p.traits; wire+='\n';
        }
    }
    previous=std::move(current);
}

// Both views traverse the same live tree. Field samples never read talents
// or pedigrees. Only explicitly tracked trainees need XP-based levels.
template<class Visitor>
bool walkRoster(Ptr save, ReadIssue* issue, RosterProof* proof, Visitor visit) {
    Ptr sentinel=0, root=0;
    size_t count=0;
    unsigned char nil=0;
    if (issue) { issue->member=0; issue->slot=0; }
    if (!read(save,sentinel) || !read(save+8,count)) return readFailed(issue,"roster.tree.header");
    if (count==0 || count>maxRows) return readFailed(issue,"roster.tree.count",count);
    if (!read(sentinel+0x19,nil) || nil!=1) return readFailed(issue,"roster.tree.sentinel",int(nil));
    if (!read(sentinel+8,root)) return readFailed(issue,"roster.tree.root");
    if (proof) { proof->save=save; proof->sentinel=sentinel; }
    std::vector<Ptr> pending{root};
    std::unordered_set<Ptr> seen;
    while (!pending.empty()) {
        Ptr p=pending.back(); pending.pop_back();
        if (p==sentinel) continue;
        unsigned char node[0x30];
        if (!seen.insert(p).second) return readFailed(issue,"roster.tree.repeated_node",seen.size());
        if (seen.size()>count) return readFailed(issue,"roster.tree.extra_nodes",seen.size(),count);
        if (!copy(p,node,sizeof(node))) return readFailed(issue,"roster.tree.node_read",seen.size());
        if (node[0x19]!=0) return readFailed(issue,"roster.tree.node_flag",int(node[0x19]));
        const Ptr object=field<Ptr>(node,0x28);
        const U64 uid=field<U64>(node,0x20);
        if (!visit(object,uid)) return false;
        pending.push_back(field<Ptr>(node,0)); pending.push_back(field<Ptr>(node,0x10));
    }
    return seen.size()==count || readFailed(issue,"roster.tree.incomplete",seen.size(),count);
}

// Same build as image(). The character serializer (05708C24) binds
// _accessory_unique_id to +D0h, initialized to zero at 05654053. Resolve
// only that individual key in the active save's _accessories tree
// (05C54128, 05C523D6, 05C4848D), never an inventory match by type.
// Omit the optional E line on a failed read. It is display data only and
// must not change M lines, parent identity, or the lightweight field poll.
void appendAccessory(std::string& out, Ptr save, Ptr object, U64 uid) {
    U64 key;
    if (!read(object+0xd0,key)) return;
    if (!key) {
        out+="E\t"; num(out,uid,16); out+="\tnone\n";
        return;
    }
    Ptr head, node;
    size_t count;
    unsigned char nil;
    if (!read(save+0x780,head) || !read(save+0x788,count) || !count || count>maxRows ||
        !read(head+0x19,nil) || nil!=1 || !read(head+8,node)) return;
    // Red-black tree height is below 32 for maxRows. A malformed cycle
    // cannot turn a missing accessory into an unbounded scan.
    for (size_t depth=0;node!=head && depth<count && depth<32;++depth) {
        unsigned char entry[0x30];
        if (!copy(node,entry,sizeof(entry)) || entry[0x19]!=0) return;
        const U64 candidate=field<U64>(entry,0x20);
        if (candidate!=key) {
            node=field<Ptr>(entry,key<candidate ? 0 : 0x10);
            continue;
        }
        // 0563FE90 stores _unique_id, _id and two optional added traits.
        // 05865AB0/05865AD3 independently check the presence bytes.
        unsigned char gear[0x19];
        if (!copy(field<Ptr>(entry,0x28),gear,sizeof(gear)) || field<U64>(gear,0)!=key) return;
        const int id=field<int>(gear,8);
        const unsigned first=gear[0x10],second=gear[0x18];
        if (id<0 || id>65 || first>1 || second>first) return;
        const int a=field<int>(gear,0xc), b=field<int>(gear,0x14);
        if ((first && (a<0 || a>120)) || (second && (b<0 || b>120 || a==b))) return;
        out+="E\t"; num(out,uid,16); out+='\t'; num(out,id);
        if (first) { out+='\t'; num(out,a); }
        if (second) { out+='\t'; num(out,b); }
        out+='\n';
        return;
    }
}

bool monsters(std::string& out, Ptr save, TextFor kind, TextFor skill, Ptr base,LevelFor getLevel,
              ReadIssue* issue=nullptr,RosterProof* proof=nullptr,bool withAccessories=false) {
    Team team{};
    if (!read(save+0x10,team)) return readFailed(issue,"roster.party_slots");
    return walkRoster(save,issue,proof,[&](Ptr object,U64 uid) {
        if (!member(out,object,uid,team,kind,skill,base,getLevel,issue,proof!=nullptr)) return false;
        if (proof) {
            ParentProof parent;
            parent.refs[0]=object;
            Ptr vtable=0;
            const bool knownObject=base && read(object,vtable) && vtable==base+0x98b9de8;
            if (withAccessories && knownObject) appendAccessory(out,save,object,uid);
            Ptr alternatives[2];
            if (read(object+0x118,parent.refs[1]) && read(parent.refs[1],alternatives)) {
                parent.refs[2]=alternatives[0]; parent.refs[3]=alternatives[1];
                if (knownObject) parent.traits=liveBuildTraits(object,parent.refs);
                proof->parents.emplace(uid,std::move(parent));
            }
        }
        return true;
    });
}

template<class Visitor>
bool walkBestiary(Ptr save, ReadIssue* issue, Visitor visit) {
    // std::unordered_map traversal used by the game's bestiary serializer.
    // Its state names are 知らない, 見た事がある, 仲間にした事がある.
    Ptr sentinel=0,p=0;
    size_t count=0;
    if (!read(save+0x5a8,sentinel) || !read(save+0x5b0,count)) return readFailed(issue,"bestiary.header");
    if (count>maxRows) return readFailed(issue,"bestiary.count",count);
    if (!read(sentinel,p)) return readFailed(issue,"bestiary.sentinel");
    for (size_t i=0; i<count; ++i) {
        unsigned char row[0x1c];
        if (p==sentinel) return readFailed(issue,"bestiary.incomplete",i,count);
        if (!copy(p,row,sizeof(row))) return readFailed(issue,"bestiary.row_read",i);
        int state=field<int>(row,0x14);
        if (state<0 || state>2) return readFailed(issue,"bestiary.registration_state",state);
        if (state==2 && !visit(field<int>(row,0x10))) return readFailed(issue,"bestiary.species_key",field<int>(row,0x10));
        p=field<Ptr>(row,0);
    }
    return p==sentinel || readFailed(issue,"bestiary.extra_nodes",count);
}

bool bestiary(std::string& out, Ptr save, TextFor kind,ReadIssue* issue=nullptr) {
    return walkBestiary(save,issue,[&](int species) {
        out+="K\t";
        if (!appendName(out,kind,species)) return false;
        out+='\n';
        return true;
    });
}

#include "build_favorites.hpp"
#if !defined(ROSTER_FIXTURE) || defined(ROSTER_TEST_ONLY)
#include "completed_points.hpp"
#include "training_items.hpp"
#endif

// Process-local enum names are immutable. Keep copied strings only. Never
// retain pointers to game-owned strings, a save or individual objects here.
struct ScoutNames {
    std::array<std::string,0x26b> names;
    bool append(std::string& out,TextFor kind,int species) {
        if (species<0 || static_cast<size_t>(species)>=names.size()) return false;
        auto& cached=names[species];
        if (cached.empty()) {
            std::string key;
            if (!appendName(key,kind,species)) return false;
            cached=std::move(key);
        }
        out+=cached;
        return true;
    }
};

using Trainees=std::unordered_set<U64>;
bool scoutTrainees(std::string_view ids,Trainees& tracked) {
    if (ids.empty() || ids.size()>maxRows*17 || ids.back()==',') return false;
    while (!ids.empty()) {
        auto end=ids.find(',');
        U64 uid=0;
        if (tracked.size()>=maxRows || !parseId(ids.substr(0,end),uid) || !tracked.insert(uid).second) return false;
        if (end==ids.npos) break;
        ids.remove_prefix(end+1);
    }
    return true;
}

// Use the same guarded, non-caching XP lookup as the breeding screen.
// A stale level cache (object+64h) cannot prove a trainee is ready.
int scoutLevel(Ptr base,Ptr object,U64 uid,LevelFor getLevel) {
    int xp[2]{},after[2]{};
    U64 actual=0;
    if (!getLevel || !read(object+0x38,xp)) return 0;
    const int experience=xp[0]^xp[1];
    if (experience<0) return 0;
    const int level=getLevel(base,object,experience);
    return level>=1 && level<=100 && read(object+0x70,actual) && actual==uid
        && read(object+0x38,after) && (after[0]^after[1])==experience ? level : 0;
}

bool scoutRoster(std::string& out,Ptr save,TextFor kind,ScoutNames& names,RosterProof& current,
                 const Trainees& tracked,Ptr base,LevelFor getLevel) {
    Team team{};
    if (!read(save+0x10,team)) return false;
    out="SCOUT3\n";
    if (!walkRoster(save,nullptr,&current,[&](Ptr object,U64 uid) {
        U64 actual=0;
        int encoded[2]{};
        unsigned char favorite=0;
        if (!uid || !read(object+0x70,actual) || actual!=uid || !read(object+0x50,encoded) ||
            !read(object+0xc8,favorite) || favorite>1) return false;
        const bool party=team.contains(0,uid), reserve=team.contains(1,uid);
        if (party && reserve) return false;
        out+="M\t"; num(out,uid,16); out+='\t';
        if (!names.append(out,kind,encoded[0]^encoded[1])) return false;
        const int level=tracked.contains(uid) ? scoutLevel(base,object,uid,getLevel) : 0;
        out+='\t';
        if (level) num(out,level); else out+='-';
        out+=favorite ? "\t1" : "\t0";
        out+=party ? "\t1" : "\t0";
        out+=reserve ? "\t1\n" : "\t0\n";
        return true;
    })) return false;
    if (!walkBestiary(save,nullptr,[&](int species) {
        out+="K\t";
        if (!names.append(out,kind,species)) return false;
        out+='\n';
        return true;
    })) return false;
    Ptr sentinel=0;
    // Discard a sample straddling a team edit without changing save identity.
    Team after{};
    return read(save,sentinel) && sentinel==current.sentinel &&
        read(save+0x10,after) && std::memcmp(&team,&after,sizeof(team))==0;
}

// Preserve the full scan's parent proof on a field sample of the same save.
// A different active save/tree starts a fresh session for BOTH entry points.
void appendScoutSession(std::string& wire,RosterProof& current,RosterProof& previous,U64& next) {
    if (!previous.generation || current.save!=previous.save || current.sentinel!=previous.sentinel) {
        current.generation=++next;
        previous=std::move(current);
    }
    wire+="S\t"; num(wire,previous.generation,16); wire+='\n';
}
}

#ifndef ROSTER_FIXTURE
namespace RC::Unreal { __declspec(dllimport) bool IsInGameThread(); }
namespace {
#include "mating_options.hpp"
#include "training_progress.inl"
}

extern "C" __declspec(dllexport) int synthesis_mating_options(lua_State* state) {
    RC::LuaMadeSimple::Lua lua(state);
    char wire[2]{};
    if (const auto error=readMatingOptions(image(),RC::Unreal::IsInGameThread(),wire)) {
        lua.set_nil();
        lua.set_string(std::string_view(error));
        return 2;
    }
    lua.set_string(std::string_view(wire,sizeof(wire)));
    return 1;
}

static Ptr activeSave(Ptr base,const char*& error) {
    Ptr game=0, save=0;
    if (!base) error="unsupported game build";
    else if (!read(base+0xaffa648,game) || !game || !read(game+0x5c8,save) || !save) error="no active save";
    return save;
}

// These exports are synchronous on the game thread only.
static RosterProof lastRoster;
static U64 nextGeneration=0;

extern "C" __declspec(dllexport) int roster_completed_points(lua_State* state) {
    RC::LuaMadeSimple::Lua lua(state);
    const Ptr base=image();
    Ptr table=0;
    SpendingMethods methods{};
    const char* error="completed skill allocation unavailable";
    if (base && RC::Unreal::IsInGameThread() && lua.is_string(1) && spendingMethods(base,methods,table)) {
        auto currentSave=[&]() {
            const char* ignored=nullptr;
            return activeSave(base,ignored);
        };
        error=completedPoints(lua.get_string(1),lastRoster,currentSave,base,pairLevel,
            reinterpret_cast<TextFor>(base+0x4644d90),reinterpret_cast<TextFor>(base+0x46492c0),
            table,methods);
        if (!error) {
            lua.set_bool(true);
            return 1;
        }
    }
    lua.set_nil();
    lua.set_string(std::string_view(error));
    return 2;
}

extern "C" __declspec(dllexport) int roster_favorite_build(lua_State* state) {
    RC::LuaMadeSimple::Lua lua(state);
    const Ptr base=image();
    const char* error=nullptr;
    if (base && RC::Unreal::IsInGameThread() && lua.is_string(1)) {
        auto currentSave=[&]() { return activeSave(base,error); };
        if (favoriteBuild(lua.get_string(1),lastRoster,currentSave,base,pairLevel,
                reinterpret_cast<TextFor>(base+0x4644d90),reinterpret_cast<TextFor>(base+0x46492c0))) {
            lua.set_bool(true);
            return 1;
        }
    }
    lua.set_nil();
    lua.set_string("build favorite could not be verified");
    return 2;
}

// One member proof for a stock read. An explicit suffix is required to
// consume one item. No pointer or client-supplied quantity crosses the ABI.
static std::string trainingRequest(Ptr base,std::string_view request,bool use) {
    const auto split=request.find('\n');
    if (!base || split==request.npos || request.size()>4096) return "unavailable";
    auto currentSave=[&]() {
        const char* ignored=nullptr;
        return activeSave(base,ignored);
    };
    Ptr live=0;
    if (!verifiedBuildMember(request.substr(0,split+1),lastRoster,currentSave,base,pairLevel,
        reinterpret_cast<TextFor>(base+0x4644d90),reinterpret_cast<TextFor>(base+0x46492c0),live))
        return "stale";
    const Ptr save=lastRoster.save;
    request.remove_prefix(split+1);
    if (!use) {
        if (!request.empty()) return "invalid";
        std::string counts=trainingPostgame(save) ? "1" : "0";
        for (int id=training::first;id<=training::last;++id) {
            if (!training::supported(id)) continue;
            const int count=training::stock(save+0x700,id);
            if (count<0) return "unavailable";
            counts+='\t';
            num(counts,count);
        }
        if (currentSave()!=save) return "stale";
        return counts;
    }
    int id=0,expected=0;
    const auto end=request.data()+request.size();
    const auto item=std::from_chars(request.data(),end,id);
    if (item.ec!=std::errc{} || item.ptr==end || *item.ptr!='\t' || !training::supported(id)) return "invalid";
    const auto value=std::from_chars(item.ptr+1,end,expected);
    if (value.ec!=std::errc{} || value.ptr!=end || expected<0) return "invalid";
    training::Methods methods{};
    if (const auto error=training::methodsFor(base,id,methods)) return error;
    return training::useOne(save,currentSave,live,id,expected,methods);
}

static int trainingLua(lua_State* state,bool use) {
    RC::LuaMadeSimple::Lua lua(state);
    std::string response="unavailable";
    if (RC::Unreal::IsInGameThread() && lua.is_string(1))
        response=trainingRequest(image(),lua.get_string(1),use);
    lua.set_string(std::string_view(response));
    return 1;
}
extern "C" __declspec(dllexport) int roster_training_items(lua_State* state) {
    return trainingLua(state,false);
}
extern "C" __declspec(dllexport) int roster_use_training_item(lua_State* state) {
    return trainingLua(state,true);
}

extern "C" __declspec(dllexport) int roster_scout_snapshot(lua_State* state) {
    RC::LuaMadeSimple::Lua lua(state);
    if (!RC::Unreal::IsInGameThread()) { lua.set_nil(); return 1; }
    static const auto base=image();
    static ScoutNames names;
    Trainees tracked;
    if (lua.is_string(1) && !scoutTrainees(lua.get_string(1),tracked)) tracked.clear();
    const char* error=nullptr;
    const Ptr save=activeSave(base,error);
    RosterProof current;
    std::string wire;
    const bool complete=!error &&
        scoutRoster(wire,save,reinterpret_cast<TextFor>(base+0x4644d90),names,current,tracked,base,pairLevel);
    if (error || activeSave(base,error)!=save) {
        // A gap in save ownership must not let a recycled address inherit
        // the previous generation, even if the tree addresses match later.
        lastRoster={};
        lua.set_nil();
        return 1;
    }
    if (!complete) { lua.set_nil(); return 1; }
    appendScoutSession(wire,current,lastRoster,nextGeneration);
    lua.set_string(std::string_view(wire));
    return 1;
}

extern "C" __declspec(dllexport) int roster_snapshot(lua_State* state) {
    RC::LuaMadeSimple::Lua lua(state);
    static const auto base=image();
    const char* error=nullptr;
    Ptr save=activeSave(base,error);
    std::string wire="ROSTER2\n";
    ReadIssue issue;
    RosterProof current;
    if (!error) {
        auto kind=reinterpret_cast<TextFor>(base+0x4644d90);
        auto skill=reinterpret_cast<TextFor>(base+0x46492c0);
        // Older scripts parse only the original rows. They pass no argument.
        const bool withAccessories=lua.is_string(1) && lua.get_string(1)=="accessories";
        if (!monsters(wire,save,kind,skill,base,pairLevel,&issue,&current,withAccessories) ||
            !bestiary(wire,save,kind,&issue)) error=issue.message.c_str();
    }
    if (error) { lastRoster={}; lua.set_nil(); lua.set_string(std::string_view(error)); return 2; }
    appendProof(wire,current,lastRoster,nextGeneration);
    lua.set_string(std::string_view(wire));
    return 1;
}

extern "C" __declspec(dllexport) int roster_pairs(lua_State* state) {
    RC::LuaMadeSimple::Lua lua(state);
    static const auto base=image();
    const char* error=nullptr;
    Ptr save=activeSave(base,error);
    std::string wire="PAIRS1\n";
    if (!error && !lua.is_string(1)) error="expected preview IDs";
    if (!error) {
        const auto kind=reinterpret_cast<TextFor>(base+0x4644d90);
        if (!previewReady(base)) error="native child preview unavailable";
        else {
            // All reads in this batch execute synchronously on the game thread.
            PairBatchCache cache;
            auto query=[baseAddress=base,save,kind,&cache](U64 a,U64 b,std::string& out,const char*& err) {
                return readPair(baseAddress,save,a,b,kind,cache,out,err);
            };
            pairBatch(lua.get_string(1),query,wire,error);
        }
    }
    if (error) { lua.set_nil(); lua.set_string(std::string_view(error)); return 2; }
    lua.set_string(std::string_view(wire));
    return 1;
}

extern "C" __declspec(dllexport) int roster_skills(lua_State* state) {
    RC::LuaMadeSimple::Lua lua(state);
    static const auto base=image();
    const char* error=nullptr;
    Ptr save=activeSave(base,error);
    std::string rows;
    int slots=0;
    if (!error && !lua.is_string(1)) error="expected inheritance preview";
    if (!error) {
        const std::string args(lua.get_string(1));
        const std::string_view whole(args);
        const auto split=whole.find('\n');
        const auto request=whole.substr(0,split);
        const auto firstSep=request.find(',');
        const auto secondSep=firstSep==request.npos ? request.npos : request.find(',',firstSep+1);
        U64 first=0,second=0;
        if (secondSep==request.npos || !parseId(request.substr(0,firstSep),first) ||
            !parseId(request.substr(firstSep+1,secondSep-firstSep-1),second) || first==second) {
            error="invalid inheritance parent IDs";
        } else {
            auto child=request.substr(secondSep+1);
            if (child.empty() || child.size()>510 || child.size()%2 ||
                child.find_first_not_of("0123456789abcdef")!=child.npos) {
                error="invalid child key";
            } else {
                SpendPlan plan{};
                if (split!=whole.npos && !parseSpend(whole.substr(split+1),first,second,plan))
                    error="invalid projected point allocation";
                else readSkills(base,save,first,second,child,reinterpret_cast<TextFor>(base+0x4644d90),
                                reinterpret_cast<TextFor>(base+0x46492c0),slots,rows,error,split==whole.npos?nullptr:&plan);
            }
        }
    }
    if (error) { lua.set_nil(); lua.set_string(std::string_view(error)); return 2; }
    std::string wire="SKILLS1\t";
    num(wire,slots); wire+='\n'; wire+=rows;
    lua.set_string(std::string_view(wire));
    return 1;
}

extern "C" __declspec(dllexport) int roster_skill_caps(lua_State* state) {
    RC::LuaMadeSimple::Lua lua(state);
    const Ptr base=image();
    Ptr table{};
    SpendingMethods methods{};
    std::string out="CAPS1\n";
    if (spendingMethods(base,methods,table)) {
        const auto name=reinterpret_cast<TextFor>(base+0x46492c0);
        for (int id=0;id<0x13e;++id) {
            const int cap=skillCap(table,id);
            if (!cap) continue; // Empty/unused rows have no unlocks.
            std::string key;
            if (!appendName(key,name,id)) continue;
            out+=key; out+=':'; num(out,cap);
            if (!recipeGroups(table,id,name,out)) {
                lua.set_nil(); lua.set_string(std::string_view("native special skill recipe unavailable")); return 2;
            }
            const Ptr entry=table+8+size_t(id)*0x108;
            unsigned char valid{};
            if (!read(entry+0x6c,valid) || valid>1) {
                lua.set_nil(); lua.set_string(std::string_view("native evolution flag unavailable")); return 2;
            }
            if (valid) {
                int to=-1;
                out+='\t';
                if (!read(entry+0x68,to) || to<0 || to>=0x13e || !appendName(out,name,to)) {
                    lua.set_nil(); lua.set_string(std::string_view("native evolution target unavailable")); return 2;
                }
            }
            out+='\n';
        }
    }
    if (out=="CAPS1\n") {lua.set_nil(); lua.set_string(std::string_view("native skill point limits unavailable")); return 2;}
    lua.set_string(std::string_view(out));
    return 1;
}
#endif
