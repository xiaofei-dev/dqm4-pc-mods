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
        const auto group=g ? P::Reserve : P::Party;
        for (U64 parent:{41,42}) {
            before.slots[g][s]=parent;
            assert(birthPlacement(before,before,41,42,false,0)==P::Ranch);
            assert(birthPlacement(before,after,41,42,false,99)==group);
            assert(birthPlacement(before,after,41,42,true,99)==P::Invalid);
            assert(birthPlacement(before,after,41,42,false,0)==P::Invalid);
            assert(birthPlacement(before,after,41,42,false,98)==P::Invalid);
            Team left=before;
            left.slots[g][s]=0;
            assert(birthPlacement(before,left,41,42,false,99)==P::Ranch);
            assert(birthPlacement(before,left,41,42,true,99)==P::Invalid);
            for (int next=s+1;next<4;++next) left.slots[g][next-1]=left.slots[g][next];
            left.slots[g][3]=0;
            assert(birthPlacement(before,left,41,42,false,99)==P::Ranch);
            assert(birthPlacement(before,left,41,42,false,0)==P::Ranch);
            left.slots[g][3]=99;
            assert(birthPlacement(before,left,41,42,false,99)==group);
            assert(birthPlacement(before,left,41,42,true,99)==P::Invalid);
        }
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
    const Team both{{{1,2,3,4},{41,6,42,8}}};
    const auto test=[&](const Team& after,P result) {
        assert(birthPlacement(both,after,41,42,false,99)==result);
        assert(birthPlacement(both,after,41,42,true,99)==P::Invalid);
    };
    test({{{1,2,3,4},{0,6,0,8}}},P::Ranch);
    test({{{1,2,3,4},{6,8,0,0}}},P::Ranch);
    test({{{1,2,3,4},{6,99,8,0}}},P::Reserve); // fill then compact
    test({{{1,2,3,4},{6,8,99,0}}},P::Reserve); // compact then fill
    test({{{1,2,3,4},{8,6,99,0}}},P::Invalid); // reordered
    test({{{1,2,3,4},{6,0,8,0}}},P::Invalid); // arbitrary gaps
    test({{{1,2,3,4},{6,8,9,0}}},P::Invalid); // foreign UID
    test({{{1,2,3,4},{6,99,0,0}}},P::Invalid); // missing survivor
    test({{{1,2,3,4},{6,8,6,0}}},P::Invalid); // duplicate survivor
    test({{{1,2,3,4},{6,8,1,0}}},P::Invalid); // duplicate across groups
    test({{{1,2,3,4},{6,8,99,99}}},P::Invalid);
    test({{{1,2,3,6},{4,8,99,0}}},P::Invalid); // group transfer
    test({{{1,2,4,3},{6,8,99,0}}},P::Invalid); // unrelated swap
    const Team split{{{1,41,3,4},{5,42,7,8}}};
    assert(birthPlacement(split,{{{1,3,4,0},{5,7,8,99}}},41,42,false,99)==P::Reserve);
    assert(birthPlacement(split,{{{1,3,4,42},{5,7,8,99}}},41,42,false,99)==P::Invalid);
    const Team holes{{{0,2,3,4},{5,0,41,8}}};
    assert(birthPlacement(holes,{{{99,2,3,4},{5,8,0,0}}},41,42,false,99)==P::Party);
    assert(birthPlacement(holes,{{{2,3,4,99},{5,8,0,0}}},41,42,false,99)==P::Invalid);
    assert(birthPlacement(holes,{{{0,2,3,4},{5,8,0,41}}},41,42,false,99)==P::Invalid);
    const Team duplicate{{{1,2,3,4},{5,41,41,8}}};
    assert(birthPlacement(duplicate,{{{1,2,3,4},{5,8,0,0}}},41,42,false,99)==P::Invalid);
    assert(birthPlacement(both,both,41,42,false,41)==P::Invalid);
    assert(birthPlacement(both,both,41,41,false,99)==P::Invalid);
}
