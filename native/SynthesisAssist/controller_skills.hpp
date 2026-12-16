// Offline candidate. Include after final_confirmation.hpp. All entry points
// take a game-thread, viewport-verified local room, never an address from Lua.
#pragma once

struct PickerState {
    Ptr control{}, model{}, list{}, child{};
};
struct PickerArray {
    Ptr data{};
    int32_t count{}, capacity{};
};
struct PickerChoice {
    std::array<int,3> indices{}, ids{}, points{};
    int count{};
};
static_assert(sizeof(PickerArray)==16);

const char* pickerState(Ptr base,Ptr root,PickerState& out) {
    Ptr vt=0,owner=0,rootOwner=0,adapter=0,gate=0,selectorOwner=0,selector=0;
    int ticks=0, modelTicks=0,mode=-1;
    if (!read(root,vt) || !finalField(vt+0x4e0,base+0x5b88630) ||
        !read(root+0xd8,out.control) || !finalField(out.control,base+0x99116a8) ||
        !read(root+0xf0,rootOwner) || !read(out.control+0x60,owner) || rootOwner!=owner ||
        !read(owner+0xf8,out.model) || !finalField(out.model,base+0x9911440) ||
        !read(out.model+0x20,adapter) || !finalField(adapter,base+0x9911640) ||
        !read(adapter+0x18,out.list) || !finalField(out.list,base+0x99115f0))
        return "local skill picker unavailable";
    if (!finalField(out.control+8,0) || !finalField(out.control+0x14,uint8_t{}) ||
        !finalField(out.control+0x20,1) || !finalField(out.control+0x2c,uint8_t{}) ||
        !read(out.control+0x30,ticks) || ticks<1 || !finalField(out.control+0x320,uint8_t{}) ||
        !read(out.control+0x38,mode) || (mode!=0 && mode!=6) ||
        !finalField(out.model+0x70,0) || !finalField(out.model+0x7c,uint8_t{}) ||
        !read(out.model+0x80,modelTicks) || modelTicks<1)
        return "skill picker is changing or a subpage is open";
    if (!read(out.control+0xb8,gate) || !finalField(gate,base+0x9944e60) ||
        !finalField(gate+0x68,Ptr{}) || !finalField(gate+0xa8,Ptr{}))
        return "dialog active in skill picker";
    if (!read(root+(mode?0x118:0xe8),rootOwner) ||
        !read(out.control+(mode?0x88:0x58),selectorOwner) || rootOwner!=selectorOwner ||
        !read(selectorOwner+(mode?0xe8:0xf0),selector) ||
        !finalField(selector,base+(mode?0x990f7c8:0x990f908)))
        return "skill picker parent screen differs";
    if (!read(out.model+0x40,out.child) || !finalField(out.child,base+0x98b9de8))
        return "skill picker child unavailable";
    return nullptr;
}

const char* resolvePickerRows(const PickerState& state,const FinalChoice& preview,
                              const std::vector<int>& points,TextFor skill,PickerChoice& result) {
    SkillVector rows{},visibleRows{};
    if (!read(state.model+0x58,rows) || !read(state.list+0x10,visibleRows) || !rows.first ||
        rows.first>=rows.last || rows.last>rows.end || rows.last-rows.first>sizeof(InheritedSkill)*512 ||
        (rows.last-rows.first)%sizeof(InheritedSkill)) return "invalid skill candidate list";
    const auto count=(rows.last-rows.first)/sizeof(InheritedSkill);
    if (!visibleRows.first || visibleRows.last<=visibleRows.first || visibleRows.last>visibleRows.end ||
        visibleRows.last-visibleRows.first!=12*count) return "skill picker list differs from candidate list";
    const auto slots=count<3?count:3;
    if (preview.skillHex.size()!=slots || points.size()!=slots) return "wrong number of planned skill trees";
    result={}; result.count=static_cast<int>(slots); result.indices.fill(-1);
    std::unordered_set<std::string> seen;
    for (size_t index=0;index<count;++index) {
        InheritedSkill candidate{},ui{};
        std::string key;
        if (!read(rows.first+8*index,candidate) || !read(visibleRows.first+12*index,ui) ||
            candidate.id!=ui.id || candidate.points!=ui.points || candidate.points<0 ||
            !appendName(key,skill,candidate.id) || !seen.insert(key).second)
            return "ambiguous or stale skill candidates";
        for (size_t j=0;j<slots;++j) if (preview.skillHex[j]==key) {
            if (points[j]!=candidate.points) return "inherited points changed since preview";
            result.indices[j]=static_cast<int>(index);
            result.ids[j]=candidate.id; result.points[j]=candidate.points;
        }
    }
    for (int j=0;j<result.count;++j) {
        if (result.indices[j]<0) return "planned skill unavailable";
        for (int k=0;k<j;++k) if (result.indices[j]==result.indices[k]) return "duplicate planned skill";
    }
    return nullptr;
}

bool pickerSignature(Ptr base) {
    struct Site { Ptr offset; const char* bytes; size_t n; };
    const Site sites[]={
        {0x11dc6b0,"\x48\x89\x6c\x24\x18\x48\x89\x74\x24\x20",10},
        {0x5b93c90,"\x48\x89\x5c\x24\x10\x48\x89\x6c\x24\x18\x56\x57",12},
        {0x5b977b5,"\xc7\x44\x24\x40\x02\x00\x00\x00\xc6\x44\x24\x44\x01",13},
        {0x5b977db,"\x0f\x10\x00\x0f\x11\x87\x20\x01\x00\x00",10},
    };
    for (const auto& site:sites) {
        unsigned char bytes[16];
        if (!copy(base+site.offset,bytes,site.n) || std::memcmp(bytes,site.bytes,site.n)) return false;
    }
    return true;
}

