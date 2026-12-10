// Public UE4SS object-registry APIs used by the room controller.
namespace RC::Unreal {
__declspec(dllimport) bool IsInGameThread();
class UObjectBase { public: __declspec(dllimport) int GetInternalIndex(); };
class UObject : public UObjectBase {
public: __declspec(dllimport) std::wstring GetFullName(UObject* outer=nullptr) const;
};
struct FUObjectItem {
    __declspec(dllimport) UObject* GetUObject() const;
    __declspec(dllimport) bool IsPendingKill() const;
    __declspec(dllimport) bool IsUnreachable() const;
};
struct FUObjectArray {
    static __declspec(dllimport) FUObjectItem* IndexToObject(int index);
    static __declspec(dllimport) int GetNumElements();
};
namespace UObjectGlobals {
__declspec(dllimport) void FindAllOf(const wchar_t*,std::vector<UObject*>&);
}
}

namespace {
// The request identifies an already-visible room by its full UObject name.
// Only the registry's live instance of this one game class can be used.
Ptr resolveMatingRoot(Ptr base,std::string_view name,const char*& error) {
    using namespace RC::Unreal;
    if (!IsInGameThread()) {error="mating UI must run on the game thread"; return 0;}
    if (name.empty() || name.size()>2048 || name.find('\0')!=name.npos) {error="invalid mating room name"; return 0;}
    std::wstring full(name.size(),L'\0');
    int n=MultiByteToWideChar(CP_UTF8,MB_ERR_INVALID_CHARS,name.data(),int(name.size()),full.data(),int(full.size()));
    if (!n) {error="invalid mating room name";return 0;}
    full.resize(n);
    static int index=-1;
    static UObject* cached=nullptr;
    auto matches=[&](UObject* object) {
        if (!object) return false;
        const Ptr address=reinterpret_cast<Ptr>(object);
        Ptr vt=0,init=0;
        uint32_t flags{};
        if (!read(address,vt) || !read(vt+0x4e0,init) || init!=base+0x5b88630 ||
            !read(address+8,flags) || (flags&0x30u)) return false;
        return object->GetFullName()==full;
    };
    auto live=[](int i)->UObject* {
        if (i<0 || i>=FUObjectArray::GetNumElements()) return nullptr;
        const auto* entry=FUObjectArray::IndexToObject(i);
        return entry && !entry->IsPendingKill() && !entry->IsUnreachable()?entry->GetUObject():nullptr;
    };
    if (cached && live(index)==cached && matches(cached)) return reinterpret_cast<Ptr>(cached);
    std::vector<UObject*> candidates;
    UObjectGlobals::FindAllOf(L"UIMonsterMating",candidates);
    cached=nullptr; index=-1;
    for (auto* room:candidates) {
        if (!room) continue;
        const int i=room->GetInternalIndex();
        if (live(i)!=room || !matches(room)) continue;
        if (cached) {cached=nullptr; index=-1; error="ambiguous live mating rooms"; return 0;}
        cached=room; index=i;
    }
    if (!cached) error="visible mating room no longer registered";
    return reinterpret_cast<Ptr>(cached);
}
#if defined(SYNTHESIS_UI_ACTIONS)
// The cinematic runs under a separate UObject from the ordinary mating menu.
// Resolve only this specific class. Weak indices guard cached entries across
// level changes, and registry searches run only during an outstanding birth.
std::vector<Ptr> directionCandidates() {
    using namespace RC::Unreal;
    static std::vector<std::pair<int,UObject*>> candidates;
    static ULONGLONG nextSearch{};
    if (GetTickCount64()>=nextSearch) {
        std::vector<UObject*> all;
        UObjectGlobals::FindAllOf(L"MatingDirectionRoot",all);
        candidates.clear();
        for (auto* object:all) if (object) candidates.emplace_back(object->GetInternalIndex(),object);
        nextSearch=GetTickCount64()+500;
    }
    std::vector<Ptr> active;
    for (const auto& [index,object]:candidates) {
        if (index<0 || index>=FUObjectArray::GetNumElements()) continue;
        const auto* item=FUObjectArray::IndexToObject(index);
        if (!item || item->IsPendingKill() || item->IsUnreachable() || item->GetUObject()!=object) continue;
        const auto ptr=reinterpret_cast<Ptr>(object);
        uint32_t flags{};
        if (read(ptr+8,flags) && !(flags&0x30u)) active.push_back(ptr);
    }
    return active;
}
#endif
}
