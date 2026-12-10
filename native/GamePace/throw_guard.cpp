#define WIN32_LEAN_AND_MEAN
#define NOMINMAX
#include <windows.h>
#include <intrin.h>
#include <atomic>
#include <cstddef>
#include <cstring>
#include <charconv>
#include <LuaMadeSimple/LuaMadeSimple.hpp>
#include <MinHook.h>
#include "throw_gate.h"

namespace {
static_assert(offsetof(ScoutButton, pressed) == 9 && sizeof(ScoutButton) == 24);
using Bytes = const unsigned char*;
using ReadButton = ScoutButton* (*)(void*, ScoutButton*, unsigned);
using TickScout = void (*)(Bytes, float);
using GaugeFinished = bool (*)(Bytes);
ReadButton readButton;
TickScout tickScout;
GaugeFinished gaugeFinished;
Bytes game;
constexpr size_t buttonRva = 0x5c04420, tickRva = 0x5adce60;
constexpr size_t gaugeRva = 0x5ddf0f0;
constexpr size_t fieldConfirm = 0x5a49312, throwConfirm = 0x5ad8aae;
std::atomic<ULONGLONG> leaseUntil{0};
std::atomic<unsigned> generation{1};
thread_local unsigned observedGeneration;
thread_local FieldThrowGate gate;
thread_local bool judging;
thread_local Bytes seenGauge;
thread_local unsigned filteredPresses;
bool installed;

bool matches(Bytes image, size_t offset, const char* bytes, size_t length) {
    return std::memcmp(image + offset, bytes, length) == 0;
}

Bytes supportedGame() {
    auto exe = GetModuleHandleW(L"DragonQuestMonsters4-Win64-Shipping.exe");
    if (!exe || exe != GetModuleHandleW(nullptr)) return nullptr;
    auto base = reinterpret_cast<Bytes>(exe);
    auto dos = reinterpret_cast<const IMAGE_DOS_HEADER*>(base);
    auto nt = reinterpret_cast<const IMAGE_NT_HEADERS64*>(base + dos->e_lfanew);
    if (nt->Signature != IMAGE_NT_SIGNATURE || nt->FileHeader.TimeDateStamp != 0x6aec8094 ||
        nt->OptionalHeader.SizeOfImage != 0x25b6b000) return nullptr;
    if (!matches(base, buttonRva, "\x40\x53\x48\x83\xec\x20\x80\xb9\x19\x01\x00\x00\x00", 13) ||
        !matches(base, tickRva, "\x48\x8b\xc4\x55\x53\x56\x57\x41\x54", 9) ||
        !matches(base, gaugeRva, "\x48\x83\xec\x28\x83\xb9\xa0\x04\x00\x00\x00\x74\x18", 13) ||
        !matches(base, fieldConfirm-5, "\xe8\x0e\xb1\x1b\x00\x48\x8b\x4e\x38", 9) ||
        !matches(base, throwConfirm-5, "\xe8\x72\xb9\x12\x00\x4c\x8b\xf0", 8)) return nullptr;
    return base;
}

bool active() {
    auto current = generation.load(std::memory_order_acquire);
    if (observedGeneration != current) {
        gate = {};
        seenGauge = nullptr;
        filteredPresses = 0;
        observedGeneration = current;
    }
    auto until = leaseUntil.load(std::memory_order_relaxed);
    if (until && GetTickCount64() <= until) return true;
    gate = {};
    return false;
}

ScoutButton* button(void* device, ScoutButton* out, unsigned id) {
    auto caller = reinterpret_cast<Bytes>(_ReturnAddress());
    auto result = readButton(device, out, id);
    if (id == 0 && result == out && active() && (gate.pending || gate.waitingForRelease)) {
        bool newPress = out->pressed && !gate.waitingForRelease;
        if (gate.filter(*out, judging || caller == game + fieldConfirm || caller == game + throwConfirm) && newPress)
            ++filteredPresses;
    }
    return result;
}

void scout(Bytes action, float dt) {
    if (!active()) { tickScout(action, dt); return; }
    // Sample at both ends of the native action tick. The aim -> projectile
    // transition locks the next input before the field processes another frame.
    auto phase = reinterpret_cast<const int*>(action + 0x80);
    if (*phase >= 5) seenGauge = nullptr;
    gate.phase(*phase);
    judging = *phase == 4;
    tickScout(action, dt);
    judging = false;
    if (*phase >= 5) seenGauge = nullptr;
    gate.phase(*phase);
}

bool observeGauge(Bytes widget) {
    bool done = gaugeFinished(widget);
    if (judging) {
        seenGauge = widget;
        gate.gaugePending = !done;
    }
    return done;
}

bool install() {
    if (installed) return true;
    game = supportedGame();
    if (!game) return false;
    // Lua VMs may be restarted by UE4SS. Keep callbacks mapped, and let the
    // short renewable lease deactivate them if the VM stops ticking.
    HMODULE self;
    if (!GetModuleHandleExW(GET_MODULE_HANDLE_EX_FLAG_FROM_ADDRESS | GET_MODULE_HANDLE_EX_FLAG_PIN,
            reinterpret_cast<LPCWSTR>(&install), &self)) return false;
    auto init = MH_Initialize();
    if (init != MH_OK && init != MH_ERROR_ALREADY_INITIALIZED) return false;
    auto b = const_cast<unsigned char*>(game + buttonRva);
    auto t = const_cast<unsigned char*>(game + tickRva);
    auto g = const_cast<unsigned char*>(game + gaugeRva);
    if (MH_CreateHook(b, reinterpret_cast<void*>(&button), reinterpret_cast<void**>(&readButton)) != MH_OK) return false;
    if (MH_CreateHook(t, reinterpret_cast<void*>(&scout), reinterpret_cast<void**>(&tickScout)) != MH_OK) {
        MH_RemoveHook(b); return false;
    }
    if (MH_CreateHook(g, reinterpret_cast<void*>(&observeGauge), reinterpret_cast<void**>(&gaugeFinished)) != MH_OK) {
        MH_RemoveHook(t); MH_RemoveHook(b); return false;
    }
    if (MH_EnableHook(g) != MH_OK || MH_EnableHook(t) != MH_OK || MH_EnableHook(b) != MH_OK) {
        MH_RemoveHook(b); MH_RemoveHook(t); MH_RemoveHook(g); return false;
    }
    installed = true;
    return true;
}
}

