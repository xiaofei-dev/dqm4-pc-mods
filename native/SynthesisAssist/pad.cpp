// Read-only input adapter. No hooks, synthetic events or game memory access.
#define WIN32_LEAN_AND_MEAN
#define NOMINMAX
#include <windows.h>
#include <Xinput.h>
#include <bit>
#include <cstdint>
#include <cwchar>
#include <string_view>
#include <LuaMadeSimple/LuaMadeSimple.hpp>

namespace {
using Lua = RC::LuaMadeSimple::Lua;
using GetState = DWORD (WINAPI*)(DWORD, XINPUT_STATE*);

template<class Fn>
Fn symbol(HMODULE module, const char* name) {
    return std::bit_cast<Fn>(GetProcAddress(module, name));
}

GetState systemReader() {
    // Resolve an absolute system path even when the game has a local XInput proxy.
    wchar_t path[MAX_PATH];
    const UINT size = GetSystemDirectoryW(path, MAX_PATH);
    if (!size || size >= MAX_PATH) return nullptr;
    for (const auto file : {L"\\xinput1_4.dll", L"\\xinput9_1_0.dll", L"\\xinput1_3.dll"}) {
        if (size + std::wcslen(file) >= MAX_PATH) continue;
        wcscpy_s(path + size, MAX_PATH - size, file);
        const auto module = LoadLibraryExW(path, nullptr, LOAD_LIBRARY_SEARCH_SYSTEM32);
        if (!module) continue;
        // Keep the provider loaded for the lifetime of its cached function.
        if (auto read = symbol<GetState>(module, "XInputGetState")) return read;
        FreeLibrary(module);
    }
    return nullptr;
}

HWND foregroundWindow() {
    const auto window = GetForegroundWindow();
    DWORD pid = 0;
    if (!window || !GetWindowThreadProcessId(window, &pid) || pid != GetCurrentProcessId() ||
        !IsWindowVisible(window) || IsIconic(window)) return nullptr;
    return window;
}

bool overGameClient(HWND window) {
    POINT point{};
    RECT client{};
    wchar_t name[64]{};
    return window && IsWindowEnabled(window) && GetClassNameW(window, name, 64)
        && std::wcscmp(name, L"UnrealWindow") == 0
        && GetCursorPos(&point) && WindowFromPoint(point) == window
        && ScreenToClient(window, &point) && GetClientRect(window, &client)
        && PtInRect(&client, point);
}

int primaryButton() {
    const auto window = foregroundWindow();
    if (!overGameClient(window)) return -1;
    // GetAsyncKeyState uses physical buttons. Ignore its unreliable history bit.
    const auto button = GetSystemMetrics(SM_SWAPBUTTON) ? VK_RBUTTON : VK_LBUTTON;
    const bool down = (GetAsyncKeyState(button) & 0x8000) != 0;
    // Losing focus or leaving the client during a sample is not a release.
    if (foregroundWindow() != window || !overGameClient(window)) return -1;
    return down ? 1 : 0;
}

int pointer(const Lua& lua) {
    lua.set_integer(primaryButton());
    return 1;
}

struct Sample {
    bool foreground = false;
    int slot = -1;
    XINPUT_GAMEPAD pad{};
};

struct Reader {
    int owner = -1;
    ULONGLONG retryAt = 0;

    Sample sample(bool foreground, ULONGLONG now, GetState read) {
        // Preserve ownership on Alt-Tab. Never combine devices, nor switch
        // directly from one held button to another on the disconnect frame.
        if (!foreground) return {};
        if (!read || now < retryAt) return {true};
        if (owner >= 0) {
            XINPUT_STATE state{};
            if (read(owner, &state) == ERROR_SUCCESS) return {true, owner, state.Gamepad};
            owner = -1;
        } else {
            for (int slot = 0; slot < XUSER_MAX_COUNT; ++slot) {
                XINPUT_STATE state{};
                if (read(slot, &state) == ERROR_SUCCESS) {
                    owner = slot;
                    return {true, owner, state.Gamepad};
                }
            }
        }
        // Probing missing devices can be much more expensive than reading one.
        retryAt = now + 500;
        return {true};
    }
};

void returnSample(const Lua& lua, const Sample& sample, ULONGLONG now) {
    auto out = lua.prepare_new_table(0, 11);
    const auto number = [&](std::string_view key, int64_t value) {
        lua.set_string(key);
        lua.set_integer(value);
        out.fuse_pair();
    };
    lua.set_string("foreground"); lua.set_bool(sample.foreground); out.fuse_pair();
    lua.set_string("connected"); lua.set_bool(sample.slot >= 0); out.fuse_pair();
    number("slot", sample.slot);
    number("mask", sample.pad.wButtons);
    number("lx", sample.pad.sThumbLX); number("ly", sample.pad.sThumbLY);
    number("rx", sample.pad.sThumbRX); number("ry", sample.pad.sThumbRY);
    number("lt", sample.pad.bLeftTrigger); number("rt", sample.pad.bRightTrigger);
    number("ms", static_cast<int64_t>(now));
    out.make_local();
}

int poll(const Lua& lua) {
    static thread_local Reader reader;
    const auto window = foregroundWindow();
    const auto now = GetTickCount64();
    Sample sample{};
    if (window) {
        static const auto read = systemReader();
        sample = reader.sample(true, now, read);
        if (foregroundWindow() != window) sample = {};
    }
    returnSample(lua, sample, now);
    return 1;
}

// Opt-in only. Do not load Steam, initialize it, or poll Steam callbacks.
bool requestKeyboard() {
    const auto window = foregroundWindow();
    RECT rect{};
    if (!window || !GetClientRect(window, &rect) || rect.right < 1 || rect.bottom < 1) return false;
    const auto steam = GetModuleHandleW(L"steam_api64.dll");
    if (!steam) return false;
    const auto utils = symbol<void* (__cdecl*)()>(steam, "SteamAPI_SteamUtils_v010");
    const auto deck = symbol<bool (__cdecl*)(void*)>(steam, "SteamAPI_ISteamUtils_IsSteamRunningOnSteamDeck");
    const auto show = symbol<bool (__cdecl*)(void*, int, int, int, int, int)>(
        steam, "SteamAPI_ISteamUtils_ShowFloatingGamepadTextInput");
    if (!utils || !deck || !show) return false;
    auto* api = utils();
    if (!api || !deck(api) || foregroundWindow() != window) return false;
    // Single-line input. Keep the top search area clear of the floating keyboard.
    return show(api, 0, 0, 0, rect.right, rect.bottom / 3);
}

int showKeyboard(const Lua& lua) {
    lua.set_bool(requestKeyboard());
    return 1;
}
}

extern "C" __declspec(dllexport) int luaopen_synthesis_pad(lua_State* state) {
    Lua lua(state);
    auto module = lua.prepare_new_table(0, 3);
    module.set_has_userdata(false);
    lua.set_string("poll"); module.add_value(&poll); module.fuse_pair();
    lua.set_string("pointer"); module.add_value(&pointer); module.fuse_pair();
    lua.set_string("showKeyboard"); module.add_value(&showKeyboard); module.fuse_pair();
    module.make_local();
    return 1;
}
