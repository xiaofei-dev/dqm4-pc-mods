// Runs on the game thread, only after a confirmed, submitted local pair.
#pragma once

struct PostBirthResult { const char* stage; const char* detail; Ptr direction{}; };
struct BirthSubject { Ptr direction{},child{}; U64 uid{}; int phase{},previous{},ticks{}; };

using BirthSkipTick=void(*)(Ptr,const float*);

// The skip widget publishes one accepted input to its owning direction. In
// phase 2 the direction consumes it by starting the native fade and queuing
// its two completion delegates. Polling the widget before submitting also
// leaves a concurrent, manually requested skip to the normal game tick.
PostBirthResult skipBirthCinematic(Ptr base,const BirthSubject& b,bool& issued,BirthSkipTick tick) {
    const PostBirthResult wait{"wait","waiting for native birth presentation"};
    const Ptr dir=b.direction;
    Ptr ui{},model{};
    int frames{},mode{},inputFrames{};
    if (issued || !tick || b.phase!=2 || b.ticks<1 || !finalField(dir+0x198,2) ||
        !finalField(dir+0x1a4,uint8_t{}) || !finalField(dir+0x248,uint8_t{}) || !finalField(dir+0x249,uint8_t{}) ||
        !finalField(dir+0x50,0) || !finalField(dir+0x5c,uint8_t{}) || !read(dir+0x60,frames) || frames<1 ||
        !finalField(dir+0x488,Ptr{}) || !finalField(dir+0x4c8,Ptr{})) return wait;
    if (!read(dir+0x48,ui) || !ui || !read(ui+0x100,model) || !model ||
        !finalField(model,base+0x992ab00) || !finalField(model+0x30,ui) ||
        !read(model+8,mode) || (mode!=1 && mode!=2) || !read(model+0x18,inputFrames) || inputFrames<1 ||
        !finalField(ui+0x110,uint8_t{}) || !finalField(ui+0x111,uint8_t{})) return wait;
    issued=true;
    __try {
        // Mirror only the successful input result and its latch (05CD5850).
        // Consume them on the same game-thread call so a later widget update
        // cannot drop the event. The original tick owns fade, audio and cleanup.
        *reinterpret_cast<uint8_t*>(ui+0x111)=1;
        *reinterpret_cast<uint8_t*>(ui+0x110)=1;
        const float elapsed=0.0f;
        tick(dir,&elapsed);
    } __except(EXCEPTION_EXECUTE_HANDLER) { return {"stopped","合成演出跳过结果未知，后续配对已停止"}; }
    if (!finalField(dir+0x50,2) || !finalField(dir+0x54,0) || !finalField(dir+0x5c,uint8_t{}))
        return {"stopped","未能核对游戏的跳过结果，后续配对已停止"};
    return {"cinematic_skipped","游戏已接受本对合成演出的跳过请求",dir};
}

bool birthParents(Ptr base,Ptr direction,const FinalChoice& choice) {
    Ptr span[3]{};
    if (!choice.first || !choice.second || choice.first==choice.second ||
        !read(direction+0x220,span) || !span[0] || span[1]<span[0] ||
        span[1]-span[0]!=32 || span[2]<span[1]) return false;
    U64 ids[2]{};
    for (unsigned i=0;i<2;++i) {
        Ptr entity{};
        if (!read(span[0]+16*i,entity) || !finalField(entity,base+0x98b9de8) ||
            !read(entity+0x70,ids[i])) return false;
    }
    return (ids[0]==choice.first && ids[1]==choice.second) || (ids[1]==choice.first && ids[0]==choice.second);
}

bool birthSubject(Ptr base,Ptr direction,Ptr type,Ptr pendingChild,Ptr pendingControl,U64 expectedUid,
                  const FinalChoice& choice,TextFor kind,TextFor skill,BirthSubject& found) {
    Ptr entity{},control{};
    if (!type || !finalField(direction+0x10,type) || !read(direction+0x210,entity) || !entity ||
        !read(direction+0x218,control) || !control || !birthParents(base,direction,choice)) return false;
    U64 uid{};
    if (checkFinalChild(base,entity,kind,skill,choice,uid)) return false;
    const bool retained=entity==pendingChild && pendingControl && control==pendingControl;
    if (expectedUid && uid) {
        if (uid!=expectedUid) return false;
    } else if (!retained) return false;
    found.direction=direction; found.child=entity; found.uid=expectedUid ? expectedUid : uid;
    return read(direction+0x198,found.phase) && read(direction+0x19c,found.previous) &&
           read(direction+0x1a8,found.ticks) && found.ticks>=0 && found.phase>=0 && found.phase<=8;
}

// Original name window is born in state 2. Opening the keyboard changes it
// to 0. A submitted manual name sets the result flag. Neither is taken over.
bool defaultNameReady(Ptr base,Ptr direction) {
    Ptr name{};
    return read(direction+0x238,name) && finalField(name,base+0x977a258) &&
        finalField(name+0xc0,2) && finalField(name+0xcc,uint8_t{}) && finalField(name+0x188,uint8_t{});
}

