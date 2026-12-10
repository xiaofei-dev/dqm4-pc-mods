#include <cassert>
#include <initializer_list>
#include "throw_gate.h"

int main() {
    FieldThrowGate gate;
    ScoutButton press{nullptr, 1, 1, 0, 0, 0, 0};
    ScoutButton hold{nullptr, 1, 0, 0, 1, 0.3f, 0.1f};
    ScoutButton release{nullptr, 0, 0, 1, 0, 0, 0};
    auto sample = press;
    gate.phase(2);
    assert(!gate.filter(sample, true) && sample.pressed);
    for (int phase : {3, 4, 4, 4}) {
        gate.phase(phase);
        sample = press;
        assert(gate.filter(sample, true) && !sample.down && !sample.pressed);
        sample = press;
        assert(!gate.filter(sample, false) && sample.pressed);
    }
    gate.phase(5);
    sample = press;
    assert(!gate.filter(sample, false) && sample.pressed); // recruitment UI
    gate.phase(2);
    sample = hold;
    assert(gate.filter(sample, true) && !sample.repeat); // no buffered second throw
    sample = release;
    gate.filter(sample, true);
    sample = press;
    assert(!gate.filter(sample, true) && sample.pressed);
    gate.phase(4);
    sample = press;
    gate.filter(sample, true);
    sample = release;
    assert(!gate.filter(sample, false) && sample.released); // released in UI
    gate.phase(7);
    sample = press;
    assert(!gate.filter(sample, true) && sample.pressed); // failure recovery
    gate.phase(4);
    gate.gaugePending = true;
    gate.phase(2); // early re-aim while the old live gauge is between flashes
    sample = press;
    assert(gate.filter(sample, true) && !sample.pressed);
    gate.gaugePending = false;
    gate.phase(2);
    sample = release;
    gate.filter(sample, true);
    sample = press;
    assert(!gate.filter(sample, true));
}
