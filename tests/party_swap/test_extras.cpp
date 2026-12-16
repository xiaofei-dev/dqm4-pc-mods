#define WIN32_LEAN_AND_MEAN
#define NOMINMAX
#include <windows.h>
#include <cassert>
#include <cstdio>
#include "../../native/PartySwap/engine.hpp"
#include "../../native/PartySwap/extras.hpp"

namespace RC::Unreal {bool IsInGameThread(){return true;}}
namespace {
using namespace party;
using namespace party::extras;
struct Lua {int get_integer(int)const{return 0;} void set_integer(int)const{}};
struct {bool live(Ptr x)const{return x!=0;}} host;
const Ptr base=0x140000000ull;
bool foreground(){return true;}
bool supported(){return true;}
Ptr dispatch(Ptr);
template<typename F> F proc(Ptr rva){return reinterpret_cast<F>(dispatch(rva));}
#include "../../native/PartySwap/game_extras.hpp"

alignas(8) Byte owner[0x160],widget[0x380],impl[0x180],provider[0x100],wallet[0x80],rows[5][0x34];
features::Stock stock[5];
int buys=0,money=90,prices[5]={12,10,20,5,10},owned=0;
template<typename T> void put(Ptr p,int offset,T value){std::memcpy(reinterpret_cast<void*>(p+offset),&value,sizeof(T));}
void build() {
    put(Ptr(owner),0x138,Ptr(impl));put(Ptr(owner),0x130,Ptr(widget));
    put(Ptr(impl),0,base+0x993f3a8);put(Ptr(impl),0x18,Ptr(widget));
    put(Ptr(impl),0x50,Ptr(provider));put(Ptr(impl),0x58,Ptr(wallet));
    put(Ptr(impl),0xa0,Ptr(1));impl[0xa8]=1;
    put(Ptr(provider),0,base+0x993f0a8);put(Ptr(wallet),0,base+0x993f210);
    widget[0x358]=1;put(Ptr(widget),0x368,Ptr(1));
    impl[0x100]=8;impl[0x104]=1;impl[0x154]=impl[0x48]=1;
    for(int i=0;i<5;++i){
        stock[i].payload=Ptr(rows[i]);
        put(Ptr(rows[i]),0,i);rows[i][4]=1;
        rows[i][0x24]=i==0 ? 0 : 1;
        put(Ptr(rows[i]),0x20,std::array{9000,3,2,4,0}[i]);
    }
}
bool alt(Ptr){return false;}
int gold(Ptr){return money;}
Ptr inv(Ptr){return 1;}
void counts(Ptr,Ptr*){}
void catalog(Ptr,features::Catalog* cat,int tab,Ptr*) {assert(tab==0);*cat={stock,5,5};}
void release(Ptr*,Ptr*){}
void cleanup(features::Stock*,int){}
void freeRows(void*){}
int held(Ptr,int){return owned;}
int cap(Ptr){return 99;}
int price(Ptr s){return prices[number(at(s),0)];}
void buy(Ptr obj,int quantity,int cost) {
    const Ptr record=at(obj,0x110);
    assert(record && flag(record,0x24)==1 && quantity==number(record,0x20) && quantity>0);
    assert(cost==quantity*prices[number(record,0)] && cost<=money);
    money-=cost;
    put(record,0x20,0);
    ++buys;
}
Ptr dispatch(Ptr code) {
    switch(code){
        case 0x5e37ec0:return Ptr(&alt);
        case 0x5e39f90:return Ptr(&gold);
        case 0x5e380a0:return Ptr(&inv);
        case 0x588e270:return Ptr(&counts);
        case 0x5e393a0:return Ptr(&catalog);
        case 0x465fc60:return Ptr(&release);
        case 0x5566ae0:return Ptr(&cleanup);
        case 0x1267f70:return Ptr(&freeRows);
        case 0x588fb40:return Ptr(&held);
        case 0x5cf4f60:return Ptr(&cap);
        case 0x5ced7f0:return Ptr(&price);
        case 0x5e3e990:return Ptr(&buy);
        default:assert(false);return 0;
    }
}
void profileTimers(){
    // Synthetic profile with distinct sentinel bytes around both fields.
    // Assert that all other data, including the active effect, is preserved.
    alignas(8) std::array<Byte,0x1030> profile;
    profile.fill(0xA5);
    const Ptr p=Ptr(profile.data());
    put(p,0x6d8,4100.0);
    put(p,0x1020,4100.0);
    put(p,0x1000,1800.0);
    put(p,0x1018,180.0f);
    auto expected=profile;
    assert(features::profileTimers(p,Marathon,{5,5})==0 && profile==expected);
    assert(features::profileTimers(p,Ring,{5,5})==Ring);
    put(Ptr(expected.data()),0x1020,2600.0);
    assert(profile==expected);
    assert(features::profileTimers(p,Vip,{5,5})==Vip);
    put(Ptr(expected.data()),0x1000,300.0);
    assert(profile==expected);
    assert(features::profileTimers(p,All,{5,5})==0 && profile==expected);
    assert(features::profileTimers(p+1,All,{5,5})==-1 && profile==expected);
    puts("PASS: profile sentinels, original clock, ring effect and all surrounding fields preserved.");
}
void timers(){
    profileTimers();
    constexpr int options[]={0,10,5,1};
    for (int available=-1;available<=All;++available) {
        for (int requested=0;requested<=All;++requested) {
            const int flags=effective(requested,available);
            assert(flags==(available<0 ? 0 : requested&available));
            for (int r:options) for (int v:options) {
                double stamp=5000.0,park=1799.5;
                const int changed=(r ? flags&Ring : 0)|(v ? flags&Vip : 0);
                assert(shorten(flags,{r,v},5000.5,stamp,park)==changed);
                assert(stamp==((changed&Ring) ? 3200.0+60*r : 5000.0));
                assert(park==((changed&Vip) ? 60*v-0.5 : 1799.5));
                assert(!shorten(flags,{r,v},5001,stamp,park));
                assert(!shorten(flags,{0,0},5001,stamp,park));
                if(changed&Ring) assert(OriginalWait-(5000+60*r-stamp)==0);
                if(changed&Vip) assert(park==60*v-0.5);
            }
        }
    }
    const auto nan=std::numeric_limits<double>::quiet_NaN();
    for (int m:{10,5,1}) {
        const double secs=60.0*m;
        assert(std::isnan(vipSeconds(nan,m)) && std::isnan(ringStamp(5000,nan,m)));
        assert(ringStamp(nan,4000,m)==4000 && ringStamp(3000,4000,m)==4000);
        assert(ringStamp(120,0,m)==0 && ringStamp(4500,-1,m)==-1);
        assert(ringStamp(100+secs-0.1,100,m)==100 && ringStamp(100+secs,100,m)==0);
        assert(ringStamp(5000+secs,5000,m)==0 && ringStamp(4999+secs,5000,m)==3200+secs);
        assert(ringStamp(6799,5000,m)==5000);
        assert(vipSeconds(1800,m)==secs && vipSeconds(secs+1,m)==secs && vipSeconds(secs,m)==secs);
        assert(vipSeconds(0,m)==0 && vipSeconds(1,m)==1 && vipSeconds(3600,m)==3600 && vipSeconds(-1,m)==-1);
    }
    for (int m:{-1,0,2,30,60,999}) {
        assert(vipSeconds(1800,m)==1800 && ringStamp(5001,5000,m)==5000);
    }
    double stamp=5000,park=1800;
    for (int m:{10,5,1,1,5,10,0}) {
        shorten(All,{m,m},5000,stamp,park);
        const double left=OriginalWait-(5000-stamp);
        assert(left==park && left>0 && left<=600);
        if (m==1) assert(left==60);
    }
    assert(stamp==3260 && park==60);
    // Switching through the two shorter settings must not charge a second
    // full discount to a timer that was already shortened at the last save.
    assert(ringStamp(5020,3800,5)==3500 && ringStamp(5020,3500,1)==3260);
    assert(ringStamp(5060,3500,1)==0 && ringStamp(5020,3260,10)==3260);
    assert(vipSeconds(580,5)==300 && vipSeconds(280,1)==60 && vipSeconds(45,10)==45);
    puts("PASS: 1152 DLC, switch and interval combinations, 10/5/1-minute timers, reset and reload.");
}
void run(){
    timers();
    Bonus bonus;
    Tier t[]={{0,0,1.f},{0,500,2.f},{0,1000,3.f}};
    assert(bonus.apply(1,t,3,3)==0 && t[2].factor==3.f);
    for (int factor : {5,10,20,20,5,10}) {
        assert(bonus.apply(1,t,3,factor)==1 && t[2].factor==float(factor));
        assert(t[0].factor==1.f && t[1].factor==2.f);
    }
    assert(bonus.apply(1,t,3,3)==2 && t[2].factor==3.f);
    assert(bonus.apply(1,t,3,3)==0);
    for (int invalid : {-1,0,1,4,15,30}) {
        assert(bonus.apply(1,t,3,invalid)==0 && t[2].factor==3.f);
        assert(bonus.apply(1,t,3,20)==1);
        assert(bonus.apply(1,t,3,invalid)==2 && t[2].factor==3.f);
    }
    for (float foreign : {4.f,5.f,10.f,20.f}) {
        t[2].factor=foreign;
        assert(bonus.apply(1,t,3,10)==-1 && t[2].factor==foreign);
        assert(bonus.apply(1,t,3,3)==0 && t[2].factor==foreign);
    }
    t[2].factor=3.f;assert(bonus.apply(1,t,3,20)==1);
    t[2].factor=5.f;assert(bonus.apply(1,t,3,10)==-1 && t[2].factor==5.f);
    t[2].factor=20.f;assert(bonus.apply(1,t,3,3)==0 && t[2].factor==20.f);
    t[2].factor=3.f;assert(bonus.apply(1,t,3,5)==1);
    assert(bonus.apply(2,t,3,3)==0 && t[2].factor==5.f);
    t[2].factor=3.f;t[1].distance=1000;
    assert(bonus.apply(2,t,3,10)==-1 && t[2].factor==3.f);
    puts("PASS: absolute x3/x5/x10/x20 rewards, reset, reload and foreign values.");
    build();
    auto check=[](int op,unsigned token=0){
        Bill bill;
        auto result=features::checked(op,Ptr(owner),Ptr(widget),token,bill);
        if(result==Ready && op==1) {
            assert(bill.count==3 && bill.units==9 && bill.total==90);
            features::quote.time-=600;
        }
        return result;
    };
    assert(check(0)==Ready);
    impl[0x154]=0;assert(check(0)==extras::Closed);impl[0x154]=1;
    impl[0x48]=0;assert(check(0)==extras::Closed);impl[0x48]=1;
    impl[0x100]=9;assert(check(0)==extras::Closed);impl[0x100]=8;
    money=89;assert(check(1)==Poor);money=90;
    owned=96;assert(check(1)==Full);owned=0;
    assert(check(1)==Ready);money=89;assert(check(2,features::quote.token)==Poor);money=90;
    assert(check(1)==Ready);prices[1]--;assert(check(2,features::quote.token)==Stale);prices[1]++;
    assert(check(1)==Ready);rows[2][0x20]--;assert(check(2,features::quote.token)==Stale);rows[2][0x20]++;
    assert(check(1)==Ready);features::quote.bill.day--;assert(check(2,features::quote.token)==Stale);
    assert(check(1)==Ready);features::quote.time-=16000;assert(check(2,features::quote.token)==Stale);
    assert(check(1)==Ready);auto token=features::quote.token;check(3);assert(check(2,token)==Stale);
    assert(check(1)==Ready);token=features::quote.token;
    assert(buys==0 && money==90);
    assert(check(2,token)==Bought && buys==3 && money==0 && features::quote.token==0);
    build();money=90;assert(check(2,token)==Stale && buys==3 && money==90);
}
}
int main(){run();puts("PASS: DLC bonus and restore, online-only bill, sold out/unlimited exclusions, funds, capacity, expiry, refresh, cancel and guarded checkout.");}
