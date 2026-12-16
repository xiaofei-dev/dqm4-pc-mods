#pragma once
#include "swap_core.hpp"
#include <limits>
#include <cmath>

namespace party::extras {
// Bits follow the game's active content IDs. The Mole dungeon has no option.
enum Feature : int { Marathon=1, Vip=2, Ring=4, All=Marathon|Vip|Ring };
inline int effective(int requested,int available) {
    return available<0 ? 0 : requested & available & All;
}

constexpr double OriginalWait=1800.0;
struct Cooldowns { int ringMinutes,vipMinutes; };
constexpr double waitSeconds(int minutes) {
    return minutes==10 || minutes==5 || minutes==1 ? minutes*60.0 : OriginalWait;
}

// The ring uses a positive playtime stamp. Never change playtime or the
// effect itself. A reloaded save can already contain a shortened timer.
inline double ringStamp(double now,double stamp,int minutes) {
    const double wait=waitSeconds(minutes);
    if (wait==OriginalWait || !std::isfinite(now) || !std::isfinite(stamp) || stamp<=0 || now<stamp) return stamp;
    const double left=OriginalWait-(now-stamp);
    if (left<=wait) return stamp;
    // Credit only the difference from the shortest possible previous tier.
    // Otherwise clicking through 10 -> 5 -> 1 could instantly finish a new use.
    const double prior=left<=300.0 ? 300.0 : left<=600.0 ? 600.0 : OriginalWait;
    const double credit=prior-wait;
    if (left<=credit) return 0.0;
    // A non-positive stamp means ready. For a young profile, wait until the
    // selected interval has elapsed rather than storing a negative stamp.
    return stamp>credit ? stamp-credit : stamp;
}
inline double vipSeconds(double left,int minutes) {
    const double wait=waitSeconds(minutes);
    // The ordinary park starts at 3600. Never edit that initial duration.
    if (!(left>wait && left<=OriginalWait)) return left;
    // Preserve the fraction elapsed before the first poll on a new run.
    // For an existing countdown cap the remainder without piling up credits.
    return left>=OriginalWait-2.0 ? left-(OriginalWait-wait) : wait;
}
inline int shorten(int flags,Cooldowns choices,double now,double& stamp,double& park) {
    int changed=0;
    if (flags&Ring) {
        const double value=ringStamp(now,stamp,choices.ringMinutes);
        if (value<stamp) {stamp=value;changed|=Ring;}
    }
    if (flags&Vip) {
        const double value=vipSeconds(park,choices.vipMinutes);
        if (value<park) {park=value;changed|=Vip;}
    }
    return changed;
}

// Finite stock is an optional count. Absence is unlimited, zero is sold out.
enum Result : int { Ready=1, Bought=2, NoStock=3, Poor=4, Full=5, Stale=6,
    Unknown=7, Interrupted=8, Closed=9 };
struct Line {
    int kind{},id{},sku{},units{},price{},held{},cap{};
    bool operator==(const Line&) const=default;
};
struct Bill {
    static constexpr int Max=192;
    Ptr owner{},impl{},provider{},widget{};
    unsigned day{};
    int money{},count{},units{},total{};
    std::array<Line,Max> lines{};
    bool operator==(const Bill&) const=default;
    Result add(Line x) {
        if (!x.units) return Ready;
        if (count>=Max || x.units<0 || x.price<0 || x.held<0 || x.cap<1 ||
            x.units>9999 || x.cap>99999 || x.kind<1 || x.kind>2 || x.id<0) return Unknown;
        int owned=x.held;
        for(int j=0;j<count;++j) {
            const auto& other=lines[j];
            if (x.kind==other.kind && (x.kind==2 || x.id==other.id)) {
                if (x.id==other.id && x.sku==other.sku) return Unknown;
                owned+=other.units;
            }
        }
        if (x.units>x.cap-owned) return Full;
        const auto cost=std::int64_t(x.price)*x.units+total;
        if (cost>(std::numeric_limits<int>::max)()) return Unknown;
        total=int(cost);
        units+=x.units;
        lines[count++]=x;
        return Ready;
    }
    Result check() const {
        if (money<0) return Unknown;
        if (!count) return NoStock;
        return total>money ? Poor : Ready;
    }
};
struct Quote {
    Bill bill{};
    Tick time{};
    unsigned serial{},token{};
    void cancel(){token=0;}
    Result propose(const Bill& next,Tick now) {
        cancel();
        auto result=next.check();
        if (result==Ready) {
            bill=next;
            time=now;
            if (++serial==0) ++serial;
            token=serial;
        }
        return result;
    }
    Result confirm(const Bill& latest,Tick now,unsigned key) {
        const unsigned expected=std::exchange(token,0u);
        if (!key || key!=expected || now<time || now-time<500 || now-time>15000) return Stale;
        if (latest.check()==Poor) return Poor;
        if (latest!=bill) return Stale;
        return latest.check();
    }
};

// The minigame looks up the last distance tier reached. Keep every other
// tier intact. Never retain a pointer for dereference across table reloads.
struct Tier {std::uint64_t reserved;int distance;float factor;};
static_assert(sizeof(Tier)==16);
struct Bonus {
    Ptr owner{},address{};
    int distance{};
    float applied{};
    int apply(Ptr table,Tier* rows,int n,int multiplier) {
        if (!rows || n<1 || n>128) return 0;
        auto& last=rows[n-1];
        const auto current=Ptr(&last);
        const bool on=multiplier==5 || multiplier==10 || multiplier==20;
        // Restore or switch only a value we wrote on this exact row. Never
        // compound multipliers or take over another mod's non-vanilla tier.
        if (owner && owner==table && address==current && distance==last.distance && last.factor==applied) {
            if (on) {
                if (applied!=float(multiplier)) last.factor=applied=float(multiplier);
                return 1;
            }
            last.factor=3.0f;
            owner=address=0;
            return 2;
        }
        owner=address=0;
        if (!on) return 0;
        if (!table || last.distance<0 || last.factor!=3.0f) return -1;
        for(int j=0;j<n-1;++j) {
            if (rows[j].distance>=rows[j+1].distance || !(rows[j].factor>0 && rows[j].factor<=3.0f)) return -1;
        }
        owner=table;address=current;distance=last.distance;
        last.factor=applied=float(multiplier);
        return 1;
    }
};
}
