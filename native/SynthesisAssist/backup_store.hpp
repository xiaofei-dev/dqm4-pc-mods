// A verified on-disk save snapshot in a standard, uncompressed ZIP.
#pragma once
#define NOMINMAX
#define WIN32_LEAN_AND_MEAN
#include <windows.h>
#include <algorithm>
#include <array>
#include <cstdint>
#include <cstdio>
#include <cstring>
#include <filesystem>
#include <map>
#include <stdexcept>
#include <string>
#include <vector>

namespace backup {
namespace fs = std::filesystem;
using Bytes = std::string;
inline void check(bool ok, const char* reason) {
    if (!ok) throw std::runtime_error(reason);
}

struct Handle {
    HANDLE h;
    explicit Handle(HANDLE value=INVALID_HANDLE_VALUE): h(value) {}
    Handle(const Handle&)=delete;
    Handle& operator=(const Handle&)=delete;
    void close() {
        if(h!=INVALID_HANDLE_VALUE) CloseHandle(h);
        h=INVALID_HANDLE_VALUE;
    }
    ~Handle(){ close(); }
};
inline bool plain(const fs::path& p,bool directory) {
    const auto a=GetFileAttributesW(p.c_str());
    return a!=INVALID_FILE_ATTRIBUTES && !(a&FILE_ATTRIBUTE_REPARSE_POINT) &&
        bool(a&FILE_ATTRIBUTE_DIRECTORY)==directory;
}
inline void directory(const fs::path& p) {
    if (!CreateDirectoryW(p.c_str(),nullptr)) check(GetLastError()==ERROR_ALREADY_EXISTS,"storage");
    check(plain(p,true),"storage");
}
inline Bytes utf8(const fs::path& p) {
    const auto s=p.generic_u8string();
    return {reinterpret_cast<const char*>(s.data()),s.size()};
}
inline Bytes utc(FILETIME time) {
    SYSTEMTIME s{};
    check(FileTimeToSystemTime(&time,&s)!=FALSE,"read");
    char text[40]{};
    std::snprintf(text,sizeof(text),"%04u-%02u-%02uT%02u:%02u:%02u.%03uZ",
        s.wYear,s.wMonth,s.wDay,s.wHour,s.wMinute,s.wSecond,s.wMilliseconds);
    return text;
}
inline FILETIME now() { FILETIME t{}; GetSystemTimeAsFileTime(&t); return t; }
struct File {
    Bytes bytes;
    FILETIME modified{};
    bool operator==(const File& b) const {
        return CompareFileTime(&modified,&b.modified)==0 && bytes==b.bytes;
    }
};
inline File read(const fs::path& path,size_t max,const char* error) {
    Handle h(CreateFileW(path.c_str(),GENERIC_READ,FILE_SHARE_READ|FILE_SHARE_WRITE|FILE_SHARE_DELETE,
        nullptr,OPEN_EXISTING,FILE_FLAG_OPEN_REPARSE_POINT|FILE_FLAG_SEQUENTIAL_SCAN,nullptr));
    check(h.h!=INVALID_HANDLE_VALUE,error);
    BY_HANDLE_FILE_INFORMATION before{},after{};
    check(GetFileInformationByHandle(h.h,&before) &&
        !(before.dwFileAttributes&(FILE_ATTRIBUTE_REPARSE_POINT|FILE_ATTRIBUTE_DIRECTORY)) &&
        before.nFileSizeHigh==0 && before.nFileSizeLow<=max,error);
    File f{Bytes(before.nFileSizeLow,0),before.ftLastWriteTime};
    DWORD count=0;
    check(ReadFile(h.h,f.bytes.data(),before.nFileSizeLow,&count,nullptr) && count==before.nFileSizeLow,error);
    check(GetFileInformationByHandle(h.h,&after) && after.nFileSizeHigh==before.nFileSizeHigh &&
        after.nFileSizeLow==before.nFileSizeLow && CompareFileTime(&after.ftLastWriteTime,&f.modified)==0,error);
    return f;
}
inline void write(const fs::path& p,const Bytes& s,DWORD creation) {
    Handle h(CreateFileW(p.c_str(),GENERIC_WRITE,0,nullptr,creation,
        FILE_ATTRIBUTE_NORMAL|FILE_FLAG_OPEN_REPARSE_POINT,nullptr));
    check(h.h!=INVALID_HANDLE_VALUE,"storage");
    BY_HANDLE_FILE_INFORMATION info{};
    check(GetFileInformationByHandle(h.h,&info) &&
        !(info.dwFileAttributes&(FILE_ATTRIBUTE_REPARSE_POINT|FILE_ATTRIBUTE_DIRECTORY)),"storage");
    DWORD count=0;
    check(WriteFile(h.h,s.data(),static_cast<DWORD>(s.size()),&count,nullptr) &&
        count==s.size() && FlushFileBuffers(h.h),"storage");
}
inline bool numeric(const std::wstring& s) {
    return !s.empty() && s.size()<=20 && std::all_of(s.begin(),s.end(),[](wchar_t c){return c>=L'0'&&c<=L'9';});
}
inline fs::path profile(const fs::path& steam,const std::wstring& live) {
    check(plain(steam,true),"missing");
    if(!live.empty()) {
        check(numeric(live) && plain(steam/live,true),"profile");
        return steam/live;
    }
    fs::path result;
    for(const auto& e:fs::directory_iterator(steam)) {
        if(!numeric(e.path().filename().wstring())) continue;
        check(plain(e.path(),true) && result.empty(),"profile");
        result=e.path();
    }
    check(!result.empty(),"missing");
    return result;
}
constexpr size_t maxSaves=128*1024*1024;
using Files=std::map<Bytes,File>;
inline Files capture(const fs::path& selected) {
    Files files;
    size_t total=0;
    bool gameSlot=false;
    for(auto it=fs::recursive_directory_iterator(selected);it!=fs::recursive_directory_iterator();++it) {
        const auto& path=it->path();
        check(it.depth()<12,"read");
        const DWORD attrs=GetFileAttributesW(path.c_str());
        check(attrs!=INVALID_FILE_ATTRIBUTES && !(attrs&FILE_ATTRIBUTE_REPARSE_POINT),"read");
        if(attrs&FILE_ATTRIBUTE_DIRECTORY) continue;
        if(_wcsicmp(path.extension().c_str(),L".sav")!=0) continue;
        check(files.size()<512,"read");
        File f=read(path,maxSaves-total,"busy");
        check(!f.bytes.empty(),"busy");
        total+=f.bytes.size();
        const Bytes archiveName="Steam/"+utf8(selected.filename()/path.lexically_relative(selected));
        check(archiveName.size()<=2048 && archiveName.find_first_of("\t\r\n")==Bytes::npos,"read");
        files.emplace(archiveName,std::move(f));
        if(_wcsicmp(path.filename().c_str(),L"system.sav")!=0) gameSlot=true;
    }
    check(gameSlot && files.count("Steam/"+utf8(selected.filename())+"/system.sav"),"missing");
    return files;
}

inline uint32_t crc(const Bytes& s) {
    static const auto table=[] {
        std::array<uint32_t,256> out{};
        for(uint32_t i=0;i<out.size();++i) {
            uint32_t n=i;
            for(int j=0;j<8;++j) n=(n>>1)^(0xedb88320u & (0u-(n&1u)));
            out[i]=n;
        }
        return out;
    }();
    uint32_t n=~0u;
    for(unsigned char b:s) n=table[(n^b)&255]^(n>>8);
    return ~n;
}
inline void w16(Bytes& b,uint32_t v){b.push_back(char(v));b.push_back(char(v>>8));}
inline void w32(Bytes& b,uint32_t v){w16(b,v);w16(b,v>>16);}
inline Bytes zip(const Files& files) {
    Bytes body,central;
    for(const auto& [name,f]:files) {
        WORD date=0,time=0;
        FILETIME local{};
        if(FileTimeToLocalFileTime(&f.modified,&local)) FileTimeToDosDateTime(&local,&date,&time);
        const auto length=static_cast<uint32_t>(f.bytes.size());
        const auto start=static_cast<uint32_t>(body.size());
        Bytes header;
        w16(header,20);w16(header,0x800);w16(header,0);w16(header,time);w16(header,date);
        w32(header,crc(f.bytes));w32(header,length);w32(header,length);
        w16(header,static_cast<uint32_t>(name.size()));w16(header,0);
        w32(body,0x04034b50);body+=header;body+=name;body+=f.bytes;
        w32(central,0x02014b50);w16(central,20);central+=header;
        w16(central,0);w16(central,0);w16(central,0);w32(central,0);w32(central,start);central+=name;
    }
    const auto start=static_cast<uint32_t>(body.size());
    body+=central;
    w32(body,0x06054b50);w16(body,0);w16(body,0);
    w16(body,static_cast<uint32_t>(files.size()));w16(body,static_cast<uint32_t>(files.size()));
    w32(body,static_cast<uint32_t>(central.size()));w32(body,start);w16(body,0);
    return body;
}
class Store {
    fs::path root,receipt;
    Handle lock;
    Bytes current;
    bool published=false,withArchive=false;
public:
    void release() {
        if(lock.h!=INVALID_HANDLE_VALUE) {
            if(withArchive) DeleteFileW((root/L"latest.pending.zip").c_str());
            if(!published && !receipt.empty()) DeleteFileW(receipt.c_str());
        }
        current.clear();receipt.clear();published=false;withArchive=false;lock.close();
    }
    bool owns(const Bytes& id) const { return !id.empty() && current==id; }
    void stage(const fs::path& steam,const fs::path& dest,const std::wstring& live,const Bytes& id,const Bytes& plan,bool archive=true) {
        check(current.empty(),"locked");
        check(id.size()<=96 && !id.empty() && id.find_first_not_of("0123456789-")==Bytes::npos,"storage");
        check(!plan.empty() && plan.size()<=8*1024*1024,"storage");
        const auto selected=archive ? profile(steam,live) : fs::path{};
        root=dest;
        directory(root.parent_path());directory(root);directory(root/L"History");
        lock.h=CreateFileW((root/L"writer.lock").c_str(),GENERIC_WRITE,0,nullptr,OPEN_ALWAYS,
            FILE_ATTRIBUTE_NORMAL|FILE_FLAG_OPEN_REPARSE_POINT,nullptr);
        check(lock.h!=INVALID_HANDLE_VALUE,"locked");
        withArchive=archive;
        try {
            check(plain(root/L"writer.lock",false),"storage");
            Bytes manifest="batch\t"+id+"\ncreated_utc\t"+utc(now())+"\nhistory_file\tHistory/"+id+".tsv\n";
            if(withArchive) {
                auto files=capture(selected);
                check(capture(selected)==files,"busy");
                for(const auto& [path,f]:files) manifest+="save\t"+path+"\t"+std::to_string(f.bytes.size())+"\t"+utc(f.modified)+"\n";
                manifest+=plan;
                files.emplace("batch.tsv",File{manifest,now()});
                const auto bytes=zip(files);
                const auto stage=root/L"latest.pending.zip";
                if(fs::exists(stage)) {check(plain(stage,false),"storage");check(DeleteFileW(stage.c_str()),"storage");}
                write(stage,bytes,CREATE_NEW);
                check(read(stage,bytes.size(),"storage").bytes==bytes,"storage");
            } else {
                manifest+="save_backup\toff\n"+plan;
            }
            auto newReceipt=root/L"History"/(id+".tsv");
            check(!fs::exists(newReceipt),"storage");
            receipt=newReceipt;
            write(receipt,manifest,CREATE_NEW);
            current=id;
        } catch(...) {release();throw;}
    }
    void publish(const Bytes& id) {
        check(owns(id) && !published,"storage");
        if(!withArchive) {published=true;return;}
        const auto latest=root/L"latest.zip";
        check(!fs::exists(latest)||plain(latest,false),"storage");
        check(MoveFileExW((root/L"latest.pending.zip").c_str(),latest.c_str(),MOVEFILE_REPLACE_EXISTING|MOVEFILE_WRITE_THROUGH),"storage");
        published=true;
    }
    void event(const Bytes& id,const Bytes& line) {
        check(owns(id)&&published&&!line.empty()&&line.size()<=256*1024 && line.find_first_of("\r\n")==Bytes::npos,"receipt");
        Handle h(CreateFileW(receipt.c_str(),FILE_APPEND_DATA,FILE_SHARE_READ,nullptr,OPEN_EXISTING,
            FILE_ATTRIBUTE_NORMAL|FILE_FLAG_OPEN_REPARSE_POINT,nullptr));
        check(h.h!=INVALID_HANDLE_VALUE && plain(receipt,false),"receipt");
        const auto data=utc(now())+"\t"+line+"\n";
        DWORD n=0;
        check(WriteFile(h.h,data.data(),static_cast<DWORD>(data.size()),&n,nullptr)&&n==data.size()&&FlushFileBuffers(h.h),"receipt");
    }
};
} // namespace backup
