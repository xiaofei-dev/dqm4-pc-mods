// Ordinary local synthesis selection only. Include inside roster.cpp's namespace.
// The caller scopes root to the active, visible synthesis controller on the game thread.
#pragma once

struct SelectResult { const char* status; const char* detail; };

struct SelectVector {
    Ptr first=0;
    size_t count=0;
    bool load(Ptr owner, size_t stride, size_t limit) {
        Ptr v[3];
        if (!read(owner,v) || v[0]>v[1] || v[1]>v[2] || (!v[0] && v[2]) ||
            (v[1]-v[0])%stride || (v[2]-v[0])%stride || (v[2]-v[0])/stride>limit) return false;
        first=v[0]; count=(v[1]-v[0])/stride;
        return true;
    }
};

bool selectionVtable(Ptr object, Ptr expected) {
    Ptr actual;
    return object && read(object,actual) && actual==expected;
}

bool selectionParentUID(Ptr object, Ptr base, U64& uid) {
    return selectionVtable(object,base+0x98b9de8) && read(object+0x70,uid) && uid;
}

// Native preview objects use the same pair of encoded species fields as the roster.
bool selectionChild(Ptr object, Ptr base, int& species) {
    int coded[2];
    if (!selectionVtable(object,base+0x98b9de8) || !read(object+0x50,coded)) return false;
    species=coded[0]^coded[1];
    return species>=0 && species<0x26b;
}

bool selectionSpeciesEquals(TextFor kind, int id, std::string_view expected) {
    auto address=reinterpret_cast<Ptr>(enumName(kind,id));
    if (!address || expected.empty() || expected.size()>255) return false;
    char value[256];
    return copy(address,value,expected.size()+1) && !value[expected.size()] &&
           std::memcmp(value,expected.data(),expected.size())==0;
}

struct NormalMenuMethods {
    int (*cursor)(Ptr);
    void (*move)(Ptr,int);
    bool (*decide)(Ptr,bool);
    void (*count)(Ptr,int);
    void (*refresh)(Ptr,bool);
    bool (*canDecide)();
    bool (*needsWarning)(Ptr,Ptr);
    void (*decideSound)(int);
    void (*continueToSkills)(Ptr*,Ptr);
};

bool nativeMenuCanDecide() {
    const Ptr base=image();
    if (!base) return false;
    using InputContext=Ptr(*)(int);
    using GetEvent=Ptr(*)(Ptr,void*,int);
    __try {
        auto context=reinterpret_cast<InputContext>(base+0x5ba97e0)(0);
        unsigned char suspended;
        if (!context || !read(context+0x119,suspended) || suspended) return false;
        // Cancel has priority over Decide in the regular page's actual event loop.
        alignas(8) unsigned char event[24]{};
        auto result=reinterpret_cast<GetEvent>(base+0x5c04420)(context,event,1);
        return result==reinterpret_cast<Ptr>(event) && event[9]==0;
    } __except (GetExceptionCode()==EXCEPTION_ACCESS_VIOLATION ?
                EXCEPTION_EXECUTE_HANDLER : EXCEPTION_CONTINUE_SEARCH) { return false; }
}

