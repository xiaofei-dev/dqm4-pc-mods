#include <cassert>
#include <cstdint>
#include <cstring>
#include <string_view>

using Ptr=uintptr_t;
constexpr Ptr mockBase=0x140000000,mockGame=0x20000,systemData=0x30000;
Ptr currentGame=mockGame,currentSystem=systemData,currentSave=0x40000,blocked{};
uint8_t flags[8]{};
int reads{};
struct Code { Ptr rva; const char* hex; };
const Code code[]{
    {0x5a8770a,"e831b9dfff807803007461"},
    {0x5a9704d,"e8eebfdeff807807000f85a1000000"},
    {0x5883040,"4883ec28e8e79e3e00488b004883c06c4883c428c3"},
    {0x5c6cf30,"4883ec28e8e7f9f3ff488bc84883c428e9dbadf4ff"},
    {0x5bb7d20,"488d81c0050000c3"}
};
bool copy(Ptr address,void* out,size_t size) {
    ++reads;
    for (const auto& s:code) if (address==mockBase+s.rva) {
        assert(size*2==std::strlen(s.hex));
        const auto nibble=[](char c){return c>='a' ? c-'a'+10 : c-'0';};
        auto bytes=static_cast<unsigned char*>(out);
        for (size_t i=0;i<size;++i)
            bytes[i]=static_cast<unsigned char>(16*nibble(s.hex[2*i])+nibble(s.hex[2*i+1]));
        if (address==blocked) bytes[size-1]^=1;
        return true;
    }
    if (blocked==address) return false;
    if (address==systemData+0x6c) {
        assert(size==sizeof(flags)); std::memcpy(out,flags,sizeof(flags)); return true;
    }
    assert(size==sizeof(Ptr));
    if (address==mockBase+0xaffa648) std::memcpy(out,&currentGame,size);
    else if (address==mockGame+0x5c8) std::memcpy(out,&currentSave,size);
    else if (address==mockGame+0x5c0) std::memcpy(out,&currentSystem,size);
    else return false;
    return true;
}
template<class T> bool read(Ptr addr,T& v){return copy(addr,&v,sizeof(v));}
#include "mating_options.hpp"

int main() {
    char wire[2]{};
    assert(readMatingOptions(mockBase,false,wire) && !reads);
    assert(readMatingOptions(0,true,wire) && !reads);
    for (int mask=0;mask<256;++mask) {
        for (int i=0;i<8;++i) flags[i]=uint8_t((mask>>i)&1);
        assert(!readMatingOptions(mockBase,true,wire));
        assert(wire[0]=='0'+flags[3] && wire[1]=='0'+flags[7]);
    }
    auto rejects=[&](){
        wire[0]=wire[1]='?';
        assert(readMatingOptions(mockBase,true,wire));
        assert(std::string_view(wire,2)=="??");
    };
    for (const auto& c:code) {blocked=mockBase+c.rva; rejects();}
    for (Ptr p:{mockBase+0xaffa648,mockGame+0x5c8,mockGame+0x5c0,systemData+0x6c}) {blocked=p; rejects();}
    blocked=0;
    currentGame=0; rejects(); currentGame=mockGame;
    currentSave=0; rejects(); currentSave=0x40000;
    currentSystem=0; rejects(); currentSystem=systemData;
    flags[3]=2; rejects(); flags[3]=1;
    flags[7]=255; rejects();
}
