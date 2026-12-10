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

// Compare all eight slots with the snapshot taken *before* final submission.
// An automatic assignment must fill one previously empty slot. Do not accept
// a swap, an unrelated addition, or the same child in two slots. An approved
// team parent can leave its own slot only if team protection was opted out.
BirthPlacement birthPlacement(const Team& before,const Team& now,U64 first,U64 second,
                              bool protectTeam,U64 child) {
    if (!first || !second || first==second || child==first || child==second) return BirthPlacement::Invalid;
    auto placement=BirthPlacement::Ranch;
    for (int group=0;group<2;++group) for (int slot=0;slot<4;++slot) {
        const U64 old=before.slots[group][slot],live=now.slots[group][slot];
        const bool parent=old==first || old==second;
        if ((parent && protectTeam) || (old && old==child)) return BirthPlacement::Invalid;
        if (old==live || (parent && !live)) continue;
        if (old || !child || live!=child || placement!=BirthPlacement::Ranch) return BirthPlacement::Invalid;
        placement=group ? BirthPlacement::Reserve : BirthPlacement::Party;
    }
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
