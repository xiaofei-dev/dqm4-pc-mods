// The normal skill assignment screen applies the accepted gain at 05B5592A,
// then deducts that gain at 05B55937. Both routines operate exclusively on
// the 40-byte inline skill container; abilities are read from unlock thresholds.
#pragma once
struct SkillSlot {int id,points; unsigned char present,pad[3];};
struct SkillBank {SkillSlot slots[3]; int unspent;};
static_assert(sizeof(SkillSlot)==12 && sizeof(SkillBank)==40);
struct SlotSpend {std::string key; int points{},add{},numeric=-1;};
struct ParentSpend {U64 id{}; int unspent{}; std::vector<SlotSpend> trees;};
struct SpendPlan {ParentSpend parents[2];};
// A build may keep its own enhanced body across generations. The exception
// is exact and asymmetric, including in the isolated SP projection.
struct ParentEnhancement {
    unsigned maxPlus=0;
    U64 body=0;
    unsigned bodyPlus=0;
    bool permits(U64 id,unsigned plus) const {
        return body && id==body ? plus==bodyPlus : plus<=maxPlus;
    }
};
struct ProjectedParent {
    alignas(16) std::array<unsigned char,0x140> object{};
    Ptr live{};
    SkillBank before{},after{};
};
using AddToTree=int(*)(SkillBank*,int,int);
using AddToBalance=void(*)(SkillBank*,int);
struct SpendingMethods {AddToTree tree; AddToBalance balance;};

bool parseId(std::string_view text,U64& id);
bool spendInteger(std::string_view field,int& value) {
    if (field.empty() || field.size()>3) return false;
    auto r=std::from_chars(field.data(),field.data()+field.size(),value);
    return r.ec==std::errc{} && r.ptr==field.data()+field.size() && value>=0 && value<=999;
}
bool parseParentSpend(std::string_view line,U64 uid,ParentSpend& p) {
    std::array<std::string_view,11> fields{};
    size_t count=0;
    for (;;) {
        if (count==fields.size()) return false;
        const auto comma=line.find(',');
        fields[count++]=line.substr(0,comma);
        if (comma==line.npos) break;
        line.remove_prefix(comma+1);
    }
    if (count<5 || (count-2)%3 || !parseId(fields[0],p.id) || p.id!=uid ||
        !spendInteger(fields[1],p.unspent)) return false;
    int total=0;
    for (size_t j=2;j<count;j+=3) {
        SlotSpend t{};
        const auto key=fields[j];
        if (key.empty() || key.size()%2 || key.size()>510 ||
            key.find_first_not_of("0123456789abcdef")!=key.npos ||
            !spendInteger(fields[j+1],t.points) || !spendInteger(fields[j+2],t.add)) return false;
        for (const auto& existing:p.trees) if (existing.key==key) return false;
        total+=t.add;
        t.key=key;
        p.trees.push_back(std::move(t));
    }
    if (total>p.unspent) return false;
    return true;
}
bool parseSpend(std::string_view data,U64 first,U64 second,SpendPlan& plan) {
    const U64 ids[]={first,second};
    // Two IDs, balances, and up to six keys of at most 255 bytes (hex encoded).
    if (data.size()>3200 || first==second) return false;
    SpendPlan parsed{};
    for (int i=0;i<2;++i) {
        auto end=data.find('\n');
        if ((end==data.npos)!=(i==1)) return false;
        auto line=data.substr(0,end);
        if (end!=data.npos) data.remove_prefix(end+1);
        if (!parseParentSpend(line,ids[i],parsed.parents[i])) return false;
    }
    plan=std::move(parsed);
    return true;
}

