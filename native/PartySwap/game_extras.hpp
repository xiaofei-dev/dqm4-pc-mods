#pragma once
// Included inside the bridge's private namespace after Host is defined.
namespace features {
using namespace party::extras;
using Code=party::extras::Result;
Bonus bonus;
Quote quote;
bool fault=false;
struct Stock { Ptr payload,ref; std::array<Byte,48> metadata; };
struct Catalog { Stock* data; int size,capacity; };
static_assert(sizeof(Stock)==0x40 && sizeof(Catalog)==16);

bool accessible(Ptr addr,size_t bytes,bool write=false) {
    MEMORY_BASIC_INFORMATION m{};
    if (!addr || addr+bytes<addr || !VirtualQuery(reinterpret_cast<void*>(addr),&m,sizeof(m)) ||
        m.State!=MEM_COMMIT || (m.Protect&(PAGE_NOACCESS|PAGE_GUARD)) ||
        (write && m.Protect!=PAGE_READWRITE)) return false;
    return addr+bytes<=Ptr(m.BaseAddress)+m.RegionSize;
}
int applyBonus(int multiplier) {
    if(!supported() || !RC::Unreal::IsInGameThread()) return 0;
    __try {
        if (read<unsigned>(base,0x578c010)!=0x81058b48 ||
            read<unsigned>(base,0x578c057)!=0x100f41f3) return -1;
        const auto table=at(base,0xabf6698);
        if(!accessible(table,0x18)) return 0;
        const int n=number(table,0x10);
        const auto start=at(table,8);
        if(n<1 || n>128 || n>number(table,0x14) ||
           !accessible(start,n*sizeof(Tier),true)) return 0;
        return bonus.apply(table,reinterpret_cast<Tier*>(start),n,multiplier);
    } __except(EXCEPTION_EXECUTE_HANDLER) {return -1;}
}
// Reject other builds before calling the game's own read-only content
// predicate. The table, profile and clock may all be absent during loading.
bool dlcLayout() {
    return read<Ptr>(base,0x5bac920)==0xc30544dd21058b48ull &&
        read<Ptr>(base,0x5bb7d20)==0xc3000005c0818d48ull &&
        read<Ptr>(base,0x5bad970)==0x83485708245c8948ull &&
        read<Ptr>(base,0x5bad97f)==0x74c084fffff61ce8ull &&
        read<Ptr>(base,0x5bad98d)==0x74c084fffff1bee8ull &&
        read<Ptr>(base,0x5bad996)==0x48d38bffcd5785e8ull &&
        read<Ptr>(base,0x5bad9aa)==0x5c8b48feae5d81e9ull &&
        read<Ptr>(base,0x5bacfd4)==0x4805033d55158b48ull &&
        read<Ptr>(base,0x5bacb84)==0x48050341a5158b48ull &&
        read<Ptr>(base,0x5890460)==0xccccccc301100ff2ull &&
        read<Ptr>(base,0x5883129)==0x0f48054808408b48ull &&
        read<Ptr>(base,0x5883229)==0x06d8054808408b48ull &&
        read<Ptr>(base,0x58845a9)==0x1018054808408b48ull &&
        read<Ptr>(base,0x5884439)==0x0f78054808408b48ull &&
        read<Ptr>(base,0x5ad68fe)==0x74280f0870110ff2ull &&
        read<Ptr>(base,0x5acc238)==0x03e313b83d100ff2ull &&
        read<double>(base,0x98fd5f8)==OriginalWait &&
        read<Ptr>(base,0x5ad4617)==0x00000088b0110ff2ull &&
        read<Ptr>(base,0x5ba5129)==0x0000008888110ff2ull &&
        read<double>(base,0x836fb18)==0.5 && read<double>(base,0x83836d0)==3600.0;
}
// The two counters are separate from the ring's active-effect timer.
int profileTimers(Ptr profile,int flags,Cooldowns choices) {
    if (!(flags&(Ring|Vip))) return 0;
    if ((profile&7) || !accessible(profile+0x1000,0x28,true)) return -1;
    auto& stamp=*reinterpret_cast<double*>(profile+0x1018+8);
    auto& park=*reinterpret_cast<double*>(profile+0xf78+0x88);
    return shorten(flags,choices,read<double>(profile,0x6d8),stamp,park);
}
int syncDlc(int requested,Cooldowns choices,int& changed) {
    static bool failed=false;
    if (failed || !supported() || !RC::Unreal::IsInGameThread()) return -1;
    __try {
        if (!dlcLayout()) return -1;
        const Ptr game=at(base,0xaffa648);
        if (!accessible(game,0xe80) || !accessible(at(base,0xabe0d30),35*0x88)) return -1;
        const Ptr profile=at(game,0x5c0+8);
        if (!accessible(profile,0x1030)) return -1;
        // Check the game's activation list bounds before it walks the list.
        const Ptr first=at(profile,0xf48),last=at(profile,0xf50);
        if (last<first || last-first>35*sizeof(int) || ((last-first)&3) ||
            (first!=last && !accessible(first,last-first))) return -1;
        const auto active=proc<bool(*)(Ptr,int)>(0x5bad970);
        int available=0;
        for (int id=0;id<3;++id) {
            if (active(game+0xe78,id)) available|=1<<id;
        }
        if (game!=at(base,0xaffa648) || profile!=at(game,0x5c8)) return -1;
        changed=profileTimers(profile,effective(requested,available),choices);
        return changed<0 ? -1 : available;
    } __except(EXCEPTION_EXECUTE_HANDLER) {failed=true;return -1;}
}
int dlc(const Lua& lua) {
    const int requested=int(lua.get_integer(1));
    const int multiplier=int(lua.get_integer(1));
    const Cooldowns choices{int(lua.get_integer(1)),int(lua.get_integer(1))};
    int changed=0;
    const int available=syncDlc(requested,choices,changed);
    const int result=applyBonus((effective(requested,available)&Marathon) ? multiplier : 3);
    lua.set_integer(available);
    lua.set_integer(result);
    lua.set_integer(bonus.distance);
    lua.set_integer(changed);
    return 4;
}

// The online item shop and local stores share a widget. Require the exact
// online provider, gold wallet and interactive buy-list phase, never sell,
// quantity selection, reward/event shops or pending network loading screens.
Ptr activeShop(Ptr owner,Ptr widget) {
    if (!host.live(owner) || !host.live(widget)) return 0;
    const Ptr impl=at(owner,0x138);
    if (!accessible(impl,0x180) || at(impl)!=base+0x993f3a8 ||
        at(impl,0x18)!=widget || at(owner,0x130)!=widget ||
        flag(impl,0x100)!=8 || number(impl,0x104)<=0 || flag(impl,0x103) ||
        flag(impl,0x154)!=1 || flag(impl,0x48)!=1 || number(impl,0x160)!=0) return 0;
    const Ptr provider=at(impl,0x50),wallet=at(impl,0x58);
    if(!provider || !wallet || at(provider)!=base+0x993f0a8 || at(wallet)!=base+0x993f210 ||
        !flag(widget,0x358) || !at(widget,0x368) ||
        proc<bool(*)(Ptr)>(0x5e37ec0)(wallet)) return 0;
    return impl;
}

bool allowed(Ptr owner,Ptr widget) {
    if(fault || !foreground() || !supported() || !RC::Unreal::IsInGameThread()) return false;
    __try {return activeShop(owner,widget)!=0;}
    __except(EXCEPTION_EXECUTE_HANDLER) {fault=true;return false;}
}

unsigned date() {
    FILETIME ft{};GetSystemTimeAsFileTime(&ft);
    const Tick hours=((Tick(ft.dwHighDateTime)<<32)|ft.dwLowDateTime)/36000000000ULL;
    // Also expire a pending prompt at either UTC or Japan midnight.
    return unsigned((hours/24)*2+((hours+9)/24-hours/24));
}
int balance(Ptr wallet) {return proc<int(*)(Ptr)>(0x5e39f90)(wallet);}
struct Basket {
    Catalog rows{};
    int indices[Bill::Max]{};
    ~Basket() {
        if(rows.data) {
            proc<void(*)(Stock*,int)>(0x5566ae0)(rows.data,rows.size);
            proc<void(*)(void*)>(0x1267f70)(rows.data);
        }
    }
    Code readAll(Bill& bill) {
        const auto impl=bill.impl;
        const auto wallet=at(impl,0x58);
        const auto inventory=proc<Ptr(*)(Ptr)>(0x5e380a0)(wallet);
        if(!inventory || !flag(impl,0xa8) || !at(impl,0xa0)) return Unknown;
        bill.money=balance(wallet);
        bill.provider=at(impl,0x50);
        bill.day=date();
        // The game's own "all" category queries today's stock, independent
        // of the highlighted tab. No network requests or stored item lists.
        Ptr counts[2]{};
        proc<void(*)(Ptr,Ptr*)>(0x588e270)(inventory,counts);
        proc<void(*)(Ptr,Catalog*,int,Ptr*)>(0x5e393a0)(bill.provider,&rows,0,counts);
        proc<void(*)(Ptr*,Ptr*)>(0x465fc60)(counts,counts);
        if (rows.size<0 || rows.size>1024 || rows.capacity<rows.size) return Unknown;
        for(int i=0;i<rows.size;++i) {
            const Ptr row=Ptr(rows.data+i);
            const Ptr data=at(row);
            if (!data) return Unknown;
            if (!flag(data,0x24) || number(data,0x20)==0) continue;
            Line line{};
            line.units=number(data,0x20);
            line.sku=flag(data,0x30) ? number(data,0x2c) : -1;
            if (flag(data,0x14) || flag(data,0x1c)) return Unknown; // special hand-off required
            if (flag(data,4) && !flag(data,0xc)) {
                line.kind=1;line.id=number(data,0);
                line.held=proc<int(*)(Ptr,int)>(0x588fb40)(inventory,line.id);
            } else if(flag(data,0xc) && !flag(data,4)) {
                line.kind=2;line.id=number(data,8);
                line.held=proc<int(*)(Ptr)>(0x46868d0)(at(impl,0xa0));
            } else return Unknown;
            line.cap=proc<int(*)(Ptr)>(0x5cf4f60)(row);
            line.price=proc<int(*)(Ptr)>(0x5ced7f0)(row);
            const int index=bill.count;
            const Code ok=bill.add(line);
            if(ok!=Ready) return ok;
            indices[index]=i;
        }
        return bill.check();
    }
};
Code runShop(int op,Ptr owner,Ptr widget,unsigned key,Bill& bill) {
    const auto impl=activeShop(owner,widget);
    if(!impl) return Code::Closed;
    bill.owner=owner;bill.impl=impl;bill.widget=widget;
    Basket basket;
    auto code=basket.readAll(bill);
    if(code!=Ready) return code;
    const Tick now=GetTickCount64();
    if(op==1) return quote.propose(bill,now);
    if(op!=2) return Unknown;
    code=quote.confirm(bill,now,key);
    if(code!=Ready) return code;
    // All checks precede the first transaction. Use the same single-line
    // purchase and refresh routine as the game's Yes answer, on one tick.
    // A full stock object is transferred so shared ownership stays balanced.
    int expected=bill.money;
    for(int i=0;i<bill.count;++i) {
        const auto& line=bill.lines[i];
        if(activeShop(owner,widget)!=impl || balance(at(impl,0x58))!=expected ||
            at(impl,0x50)!=bill.provider || date()!=bill.day) return Interrupted;
        auto& selected=*reinterpret_cast<Stock*>(impl+0x110);
        std::swap(selected,basket.rows.data[basket.indices[i]]);
        const int cost=line.units*line.price;
        proc<void(*)(Ptr,int,int)>(0x5e3e990)(impl,line.units,cost);
        expected-=cost;
        if (balance(at(impl,0x58))!=expected) return Interrupted;
    }
    return Bought;
}
Code checked(int op,Ptr owner,Ptr widget,unsigned key,Bill& bill) {
    if(op==3){quote.cancel();return Code::Closed;}
    if(op!=2 && op!=0) quote.cancel();
    if(!allowed(owner,widget)) {if(op) quote.cancel();return Code::Closed;}
    if(!op) return Ready;
    __try {
        auto code=runShop(op,owner,widget,key,bill);
        if(code!=Ready) quote.cancel();
        return code;
    } __except(EXCEPTION_EXECUTE_HANDLER) {fault=true;quote.cancel();return Interrupted;}
}
int shop(const Lua& lua) {
    const int op=int(lua.get_integer(1));
    const Ptr owner=Ptr(lua.get_integer(1)),widget=Ptr(lua.get_integer(1));
    const unsigned key=unsigned(lua.get_integer(1));
    Bill bill{};
    const auto result=checked(op,owner,widget,key,bill);
    lua.set_integer(result);lua.set_integer(bill.count);lua.set_integer(bill.units);
    lua.set_integer(bill.total);lua.set_integer(bill.money);lua.set_integer(quote.token);
    return 6;
}
}
