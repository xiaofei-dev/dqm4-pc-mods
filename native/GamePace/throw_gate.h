#pragma once

struct ScoutButton {
    void* type;
    unsigned char down, pressed, released, repeat;
    float duration, repeatTime;
};

struct FieldThrowGate {
    bool pending = false;
    bool waitingForRelease = false;
    bool gaugePending = false;

    void phase(int value) {
        if (value >= 5) gaugePending = false;
        pending = value == 3 || value == 4 || (value < 3 && gaugePending);
    }

    // Observe releases even in the result window, but only modify copies that
    // the field command resolver or the meat-throw handler will consume.
    bool filter(ScoutButton& sample, bool fieldInput) {
        if (!sample.down && !sample.pressed) {
            bool discardRelease = fieldInput && sample.released && (pending || waitingForRelease);
            waitingForRelease = false;
            if (!discardRelease) return false;
        } else {
            if (!fieldInput || (!pending && !waitingForRelease)) return false;
            waitingForRelease = true;
        }
        sample.down = sample.pressed = sample.released = sample.repeat = 0;
        sample.duration = sample.repeatTime = 0;
        return true;
    }
};
