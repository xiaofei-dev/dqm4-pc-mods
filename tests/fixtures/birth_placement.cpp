#include <cassert>
#include <cstdint>
#include <string_view>
#include <unordered_set>

using U64=std::uint64_t;
struct Team { U64 slots[2][4]; };
#include "birth_identity.hpp"

int main() {
    using P=BirthPlacement;
    const std::unordered_set<U64> roster{1,2,3,4,5,6,7,8,41,42};
    assert(uniqueBirth(roster,{1,2,3,4,5,6,7,8,99},41,42,99));
    assert(!uniqueBirth(roster,{1,2,3,4,5,6,7,9,99},41,42,99));
    assert(!uniqueBirth(roster,{1,2,3,4,5,6,7,8,41},41,42,99));
    const Team full{{{1,2,3,4},{5,6,7,8}}};
    assert(birthPlacement(full,full,41,42,true,99)==P::Ranch);
    assert(!birthCompletion(P::Invalid));
    for (int i=0;i<8;++i) {
        const int g=i/4,s=i%4;
        Team before=full,after=full;
        after.slots[g][s]=99;
        assert(birthPlacement(full,after,41,42,true,99)==P::Invalid); // replaced member
        assert(birthPlacement(after,after,41,42,true,99)==P::Invalid); // old UID
        before.slots[g][s]=0;
        assert(birthPlacement(before,before,41,42,true,0)==P::Ranch); // pending UID
        assert(birthPlacement(before,after,41,42,true,0)==P::Invalid);
        const auto ok=birthPlacement(before,after,41,42,true,99);
        assert(ok==(g?P::Reserve:P::Party));
        assert(std::string_view(birthCompletion(ok))==(g?"birth_finished_reserve":"birth_finished_party"));
        assert(birthPlacement(before,after,41,42,true,98)==P::Invalid);
        after.slots[1-g][s]=0;
        assert(birthPlacement(before,after,41,42,true,99)==P::Invalid); // lost another member
        before.slots[1-g][s]=0;
        after.slots[1-g][s]=99;
        assert(birthPlacement(before,after,41,42,true,99)==P::Invalid); // duplicate
        after.slots[1-g][s]=42;
        assert(birthPlacement(before,after,41,42,true,99)==P::Invalid); // protected parent
        before.slots[1-g][s]=42;
        assert(birthPlacement(before,after,41,42,true,99)==P::Invalid);
        after.slots[1-g][s]=0;
        assert(birthPlacement(before,after,41,42,true,99)==P::Invalid);
        assert(birthPlacement(before,after,41,42,false,99)==ok);
    }
}