extern "C" __declspec(dllexport) int scout_guard_start(lua_State* vm) {
    RC::LuaMadeSimple::Lua lua(vm);
    lua.set_bool(install());
    return 1;
}
extern "C" __declspec(dllexport) int scout_guard_tick(lua_State*) {
    const auto now = GetTickCount64();
    if (leaseUntil.load() < now) generation.fetch_add(1);
    leaseUntil.store(now + 1500);
    return 0;
}
extern "C" __declspec(dllexport) int scout_guard_reset(lua_State*) {
    leaseUntil.store(0);
    generation.fetch_add(1);
    return 0;
}
extern "C" __declspec(dllexport) int scout_guard_idle(lua_State*) {
    gate.phase(0);
    return 0;
}

// Lua retains a validated widget reference if the field returns to aiming
// while the first target is still displaying its judgment.
extern "C" __declspec(dllexport) int scout_guard_watching(lua_State* vm) {
    RC::LuaMadeSimple::Lua lua(vm);
    uintptr_t address = 0;
    if (seenGauge && active() && lua.is_string(1)) {
        const auto text = lua.get_string(1);
        auto parsed = std::from_chars(text.data(), text.data() + text.size(), address, 16);
        // Lua has just verified that the original receiver still owns this
        // living visible widget. Only query the instance the game passed us.
        if (parsed.ec == std::errc{} && parsed.ptr == text.data() + text.size() &&
                address == reinterpret_cast<uintptr_t>(seenGauge))
            gate.gaugePending = !gaugeFinished(seenGauge);
        else gate.gaugePending = false;
    } else gate.gaugePending = false;
    lua.set_bool(gate.gaugePending);
    return 1;
}
extern "C" __declspec(dllexport) int scout_guard_finished(lua_State* vm) {
    gate.gaugePending = false;
    seenGauge = nullptr;
    if (!filteredPresses) return 0;
    RC::LuaMadeSimple::Lua lua(vm);
    lua.set_integer(filteredPresses);
    filteredPresses = 0;
    return 1;
}