// See the native checkbox update at RVA 05B9267A. Its UE array owns global
// indices, including rows outside the visible page. Grow with the same UE
// allocator before touching its entries. The game's refresh recomputes all
// three provisional child slots and the remaining point bank from both parents.
using PickerGrow=int(*)(uint16_t,Ptr,int32_t*);
using PickerRefresh=void(*)(Ptr);
bool setPickerIndices(const PickerState& state,const PickerChoice& choice,PickerGrow grow,PickerRefresh refresh) {
    PickerArray before{};
    if (!read(state.list+0x28,before) || before.count<0 || before.count>3 ||
        before.capacity<before.count || before.capacity>512 || (before.capacity && !before.data) ||
        choice.count<1 || choice.count>3) return false;
    __try {
        auto* current=reinterpret_cast<PickerArray*>(state.list+0x28);
        if (current->capacity<choice.count) {
            // This grow helper takes the old capacity, allocates at least 4
            // entries, and preserves existing contents. It does not set Num.
            grow(0x404,reinterpret_cast<Ptr>(current),&current->capacity);
        }
        if (!current->data || current->capacity<choice.count) return false;
        auto* data=reinterpret_cast<int32_t*>(current->data);
        for (int j=0;j<choice.count;++j) data[j]=choice.indices[j];
        current->count=choice.count;
        refresh(state.model);
        for (int j=0;j<choice.count;++j) if (data[j]!=choice.indices[j]) return false;
        return current->count==choice.count;
    } __except (GetExceptionCode()==EXCEPTION_ACCESS_VIOLATION ?
                EXCEPTION_EXECUTE_HANDLER:EXCEPTION_CONTINUE_SEARCH) { return false; }
}

bool pickerChildResult(Ptr child,const PickerChoice& wanted,std::array<uint8_t,40>& result) {
    if (!copy(child+0x98,result.data(),result.size()) || field<int>(result.data(),36)<0 ||
        field<int>(result.data(),36)>999) return false;
    for (int j=0;j<3;++j) {
        const auto* slot=result.data()+12*j;
        if (slot[8]!=(j<wanted.count?1:0)) return false;
        if (j<wanted.count && (field<int>(slot,0)!=wanted.ids[j] ||
                               field<int>(slot,4)!=wanted.points[j])) return false;
    }
    return true;
}

// Equivalent to the successful stage-1 branch at RVA 05B977B5..05B97801.
// Queuing phase 2 only opens the final confirmation UI on the next game tick.
bool queueFinalScreen(const PickerState& state,const std::array<uint8_t,40>& slots) {
    if (!finalField(state.control+0x20,1) || !finalField(state.control+0x2c,uint8_t{}) ||
        !finalField(state.model+0x40,state.child)) return false;
    __try {
        std::memcpy(reinterpret_cast<void*>(state.control+0x120),slots.data(),slots.size());
        *reinterpret_cast<int32_t*>(state.control+0x28)=2;
        *reinterpret_cast<uint8_t*>(state.control+0x2c)=1;
        return true;
    } __except (GetExceptionCode()==EXCEPTION_ACCESS_VIOLATION ?
                EXCEPTION_EXECUTE_HANDLER:EXCEPTION_CONTINUE_SEARCH) { return false; }
}

const char* selectSkillsForFinal(Ptr base,Ptr save,Ptr root,const FinalChoice& preview,
                                 const std::vector<int>& points,TextFor species,TextFor skill) {
    if (!base || !pickerSignature(base)) return "unsupported skill picker build";
    PickerState state;
    if (auto error=pickerState(base,root,state)) return error;
    Ptr selection=0,current=0;
    if (!finalSelection(base,state.control,selection,current) || current!=state.child)
        return "provisional child differs from active selection";
    if (auto error=checkFinalParents(base,save,selection,preview,species)) return error;
    if (auto error=checkFinalParents(base,save,state.model+0x28,preview,species)) return error;
    U64 uid{};
    int partA=0,partB=0;
    std::string kind;
    if (!read(current+0x70,uid) || uid==preview.first || uid==preview.second || (uid && pairMember(save,uid)) ||
        !read(current+0x50,partA) || !read(current+0x54,partB) ||
        !appendName(kind,species,partA^partB) || kind!=preview.speciesHex)
        return "provisional child identity differs from preview";
    PickerChoice wanted;
    if (auto error=resolvePickerRows(state,preview,points,skill,wanted)) return error;
    if (!setPickerIndices(state,wanted,reinterpret_cast<PickerGrow>(base+0x11dc6b0),
                          reinterpret_cast<PickerRefresh>(base+0x5b93c90)))
        return "skill picker update was interrupted; stop";
    std::array<uint8_t,40> result{};
    if (!pickerChildResult(state.child,wanted,result)) return "game skill or inherited points differ; stop";
    if (!finalSelection(base,state.control,selection,current) || current!=state.child ||
        !queueFinalScreen(state,result)) return "final screen transition was interrupted; stop";
    return nullptr;
}