int skillCap(Ptr table,int id) {
    if (!table || id<0 || id>=0x13e) return 0;
    Ptr v[3]{};
    if (!read(table+8+size_t(id)*0x108+0x30,v) || !v[0] || v[0]>=v[1] || v[1]>v[2] ||
        (v[1]-v[0])%20 || v[1]-v[0]>20*128) return 0;
    int cap=0;
    return read(v[1]-20,cap) && cap>0 && cap<=999 ? cap : 0;
}
bool recipeGroups(Ptr table,int id,TextFor name,std::string& out) {
    // Exact table and group order read by the game's special-evolution
    // predicate at 0562E0B5. Each group consumes one distinct mastered tree.
    Ptr groups[3];
    if (!read(table+size_t(id)*0x108+0x98,groups) || groups[0]>groups[1] || groups[1]>groups[2] ||
        (groups[1]-groups[0])%24 || groups[1]-groups[0]>24*32) return false;
    for (Ptr g=groups[0];g<groups[1];g+=24) {
        Ptr items[3];
        if (!read(g,items) || items[0]>items[1] || items[1]>items[2] ||
            (items[1]-items[0])%4 || items[1]-items[0]>4*0x13e) return false;
        out+=';';
        for (Ptr p=items[0];p<items[1];p+=4) {
            int tree=-1;
            if (p!=items[0]) out+=',';
            if (!read(p,tree) || tree<0 || tree>=0x13e || !appendName(out,name,tree)) return false;
        }
    }
    return true;
}
bool spendingMethods(Ptr base,SpendingMethods& methods,Ptr& table) {
    if (!base || !read(base+0xabe0b10,table) || !table) return false;
    auto signature=[&](size_t offset,std::string_view expected) {
        unsigned char bytes[16];
        return expected.size()<=sizeof(bytes) && copy(base+offset,bytes,expected.size()) &&
               !std::memcmp(bytes,expected.data(),expected.size());
    };
    if (!signature(0x5662d50,"\x40\x56\x48\x83\xec\x20\x3b\x51\x24") ||
        !signature(0x5662df9,"\x89\x4b\x04") || !signature(0x5662b70,"\x44\x8b\x41\x24") ||
        !signature(0x5662bac,"\x89\x41\x24\xc3") || !signature(0x58548b0,"\x48\x8b\x41\x08\x8b\x40\xec\xc3")) return false;
    methods={reinterpret_cast<AddToTree>(base+0x5662d50),reinterpret_cast<AddToBalance>(base+0x5662b70)};
    return true;
}
bool applySkillSpend(SkillBank* bank,const ParentSpend& p,SpendingMethods methods) {
    __try {
        for (const auto& t:p.trees) if (t.add) {
            const int gain=methods.tree(bank,t.add,t.numeric);
            if (gain!=t.add) return false;
            methods.balance(bank,-gain);
        }
        return true;
    } __except (GetExceptionCode()==EXCEPTION_ACCESS_VIOLATION ? EXCEPTION_EXECUTE_HANDLER : EXCEPTION_CONTINUE_SEARCH) { return false; }
}
bool planSkillBank(ProjectedParent& p,ParentSpend& request,TextFor name,Ptr table,SpendingMethods methods) {
    const auto& original=p.before;
    if (original.unspent!=request.unspent) return false;
    auto expected=original;
    int matched=0;
    for (int i=0;i<3;++i) {
        const auto& slot=original.slots[i];
        if (slot.present>1) return false;
        if (!slot.present) continue;
        const int cap=skillCap(table,slot.id);
        std::string key;
        if (!cap || slot.points<0 || slot.points>cap || !appendName(key,name,slot.id)) return false;
        SlotSpend* target=nullptr;
        for (auto& t:request.trees) if (t.key==key) target=&t;
        if (!target || target->numeric>=0 || target->points!=slot.points || target->add>cap-slot.points) return false;
        target->numeric=slot.id;
        expected.slots[i].points+=target->add;
        expected.unspent-=target->add;
        ++matched;
    }
    if (!matched || size_t(matched)!=request.trees.size() || expected.unspent<0) return false;
    p.after=original;
    if (!applySkillSpend(&p.after,request,methods) || std::memcmp(&p.after,&expected,sizeof(expected))) return false;
    std::memcpy(p.object.data()+0x98,&p.after,sizeof(p.after));
    return true;
}
bool prepareSpend(Ptr base,Ptr save,Ptr a,Ptr b,SpendPlan& plan,TextFor skill,
                  ProjectedParent (&projected)[2],SpendingMethods& methods,ParentEnhancement limits={}) {
    Ptr table;
    U64 teams[8]{};
    if (!read(save+0x10,teams) || !spendingMethods(base,methods,table)) return false;
    for (int i=0;i<2;++i) {
        auto& request=plan.parents[i];
        const Ptr live=i==0?a:b;
        auto& p=projected[i];
        for (auto active:teams) if (active==request.id) return false;
        if (!live || !copy(live,p.object.data(),p.object.size())) return false;
        auto* data=p.object.data();
        if (field<Ptr>(data,0)!=base+0x98b9de8 || field<U64>(data,0x70)!=request.id ||
            data[0xc8]!=0 || !limits.permits(request.id,field<unsigned>(data,0xc0)^field<unsigned>(data,0xc4))) return false;
        p.live=live;
        std::memcpy(&p.before,data+0x98,sizeof(p.before));
        if (!planSkillBank(p,request,skill,table,methods)) return false;
    }
    return true;
}
