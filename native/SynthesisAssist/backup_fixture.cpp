#include "backup_store.hpp"
#include <cassert>
#include <functional>
using namespace backup;

void rejected(const std::function<void()>& operation,const Bytes& why) {
    try {operation();}
    catch(const std::runtime_error& e){assert(e.what()==why);return;}
    assert(false);
}
int wmain(int argc,wchar_t** argv) {
    assert(argc==2);
    const fs::path tmp(argv[1]);
    // Only run in the unique, empty directory supplied by the Python fixture.
    assert(fs::is_directory(tmp) && fs::is_empty(tmp));
    const auto steam=tmp/L"Steam", one=steam/L"1234", two=steam/L"5678";
    const auto dest=tmp/L"fixture-appdata"/L"Backup";
    fs::create_directories(one/L"slot");
    write(one/L"system.sav","options",CREATE_NEW);
    write(one/L"default_slot.sav","save-A",CREATE_NEW);
    write(one/L"slot"/L"別のスロット.sav","extra",CREATE_NEW);
    write(one/L"steam_autocloud.vdf","skip",CREATE_NEW);
    Store store,other;
    store.stage(steam,dest,L"","101","pairs\t2\n");
    store.publish("101");
    rejected([&]{other.stage(steam,dest,L"1234","109","plan");},"locked");
    store.event("101","event\t1\tborn\tmonster-a");
    store.event("101","end\tstopped");
    store.release();
    const auto first=read(dest/"latest.zip",16000,"read").bytes;
    // History-only batches do not require a profile or touch either ZIP.
    write(dest/"latest.pending.zip","sentinel",CREATE_NEW);
    store.stage({},dest,{},"102","pairs\t1\n",false);
    rejected([&]{other.stage({},dest,{},"109","plan",false);},"locked");
    store.release();
    assert(!fs::exists(dest/"History/102.tsv"));
    store.stage({},dest,{},"103","pairs\t1\n",false);
    store.publish("103");
    store.event("103","event\t1\tborn\tmonster-c");
    store.event("103","end\tdone");
    store.release();
    assert(read(dest/"latest.zip",16000,"read").bytes==first);
    assert(read(dest/"latest.pending.zip",64,"read").bytes=="sentinel");
    const auto empty=tmp/L"no-saves"/L"Backup";
    other.stage({},empty,{},"110","pairs\t1\n",false);
    other.publish("110");
    other.release();
    assert(!fs::exists(empty/"latest.zip") && !fs::exists(empty/"latest.pending.zip"));
    fs::create_directories(two);
    write(two/"system.sav","other-system",CREATE_NEW);
    write(two/"default_slot.sav","other-slot",CREATE_NEW);
    rejected([&]{store.stage(steam,dest,L"","108","plan");},"profile");
    rejected([&]{store.stage(steam,dest,L"9999","108","plan");},"profile");
    {
        Handle h(CreateFileW((one/L"default_slot.sav").c_str(),GENERIC_WRITE,0,nullptr,OPEN_EXISTING,0,nullptr));
        assert(h.h!=INVALID_HANDLE_VALUE);
        rejected([&]{store.stage(steam,dest,L"1234","104","plan");},"busy");
    }
    assert(read(dest/"latest.zip",16000,"read").bytes==first);
    write(one/"default_slot.sav","save-B",CREATE_ALWAYS);
    store.stage(steam,dest,L"1234","105","pairs\t1\n");
    // A rejected recovery journal never replaces the previous backup.
    store.release();
    assert(!fs::exists(dest/"History/105.tsv") && read(dest/"latest.zip",16000,"read").bytes==first);
    store.stage(steam,dest,L"1234","106","pairs\t1\n");
    {
        Handle lock(CreateFileW((dest/L"latest.zip").c_str(),GENERIC_READ,FILE_SHARE_READ,nullptr,OPEN_EXISTING,0,nullptr));
        assert(lock.h!=INVALID_HANDLE_VALUE);
        rejected([&]{store.publish("106");},"storage");
    }
    store.release();
    assert(!fs::exists(dest/"History/106.tsv") && read(dest/"latest.zip",16000,"read").bytes==first);
    store.stage(steam,dest,L"1234","107","pairs\t1\n");
    store.publish("107");
    rejected([&]{store.event("101","stale");},"receipt");
    store.event("107","event\t1\tborn\tmonster-b");
    store.event("107","end\tdone");
    store.release();
    assert(!fs::exists(dest/"latest.pending.zip"));
    assert(read(one/"default_slot.sav",64,"read").bytes=="save-B");
    assert(read(two/"default_slot.sav",64,"read").bytes=="other-slot");
}