struct BirthText { Ptr data; int count,capacity; };
using BirthData=Ptr(*)(Ptr);
using BirthName=BirthText*(*)(Ptr,BirthText*,U64);
using BirthApplyName=void(*)(Ptr,const BirthText*);
using BirthNotify=void(*)(Ptr);

// The native name-complete handler clears the name window and queues phase 5.
// The normal tick consumes its queued state before another phase handler runs
// (RVA 5a9742f). When called between ticks we must do that same handoff here.
// Phase 5 queues phase 6 if the newborn already belongs to either team
// (RVA 5a9703e) or if no placement UI is needed. It never edits team slots.
bool finishRanch(Ptr direction,bool afterName) {
    if (afterName) {
        if (!finalField(direction+0x198,3) || !finalField(direction+0x238,Ptr{}) ||
            !finalField(direction+0x1a0,5) || !finalField(direction+0x1a4,uint8_t{1})) return false;
    } else if (!finalField(direction+0x198,5) || !finalField(direction+0x1a8,0) ||
               !finalField(direction+0x1a4,uint8_t{})) return false;
    __try {
        // Exact end-of-tick values after native phase 5 took its ranch branch.
        *reinterpret_cast<int*>(direction+0x19c)=5;
        *reinterpret_cast<int*>(direction+0x1a0)=6;
        *reinterpret_cast<uint8_t*>(direction+0x1a4)=0;
        *reinterpret_cast<U64*>(direction+0x1a8)=0;
        *reinterpret_cast<int*>(direction+0x198)=6;
        return true;
    } __except(EXCEPTION_EXECUTE_HANDLER) { return false; }
}

bool finishDefaultName(const BirthSubject& b,BirthData data,BirthName localized,BirthApplyName apply,
                       BirthNotify release,BirthNotify finish) {
    __try {
        BirthText text{};
        Ptr species=data(b.child);
        if (!species || localized(species,&text,0)!=&text) return false;
        const bool valid=text.data && text.count>1 && text.count<=256 && text.capacity>=text.count &&
                         finalField(text.data+(text.count-1)*sizeof(wchar_t),wchar_t{});
        if (valid) apply(b.child,&text);
        if (text.data) release(text.data);
        if (!valid) return false;
        finish(b.direction);
        return finishRanch(b.direction,true);
    } __except(EXCEPTION_EXECUTE_HANDLER) { return false; }
}

bool birthFadeReady(Ptr base) {
    using Global=Ptr(*)();
    __try {
        Ptr ui=reinterpret_cast<Global>(base+0x5bac920)();
        if (!ui) return false;
        Ptr fader=reinterpret_cast<BirthData>(base+0x5ba8840)(ui);
        return fader && reinterpret_cast<bool(*)(Ptr)>(base+0x5cc4f20)(fader);
    } __except(EXCEPTION_EXECUTE_HANDLER) { return false; }
}

bool continueChoice(Ptr base,Ptr dialog,Ptr direction,bool more,int& index) {
    int mode=-1,yes=-1;
    if (!dialog || !finalField(dialog+0x120,base+0x5a791a0) ||
        !finalField(dialog+0x130,base+0x91ec670) || !finalField(dialog+0x138,direction) ||
        !finalField(dialog+0x148,Ptr{}) || !finalField(dialog+0x108,3) ||
        !finalField(dialog+0x114,uint8_t{}) || !finalField(dialog+0x164,2) ||
        !finalField(dialog+0x1d8,uint8_t{1}) || !finalField(dialog+0x1d0,Ptr{}) ||
        !read(dialog+0x160,mode) || mode<0 || mode>2) return false;
    // The dialog's closing tick dispatches 0 for the affirmative choice. For
    // modes 0/1 it compares against +158; for mode 2 it compares against zero.
    if (mode==2) yes=0;
    else if (!read(dialog+0x158,yes) || (yes!=0 && yes!=1)) return false;
    index=more ? yes : 1-yes;
    return true;
}

// Queue the active dialog's normal selection/close animation. Its own stage 6
// later calls the scoped birth delegate and disposes of it exactly once.
bool sendContinueChoice(Ptr base,Ptr dialog,Ptr direction,bool more) {
    int index=-1;
    if (!continueChoice(base,dialog,direction,more,index)) return false;
    __try {
        *reinterpret_cast<int*>(dialog+0x154)=index;
        *reinterpret_cast<int*>(dialog+0x110)=4;
        *reinterpret_cast<uint8_t*>(dialog+0x114)=1;
        return true;
    } __except(EXCEPTION_EXECUTE_HANDLER) { return false; }
}

