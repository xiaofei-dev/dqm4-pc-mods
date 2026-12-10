// Filesystem-only backup helper. It never writes to the Steam save directory.
#include "backup_store.hpp"
#include <shlobj.h>
#include <LuaMadeSimple/LuaMadeSimple.hpp>
#pragma comment(lib,"Shell32.lib")
#pragma comment(lib,"Ole32.lib")

namespace {
backup::Store store;
using backup::Bytes;
namespace fs=std::filesystem;
fs::path localAppData() {
    PWSTR buf=nullptr;
    backup::check(SUCCEEDED(SHGetKnownFolderPath(FOLDERID_LocalAppData,0,nullptr,&buf)),"missing");
    fs::path path(buf);
    CoTaskMemFree(buf);
    return path;
}
std::wstring activeProfile() {
    // Public flat Steamworks interfaces exported by the game's SDK v157.
    auto dll=GetModuleHandleW(L"steam_api64.dll");
    if (!dll) return {};
    using User=void* (__cdecl*)();
    using Id=uint64_t (__cdecl*)(void*);
    auto user=reinterpret_cast<User>(GetProcAddress(dll,"SteamAPI_SteamUser_v021"));
    auto getId=reinterpret_cast<Id>(GetProcAddress(dll,"SteamAPI_ISteamUser_GetSteamID"));
    if (!user || !getId) return {};
    auto u=user();
    auto id=u?getId(u):0;
    return id?std::to_wstring(id):std::wstring{};
}
Bytes newId() {
    auto s=backup::utc(backup::now());
    s.erase(std::remove_if(s.begin(),s.end(),[](char c){return c<'0'||c>'9';}),s.end());
    static LONG count=0;
    return s+"-"+std::to_string(GetCurrentProcessId())+"-"+std::to_string(InterlockedIncrement(&count));
}
Bytes dispatch(const Bytes& request) {
    const auto n=request.find('\n');
    backup::check(n!=Bytes::npos,"storage");
    const auto op=request.substr(0,n);
    const auto body=request.substr(n+1);
    if(op=="stage" || op=="history") {
        const auto local=localAppData();
        const auto id=newId();
        const auto dest=local/L"DQM4-SynthesisAssist"/L"Backup";
        if(op=="history") store.stage({},dest,{},id,body,false);
        else store.stage(local/L"SquareEnix"/L"DRAGON QUEST MONSTERS \uFF14"/L"Steam",
            dest,activeProfile(),id,body);
        return id;
    }
    const auto split=body.find('\n');
    const auto id=body.substr(0,split);
    backup::check(store.owns(id),"receipt");
    if(op=="publish") store.publish(id);
    else if(op=="abort") store.release();
    else if((op=="event" || op=="finish") && split!=Bytes::npos) {
        try {store.event(id,body.substr(split+1));}
        catch(...) {if(op=="finish") store.release();throw;}
        if(op=="finish") store.release();
    } else throw std::runtime_error("receipt");
    return "ok";
}
}
extern "C" __declspec(dllexport) int synthesis_backup(lua_State* state) {
    RC::LuaMadeSimple::Lua lua(state);
    try {
        backup::check(lua.is_string(1),"storage");
        const auto result=dispatch(std::string(lua.get_string(1)));
        lua.set_string(std::string_view(result));
        return 1;
    } catch(const std::filesystem::filesystem_error&) {
        lua.set_nil();lua.set_string(std::string_view("storage"));
    } catch(const std::runtime_error& e) {
        lua.set_nil();lua.set_string(std::string_view(e.what()));
    } catch(...) {
        lua.set_nil();lua.set_string(std::string_view("storage"));
    }
    return 2;
}