// One call performs one observable action. The UI rebuilds its published pair on its own tick.
// No menu state field is edited, and this helper cannot commit a synthesis.
SelectResult normalSelectionWithMenu(Ptr base, Ptr root, Ptr save, U64 first, U64 second,
                                     std::string_view child, TextFor kind, bool confirmParent,
                                     bool confirmChild,const NormalMenuMethods& methods,unsigned maxPlus=0) {
    constexpr SelectResult blocked={"blocked","normal synthesis menu is not active"};
    constexpr SelectResult settling={"wait","waiting for the game to refresh its selected parents"};
    if (!base || !root || !save || !first || !second || first==second || !kind ||
        child.empty() || child.size()>255) return {"blocked","invalid synthesis selection"};
    Ptr controller,ui,ownedUi,upper,model,childList,parentList,pending;
    int controlStage,upperStage,upperFrames;
    unsigned char upperPending,mode;
    if (!read(root+0xd8,controller) || !selectionVtable(controller,base+0x99116a8) ||
        !read(controller+0x20,controlStage) || controlStage!=0 ||
        !read(root+0xe8,ui) || !ui || !read(controller+0x58,ownedUi) || ownedUi!=ui ||
        !read(ui+0xf0,upper) || !selectionVtable(upper,base+0x990f908) ||
        !read(upper+0x28,upperStage) || upperStage!=0 ||
        !read(upper+0x34,upperPending) || upperPending ||
        !read(upper+0x38,upperFrames) || upperFrames<=0 ||
        !read(upper+0x18,model) || !selectionVtable(model,base+0x9911348) ||
        !read(model+0x10,mode) || mode!=0 ||
        !read(model+0x98,parentList) || !selectionVtable(parentList,base+0x99113c0) ||
        !read(model+0xa0,childList) || !selectionVtable(childList,base+0x9911300) ||
        !read(model+0x170,pending) || pending) return blocked;

    SelectVector selected,published,choices;
    if (!selected.load(model+0x68,4,2) || !published.load(model+0xe8,16,2))
        return {"blocked","selected parent list layout unavailable"};
    const U64 ids[]={first,second};
    Ptr plannedParents[2];
    for (size_t i=0;i<2;++i) {
        plannedParents[i]=pairMember(save,ids[i]);
        U64 actualId;
        uint32_t encodedPlus[2];
        if (!selectionParentUID(plannedParents[i],base,actualId) || actualId!=ids[i] ||
            !read(plannedParents[i]+0xc0,encodedPlus) || (encodedPlus[0]^encodedPlus[1])>maxPlus)
            return {"blocked","a planned parent exceeds the approved enhancement limit"};
    }
    for (size_t i=0;i<selected.count;++i) {
        int32_t id;
        if (!read(selected.first+i*4,id) || U64(int64_t(id))!=ids[i])
            return {"blocked","the native menu has different parents selected"};
    }
    if (published.count!=selected.count) return settling;
    for (size_t i=0;i<published.count;++i) {
        Ptr object; U64 id;
        if (!read(published.first+i*16,object) || !selectionParentUID(object,base,id) ||
            id!=ids[i] || plannedParents[i]!=object)
            return {"blocked","the displayed parent identity changed"};
    }
    const bool parents=selected.count<2;
    if (!choices.load(model+(parents?0x50:0xa8),16,maxRows) || !choices.count)
        return {"wait","waiting for the native candidate list"};
    Ptr wantedParent=parents?plannedParents[selected.count]:0;
    if (parents && U64(int64_t(int32_t(ids[selected.count])))!=ids[selected.count])
        return {"blocked","requested parent cannot be represented by the native menu"};
    int match=-1;
    Ptr wanted=0;
    for (size_t i=0;i<choices.count;++i) {
        Ptr object;
        if (!read(choices.first+i*16,object) || !object) return {"blocked","invalid native candidate"};
        bool matches=false;
        if (parents) {
            U64 id;
            if (!selectionParentUID(object,base,id)) return {"blocked","unknown parent candidate layout"};
            matches=id==ids[selected.count] && object==wantedParent;
        } else {
            int species;
            if (!selectionChild(object,base,species)) return {"blocked","unknown offspring preview layout"};
            matches=selectionSpeciesEquals(kind,species,child);
        }
        if (matches) {
            if (match>=0) return {"blocked","native candidate identity is ambiguous"};
            match=int(i); wanted=object;
        }
    }
    if (match<0) return {"blocked","planned individual or offspring is absent from this list"};
    Ptr modelVt,getCursor,setCursor;
    if (!read(model,modelVt) || !read(modelVt+0x58,getCursor) || getCursor!=base+0x5b84f10 ||
        !read(modelVt+0x60,setCursor) || setCursor!=base+0x5b8f4f0) return blocked;
    Ptr notify;
    if (!read(base+0x9911300+0x40,notify) || notify!=base+0x5b8f9a0) return blocked;
    __try {
        const int cursor=methods.cursor(model);
        if (cursor!=match) {
            methods.move(model,match);
            return {"moved",parents?"parent cursor moved":"offspring cursor moved"};
        }
        if (!parents) {
            Ptr current,publishedChild;
            if (!read(model+0xc0,current) || current!=wanted ||
                !read(model+0x100,publishedChild) || publishedChild!=wanted)
                return {"wait","waiting for the native offspring preview"};
            if (!confirmChild)
                return {"ready_to_confirm","both individuals and the displayed offspring match the plan"};
            if (!methods.canDecide()) return {"blocked","native input is suspended or cancel is active"};
            unsigned char hasWarning;
            Ptr warning;
            if (!read(upper+0x80,hasWarning) || hasWarning>1) return blocked;
            if (hasWarning) {
                if (!read(upper+0x78,warning) || !warning) return blocked;
                if (methods.needsWarning(warning,model+0xe8))
                    return {"child_prompt","press Decide in the game to review its special offspring warning"};
            }
            // Same page-local continuation registered by the natural Decide path at
            // RVA 05b555aa. This only queues the normal next menu; the native
            // controller owns the next tick, warnings, skill page and final confirmation.
            methods.decideSound(8);
            methods.continueToSkills(&upper,0);
            return {"child_submitted","offspring confirmed for the next native synthesis page"};
        }
        if (!confirmParent) return {"parent_ready","native parent cursor matches the planned individual"};
        if (!methods.canDecide()) return {"blocked","native input is suspended or cancel is active"};
        // The regular confirm route calls select(true), notifies the child list of the
        // new parent count, and redraws. Each call above has already checked the exact UID.
        const bool accepted=methods.decide(model,true);
        if (!accepted) return {"blocked","the native menu rejected the parent"};
        SelectVector next;
        if (!next.load(model+0x68,4,2) || next.count!=selected.count+1)
            return {"parent_prompt","the native parent selection needs the player's confirmation"};
        int32_t added;
        if (!read(next.first+(next.count-1)*4,added) || U64(int64_t(added))!=ids[selected.count])
            return {"blocked","native parent selection changed unexpectedly"};
        methods.count(childList,int(next.count));
        methods.refresh(model,true);
        return {"parent_selected",selected.count?"second parent selected":"first parent selected"};
    } __except (GetExceptionCode()==EXCEPTION_ACCESS_VIOLATION ?
                EXCEPTION_EXECUTE_HANDLER : EXCEPTION_CONTINUE_SEARCH) {
        return {"blocked","the native selection page became unavailable"};
    }
}

