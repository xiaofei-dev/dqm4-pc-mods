#define NOMINMAX
#define WIN32_LEAN_AND_MEAN
#include <windows.h>
#include <array>
#include <cstring>
#include <memory>
#include <string>
#include <vector>
#include <LuaMadeSimple/LuaMadeSimple.hpp>

namespace {
using Bytes = const unsigned char*;
struct GameString {
    const wchar_t* data;
    int size;
    int capacity;
};
enum class Result { unavailable, collected, available };
struct ChestState {
    Result state = Result::unavailable;
    int rewardChoice = -1;
    int rolledChoice = -1;
};

constexpr ChestState randomState(bool recorded, bool taken, bool hasSymbol, int choice, int amount) {
    if (!recorded) return {Result::available};
    if (taken) return {Result::collected};
    if (choice < 0 || choice >= 10) return {Result::available};
    // The save getter requires a present roll. Spawning a mimic uses that
    // same index through a monster spawner and does not require item quantity.
    return {Result::available, hasSymbol && amount > 0 ? choice : -1, choice};
}
static_assert(randomState(true, false, true, 0, 1).rewardChoice == 0);
static_assert(randomState(false, false, true, 0, 1).rolledChoice == -1);
static_assert(randomState(true, true, true, 2, 1).rolledChoice == -1);
static_assert(randomState(true, false, false, 2, 1).rewardChoice == -1);
static_assert(randomState(true, false, true, 10, 1).rolledChoice == -1);
static_assert(randomState(true, false, true, 2, 0).rewardChoice == -1);
static_assert(randomState(true, false, false, 0, 0).rolledChoice == 0);

Bytes supportedImage() {
    auto module = GetModuleHandleW(L"DragonQuestMonsters4-Win64-Shipping.exe");
    if (!module || module != GetModuleHandleW(nullptr)) return nullptr;
    auto base = reinterpret_cast<Bytes>(module);
    auto dos = reinterpret_cast<const IMAGE_DOS_HEADER*>(base);
    auto nt = reinterpret_cast<const IMAGE_NT_HEADERS64*>(base + dos->e_lfanew);
    if (nt->Signature != IMAGE_NT_SIGNATURE || nt->FileHeader.TimeDateStamp != 0x6aec8094 ||
        nt->OptionalHeader.SizeOfImage != 0x25b6b000) return nullptr;
    // Exact compiled build + both functions and the singleton instruction.
    constexpr unsigned char fixed[] = {0x48,0x89,0x5c,0x24,0x08,0x48,0x89,0x6c,0x24,0x18,0x48,0x89,0x74,0x24,0x20};
    constexpr unsigned char random[] = {0x40,0x53,0x56,0x57,0x41,0x56,0x48,0x83,0xec,0x68,0x48,0x8b,0x05,0x0f,0x7f,0x3f,0x05};
    constexpr unsigned char instance[] = {0x48,0x8b,0x05,0x21,0xdd,0x44,0x05,0xc3};
    if (std::memcmp(base + 0x5886f40, fixed, sizeof(fixed)) ||
        std::memcmp(base + 0x58990e0, random, sizeof(random)) ||
        std::memcmp(base + 0x5bac920, instance, sizeof(instance))) return nullptr;
    return base;
}

// On the game thread, ask the same two read-only getters that the field uses
// when creating a chest. Reacquire current save state for every request.
ChestState query(Bytes base, const GameString& key, bool isFixed) {
    if (!base) return {};
    __try {
        const auto manager = *reinterpret_cast<const Bytes*>(base + 0xaffa648);
        if (!manager) return {};
        const auto activeSave = *reinterpret_cast<const Bytes*>(manager + 0x5c8);
        if (!activeSave) return {};
        auto field = activeSave + 0x430;
        if (isFixed) {
            using FixedFlag = bool (*)(Bytes, const GameString*);
            const bool taken = reinterpret_cast<FixedFlag>(base + 0x5886f40)(field, &key);
            return {taken ? Result::collected : Result::available};
        }
        using RandomFlag = bool (*)(Bytes, const GameString*, bool*, int*, bool*, int*);
        bool taken = false, hasSymbol = false;
        int choice = -1, amount = 0;
        const bool recorded = reinterpret_cast<RandomFlag>(base + 0x58990e0)(
            field, &key, &taken, &choice, &hasSymbol, &amount);
        return randomState(recorded, taken, hasSymbol, choice, amount);
    } __except (GetExceptionCode() == EXCEPTION_ACCESS_VIOLATION ? EXCEPTION_EXECUTE_HANDLER : EXCEPTION_CONTINUE_SEARCH) {
        return {};
    }
}
}

// Lua's standard package.loadlib entry. The UE4SS public wrapper uses the
// caller's Lua VM, including its allocator and lock.
extern "C" __declspec(dllexport) int chest_opened(lua_State* state) {
    RC::LuaMadeSimple::Lua lua(state);
    ChestState answer;
    static const auto image = supportedImage();
    if (image && lua.is_string(1) && lua.is_string(2)) {
        const auto id = lua.get_string(2);
        std::array<wchar_t, 192> wide{};
        if (!id.empty() && id.size() < 190) {
            const int length = MultiByteToWideChar(CP_UTF8, MB_ERR_INVALID_CHARS, id.data(),
                                    static_cast<int>(id.size()), wide.data(), static_cast<int>(wide.size() - 1));
            const auto kind = lua.get_string(1);
            if (length > 0 && (kind == "fixed" || kind == "random")) {
                const GameString key{wide.data(), length + 1, length + 1};
                answer = query(image, key, kind == "fixed");
            }
        }
    }
    if (answer.state == Result::unavailable) lua.set_nil();
    else lua.set_bool(answer.state == Result::collected);
    if (answer.rolledChoice < 0) return 1;
    if (answer.rewardChoice >= 0) lua.set_integer(answer.rewardChoice);
    else lua.set_nil();
    lua.set_integer(answer.rolledChoice);
    return 3;
}
