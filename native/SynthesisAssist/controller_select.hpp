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

struct ParentSelection { Ptr model; int32_t uid; };
static_assert(offsetof(ParentSelection,uid)==8 && sizeof(ParentSelection)==16);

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
    int (*parentCursor)(Ptr);
    bool (*parentSelectable)(Ptr);
    bool (*parentFavorite)(Ptr);
    void (*acceptParent)(const ParentSelection*);
};

// The Yes handler for the favorite prompt queues a capture of {model, UID}.
// Its invoke thunk and the normal no-warning path (05b8dfa3) both call
// 05b80f60. Never dispatch a generic dialog, change the favorite flag, or
// issue a button press that could land on another screen.
bool supportedParentContinuation(Ptr base) {
    constexpr unsigned char thunk[]={0x48,0x83,0xc1,0x08,0xe9,0xc7,0xdb,0xff,0xff};
    constexpr unsigned char entry[]={0x40,0x53,0x48,0x83,0xec,0x20,0x48,0x8b,0x01,0x48,0x8b,0xd9,0x48,0x8b,0x88,0x98};
    unsigned char bytes[sizeof(entry)];
    const Ptr table=base+0x99113c0;
    return finalField(table+0x10,base+0x5b850f0) && finalField(table+0x20,base+0x5b85e00) &&
        finalField(table+0x28,base+0x5b85eb0) && finalField(table+0x38,base+0x5b85fb0) &&
        finalField(table+0x68,base+0x5b8fef0) && finalField(table+0x70,base+0x5b8e1e0) &&
        finalField(base+0x99121f0+0x10,base+0x5b83390) &&
        copy(base+0x5b83390,bytes,sizeof(thunk)) && !std::memcmp(bytes,thunk,sizeof(thunk)) &&
        copy(base+0x5b80f60,bytes,sizeof(entry)) && !std::memcmp(bytes,entry,sizeof(entry));
}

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
SelectResult normalSelectionWithMenu(Ptr base, Ptr root, Ptr save, const FinalChoice& choice,
                                     std::string_view child, TextFor kind, bool confirmParent,
                                     bool confirmChild,const NormalMenuMethods& methods) {
    constexpr SelectResult blocked={"blocked","normal synthesis menu is not active"};
    constexpr SelectResult settling={"wait","waiting for the game to refresh its selected parents"};
    if (!base || !root || !save || !kind ||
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
    const U64 ids[]={choice.first,choice.second};
    Ptr plannedParents[2]{};
    if (auto error=checkPlannedParents(base,save,choice,plannedParents,kind)) return {"blocked",error};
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
        const bool favorite=(choice.favoriteMask & (1u<<selected.count))!=0;
        if (favorite) {
            // Native Decide checks +20 (eligible) before +28 (favorite). Both
            // query the same cursor in a 0x4c-byte row built from the roster.
            // Reject a stale cursor, a disabled row or a different warning.
            SelectVector rows;
            if (!methods.acceptParent || !rows.load(parentList+0x18,0x4c,maxRows) ||
                size_t(match)>=rows.count || methods.parentCursor(parentList)!=match ||
                !methods.parentSelectable(parentList) || !methods.parentFavorite(parentList) ||
                !finalField(wantedParent+0xc8,uint8_t{1}) || !finalField(model+0x170,Ptr{}))
                return {"blocked","favorite parent approval no longer matches this menu"};
            const ParentSelection selection{model,int32_t(ids[selected.count])};
            methods.decideSound(8);
            methods.acceptParent(&selection);
        } else if (!methods.decide(model,true)) return {"blocked","the native menu rejected the parent"};
        SelectVector next;
        if (!next.load(model+0x68,4,2) || next.count!=selected.count+1) {
            if (favorite) return {"blocked","favorite parent selection was not confirmed"};
            return {"parent_prompt","the native parent selection needs the player's confirmation"};
        }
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

SelectResult normalSelectionStep(Ptr base, Ptr root, Ptr save, const FinalChoice& choice,
                                 std::string_view child, TextFor kind, bool confirmParent,
                                 bool confirmChild=false) {
    NormalMenuMethods methods{
        reinterpret_cast<decltype(NormalMenuMethods::cursor)>(base+0x5b84f10),
        reinterpret_cast<decltype(NormalMenuMethods::move)>(base+0x5b8f4f0),
        reinterpret_cast<decltype(NormalMenuMethods::decide)>(base+0x5b8db80),
        reinterpret_cast<decltype(NormalMenuMethods::count)>(base+0x5b8f9a0),
        reinterpret_cast<decltype(NormalMenuMethods::refresh)>(base+0x5b932f0),
        nativeMenuCanDecide,
        reinterpret_cast<decltype(NormalMenuMethods::needsWarning)>(base+0x5b57ff0),
        reinterpret_cast<decltype(NormalMenuMethods::decideSound)>(base+0x5ebfca0),
        reinterpret_cast<decltype(NormalMenuMethods::continueToSkills)>(base+0x5b56a90),
        reinterpret_cast<decltype(NormalMenuMethods::parentCursor)>(base+0x5b850f0),
        reinterpret_cast<decltype(NormalMenuMethods::parentSelectable)>(base+0x5b85e00),
        reinterpret_cast<decltype(NormalMenuMethods::parentFavorite)>(base+0x5b85eb0),
        choice.favoriteMask && supportedParentContinuation(base)
            ? reinterpret_cast<decltype(NormalMenuMethods::acceptParent)>(base+0x5b80f60) : nullptr};
    return normalSelectionWithMenu(base,root,save,choice,child,kind,confirmParent,confirmChild,methods);
}