SelectResult normalSelectionStep(Ptr base, Ptr root, Ptr save, U64 first, U64 second,
                                 std::string_view child, TextFor kind, bool confirmParent,
                                 bool confirmChild=false,unsigned maxPlus=0) {
    NormalMenuMethods methods{
        reinterpret_cast<decltype(NormalMenuMethods::cursor)>(base+0x5b84f10),
        reinterpret_cast<decltype(NormalMenuMethods::move)>(base+0x5b8f4f0),
        reinterpret_cast<decltype(NormalMenuMethods::decide)>(base+0x5b8db80),
        reinterpret_cast<decltype(NormalMenuMethods::count)>(base+0x5b8f9a0),
        reinterpret_cast<decltype(NormalMenuMethods::refresh)>(base+0x5b932f0),
        nativeMenuCanDecide,
        reinterpret_cast<decltype(NormalMenuMethods::needsWarning)>(base+0x5b57ff0),
        reinterpret_cast<decltype(NormalMenuMethods::decideSound)>(base+0x5ebfca0),
        reinterpret_cast<decltype(NormalMenuMethods::continueToSkills)>(base+0x5b56a90)};
    return normalSelectionWithMenu(base,root,save,first,second,child,kind,confirmParent,confirmChild,methods,maxPlus);
}
