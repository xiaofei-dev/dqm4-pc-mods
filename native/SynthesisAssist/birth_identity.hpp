// The only newly present UID must replace exactly the two approved parents.
bool uniqueBirth(const std::unordered_set<U64>& before,const std::unordered_set<U64>& after,
                 U64 first,U64 second,U64 newborn) {
    if (!newborn || first==second || !before.contains(first) || !before.contains(second) ||
        before.contains(newborn) || before.size()!=after.size()+1 || after.contains(first) ||
        after.contains(second) || !after.contains(newborn)) return false;
    for (U64 id:after) if (id!=newborn && !before.contains(id)) return false;
    return true;
}

enum class BirthPlacement { Invalid, Ranch, Party, Reserve };

// A consumed parent may leave a hole or cause this group to close ranks.
// Keep survivors in order and never compact a group that lost no parent.
bool birthGroup(const U64 (&before)[4],const U64 (&now)[4],U64 first,U64 second,U64 child) {
    U64 kept[4]{};
    bool removed=false,direct=true;
    for (int i=0;i<4;++i) {
        const U64 id=before[i];
        bool gone=id==first || id==second;
        if (gone) for (U64 live:now) if (live==id) gone=false;
        if (gone) removed=true;
        else kept[i]=id;
        // Only the verified child may occupy an empty or vacated slot.
        if (now[i]!=kept[i] && (kept[i] || now[i]!=child)) direct=false;
    }
    if (direct || !removed) return direct;

    // Model assignment either after compaction (-1), or before compaction
    // into a specific empty slot. This also covers two parents in one group.
    for (int fill=-1;fill<4;++fill) {
        if (fill>=0 && (!child || kept[fill])) continue;
        U64 packed[4]{};
        int count=0;
        for (int i=0;i<4;++i) {
            if (kept[i]) packed[count++]=kept[i];
            else if (fill==i) packed[count++]=child;
        }
        bool matches=true;
        for (int i=0;i<4;++i)
            if (now[i]!=packed[i] && (fill>=0 || packed[i] || now[i]!=child)) matches=false;
        if (matches) return true;
    }
    return false;
}

// Compare all eight slots with the snapshot taken before final submission.
// No UID may appear twice in either snapshot, even across team groups.
BirthPlacement birthPlacement(const Team& before,const Team& now,U64 first,U64 second,
                              bool protectTeam,U64 child) {
    if (!first || !second || first==second || child==first || child==second) return BirthPlacement::Invalid;
    auto placement=BirthPlacement::Ranch;
    for (int group=0;group<2;++group) for (int slot=0;slot<4;++slot) {
        const U64 old=before.slots[group][slot],live=now.slots[group][slot];
        const bool parent=old==first || old==second;
        if ((parent && protectTeam) || (old && old==child)) return BirthPlacement::Invalid;
        for (int prior=0;prior<group*4+slot;++prior) {
            if ((old && before.slots[prior/4][prior%4]==old) ||
                (live && now.slots[prior/4][prior%4]==live)) return BirthPlacement::Invalid;
        }
        if (child && live==child) placement=group ? BirthPlacement::Reserve : BirthPlacement::Party;
    }
    for (int group=0;group<2;++group)
        if (!birthGroup(before.slots[group],now.slots[group],first,second,child)) return BirthPlacement::Invalid;
    return placement;
}
const char* birthCompletion(BirthPlacement placement) {
    switch (placement) {
        case BirthPlacement::Party: return "birth_finished_party";
        case BirthPlacement::Reserve: return "birth_finished_reserve";
        case BirthPlacement::Ranch: return "birth_finished";
        default: return nullptr;
    }
}
