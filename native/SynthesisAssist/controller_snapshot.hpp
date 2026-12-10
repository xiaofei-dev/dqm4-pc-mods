// Local synthesis UI state. This reader only observes the game's published
// parents, displayed child and checked skills. A cursor is not a selection.
struct CurrentSelection {
    int phase=-1;
    bool ready=false;
    const char* waitReason=nullptr;
    std::vector<U64> parents;
    std::string child;
    std::vector<std::pair<std::string,int>> skills;
};

bool publishedParents(Ptr base,Ptr selection,CurrentSelection& out) {
    SelectVector v;
    if (!v.load(selection,16,2)) return false;
    for (size_t i=0;i<v.count;++i) {
        Ptr object{};
        U64 id{};
        if (!read(v.first+i*16,object) || !selectionParentUID(object,base,id) ||
            (!out.parents.empty() && out.parents.front()==id)) return false;
        out.parents.push_back(id);
    }
    return true;
}
bool publishedChild(Ptr base,Ptr object,TextFor kind,TextFor skill,CurrentSelection& out,bool final) {
    int species=-1;
    if (!selectionChild(object,base,species) || !appendName(out.child,kind,species)) return false;
    if (!final) return true;
    std::unordered_set<int> seen;
    for (int i=0;i<3;++i) {
        unsigned char slot[12];
        if (!copy(object+0x98+i*12,slot,sizeof(slot)) || slot[8]>1) return false;
        if (!slot[8]) continue;
        const int id=field<int>(slot,0),points=field<int>(slot,4);
        std::string name;
        if (points<0 || !seen.insert(id).second || !appendName(name,skill,id)) return false;
        out.skills.emplace_back(std::move(name),points);
    }
    return !out.skills.empty();
}
using SelectionGetter=bool(*)(Ptr,Ptr,Ptr&,Ptr&);
const char* currentSelection(Ptr base,Ptr root,TextFor kind,TextFor skill,CurrentSelection& out,
                             SelectionGetter activePair=finalSelection) {
    Ptr control{},gate{};
    int outer=-1,ticks=0;
    if (!read(root+0xd8,control) || !finalField(control,base+0x99116a8) ||
        !read(control+8,outer) || !read(control+0x20,out.phase) || out.phase<0 || out.phase>11 ||
        !read(control+0x30,ticks)) return "unrecognized room controller";
    if (outer || !finalField(control+0x14,uint8_t{}) || !finalField(control+0x2c,uint8_t{}) || ticks<1) {
        if (out.phase==2) out.waitReason="等待最终确认页完成切换";
        return nullptr;
    }
    if (out.phase!=2 && (!finalField(control+0x320,uint8_t{}) ||
        !read(control+0xb8,gate) || !finalField(gate,base+0x9944e60) ||
        !finalField(gate+0x68,Ptr{}) || !finalField(gate+0xa8,Ptr{}))) return nullptr;
    if (out.phase==0) {
        Ptr view{},upper{},model{},child{};
        if (!read(root+0xe8,view) || !finalField(control+0x58,view) ||
            !read(view+0xf0,upper) || !finalField(upper,base+0x990f908) ||
            !finalField(upper+0x28,0) || !finalField(upper+0x34,uint8_t{}) ||
            !read(upper+0x18,model) || !finalField(model,base+0x9911348) ||
            !finalField(model+0x10,uint8_t{}) || !finalField(model+0x170,Ptr{})) return nullptr;
        if (!publishedParents(base,model+0xe8,out)) return "invalid displayed parents";
        if (!read(model+0x100,child)) return "unavailable displayed child";
        if (child && out.parents.size()==2 && !publishedChild(base,child,kind,skill,out,false))
            return "invalid displayed child";
    } else if (out.phase==1) {
        PickerState state;
        if (pickerState(base,root,state)) return nullptr;
        if (!publishedParents(base,state.model+0x28,out) || out.parents.size()!=2 ||
            !publishedChild(base,state.child,kind,skill,out,false)) return "invalid active skill picker choices";
        PickerArray indices;
        SkillVector rows{};
        if (!read(state.list+0x28,indices) || indices.count<0 || indices.count>3 ||
            indices.capacity<indices.count || indices.capacity>512 || (indices.count && !indices.data) ||
            !read(state.model+0x58,rows) || !rows.first || rows.first>=rows.last || rows.last>rows.end ||
            rows.last-rows.first>512*sizeof(InheritedSkill) || (rows.last-rows.first)%sizeof(InheritedSkill))
            return "invalid checked skill list";
        std::unordered_set<int> seen;
        for (int i=0;i<indices.count;++i) {
            int j=-1;
            InheritedSkill option{};
            std::string name;
            if (!read(indices.data+4*i,j) || j<0 || size_t(j)>=(rows.last-rows.first)/sizeof(option) ||
                !read(rows.first+sizeof(option)*j,option) || option.points<0 || !seen.insert(option.id).second ||
                !appendName(name,skill,option.id)) return "unreadable checked skill";
            out.skills.emplace_back(std::move(name),option.points);
        }
    } else if (out.phase==2) {
        Ptr selection{},child{};
        bool waiting=false;
        if (const char* reason=finalReadiness(base,root,control,&waiting)) {
            if (!waiting) return reason;
            out.waitReason=reason;
            return nullptr;
        }
        if (!activePair(base,control,selection,child) || !publishedParents(base,selection,out) ||
            out.parents.size()!=2 || !publishedChild(base,child,kind,skill,out,true)) return "invalid final synthesis preview";
    } else return nullptr;
    out.ready=true;
    return nullptr;
}
std::string selectionWire(const CurrentSelection& out) {
    std::string wire="CURRENT1\t";
    num(wire,out.phase);wire+=out.ready?"\t1\n":"\t0\n";
    if (out.waitReason) {wire+="W\t";wire+=out.waitReason;wire+='\n';}
    for (auto id:out.parents) {wire+="P\t";num(wire,id,16);wire+='\n';}
    if (!out.child.empty()) {wire+="C\t";wire+=out.child;wire+='\n';}
    for (const auto& entry:out.skills) {
        wire+="S\t";wire+=entry.first;wire+='\t';num(wire,entry.second);wire+='\n';
    }
    return wire;
}
