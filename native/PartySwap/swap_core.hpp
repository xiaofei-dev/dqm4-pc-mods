#pragma once
#include <algorithm>
#include <array>
#include <cstddef>
#include <cstdint>
#include <utility>

namespace party {
using Ptr = std::uintptr_t;
using Byte = std::uint8_t;
using Tick = std::uint64_t;
enum Mode : int { Field=1, Menu=2, Battle=3 };
enum Result : int {
    Accepted=1, Finished=2, Declined=-1, NotReady=-2, Changed=-3,
    Empty=-4, Invalid=-5, Unsupported=-6, Busy=-7, Unverified=-8, Fault=-9,
    RefreshFailed=-10
};

// The game's native roster uses four shared references per row. Treat both
// the object and its owner as opaque, including any padding for large units.
struct Slot {
    Ptr object, owner;
    bool operator==(const Slot&) const = default;
};
using Row = std::array<Slot,4>;
struct Party {
    Row front, back;
    std::uint32_t mode, padding;
    Ptr context;
    bool same(const Party& other) const {
        return front==other.front && back==other.back &&
               mode==other.mode && context==other.context;
    }
    Party exchanged() const {
        Party next=*this;
        std::swap(next.front, next.back);
        return next;
    }
    int check() const {
        const auto any=[](const Row& row) {
            return std::any_of(row.begin(),row.end(),[](Slot s){return s.object!=0;});
        };
        if (!any(front) || !any(back)) return Empty;
        for (auto a:front)
            for (auto b:back)
                if (a.object && a.object==b.object) return Invalid;
        return Accepted;
    }
};
static_assert(sizeof(Party)==0x90 && offsetof(Party,back)==0x40 &&
              offsetof(Party,context)==0x88);

}