bool supportedBirthCode(Ptr base) {
    // In addition to image()'s version check, check the actual name/ranch and
    // modal completion instructions used by this helper.
    struct Signature { Ptr rva; const char* code; size_t n; };
    const Signature signatures[]{
        {0x5a87715,"\x48\x8b\x9f\x10\x02\x00\x00\x48\x8b\xcb",10},
        {0x5a970fd,"\xc7\x45\x40\x06\x00\x00\x00\xc6\x45\x44\x01",11},
        {0x5a9742f,"\x38\x9e\xa4\x01\x00\x00\x74\x27",8},
        {0x5cd7185,"\x48\x63\x87\x50\x01\x00\x00\x89\x87\x54\x01\x00",12},
        {0x5cd71eb,"\xc7\x44\x24\x40\x04\x00\x00\x00\xc6\x44\x24\x44",12},
        {0x5a791a0,"\x83\x3a\x00\x48\x8b\x01\x75\x08",8},
        {0x5a96fca,"\x48\x8b\xce\xe8\x0e\x15\x00\x00",8},
        {0x5a985fe,"\x44\x38\xb0\x11\x01\x00\x00\x0f\x84",9},
        {0x5cd584c,"\x48\x8b\x4f\x30\x88\x81\x11\x01\x00\x00",10},
        {0x5cd585a,"\x48\x8b\x47\x30\xc6\x80\x10\x01\x00\x00\x01",11},
        {0x5a98742,"\xc7\x44\x24\x20\x02\x00\x00\x00\xc6\x44\x24\x24",12}
    };
    unsigned char actual[12]{};
    for (auto& s:signatures)
        if (!copy(base+s.rva,actual,s.n) || std::memcmp(actual,s.code,s.n)) return false;
    return true;
}

PostBirthResult handleBirth(Ptr base,Ptr save,const std::vector<Ptr>& directions,Ptr pendingChild,U64 expectedUid,
                            const FinalChoice& choice,TextFor kind,TextFor skill,bool more,Ptr pendingControl,bool& skipIssued,
                            BirthPlacement placement) {
    Ptr type{},dialog{};
    if (!base || !save || !read(base+0xb001130,type) || !type ||
        !read(base+0xaffa640,dialog)) return {"wait","birth UI unavailable"};
    BirthSubject match{};
    for (Ptr direction:directions) {
        BirthSubject one{};
        if (!birthSubject(base,direction,type,pendingChild,pendingControl,expectedUid,choice,kind,skill,one)) continue;
        if (match.direction && match.direction!=direction) return {"stopped","two matching birth screens"};
        match=one;
    }
    if (!match.direction) return {"wait","waiting for the confirmed parents and their newborn"};
    if (!supportedBirthCode(base)) return {"stopped","unsupported native birth implementation"};
    const Ptr dir=match.direction;
    if (!finalField(dir+0x248,uint8_t{}) || !finalField(dir+0x249,uint8_t{}))
        return {"need_player","special birth presentation"};
    if (placement==BirthPlacement::Invalid) return {"stopped","unexpected team change during birth"};
    const bool onTeam=placement!=BirthPlacement::Ranch;
    if (match.phase==2)
        return skipBirthCinematic(base,match,skipIssued,reinterpret_cast<BirthSkipTick>(base+0x5a984e0));
    if (match.phase==3 && match.ticks>0 && finalField(dir+0x1a4,uint8_t{})) {
        if (!defaultNameReady(base,dir)) return {"wait","native name entry is in progress"};
        if (!dialog || !finalField(dialog+0x108,0) || !finalField(dialog+0x114,uint8_t{}) || !birthFadeReady(base))
            return {"wait","native name presentation is still opening"};
        if (!finishDefaultName(match,reinterpret_cast<BirthData>(base+0x5671a10),
            reinterpret_cast<BirthName>(base+0x57fcc00),reinterpret_cast<BirthApplyName>(base+0x567cfb0),
            reinterpret_cast<BirthNotify>(base+0x1267f70),reinterpret_cast<BirthNotify>(base+0x5a824e0)))
            return {"stopped","default-name handoff could not be verified"};
        if (onTeam) return {"named_team","default species name accepted; newborn filled an empty team slot"};
        return {"named_ranch","default species name accepted; newborn stays at ranch"};
    }
    if (match.phase==5) {
        if (!match.ticks && finalField(dir+0x1a4,uint8_t{})) {
            if (!finishRanch(dir,false)) return {"stopped","ranch handoff could not be verified"};
            if (onTeam) return {"named_team","newborn filled an empty team slot"};
            return {"named_ranch","newborn stays at ranch"};
        }
        return {"need_player","native party placement already open"};
    }
    if (match.phase==6 && match.ticks>0 && dialog) {
        if (finalField(dialog+0x108,0) && finalField(dialog+0x114,uint8_t{}) &&
            finalField(dir+0x24a,uint8_t{1})) {
            if (!finalField(dir+0x241,static_cast<uint8_t>(more))) return {"stopped","different continuation choice"};
            return {"birth_finished","native continuation choice applied",dir};
        }
        int index=-1;
        if (continueChoice(base,dialog,dir,more,index)) {
            if (!sendContinueChoice(base,dialog,dir,more)) return {"stopped","continuation handoff failed"};
            return {"choice_sent","native continuation dialog is closing",dir};
        }
    }
    return {"wait","waiting for native birth presentation"};
}
