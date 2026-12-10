// Read-only. Include alongside roster.cpp's guarded copy/read helpers.
#pragma once

template<size_t N>
bool matingSignature(Ptr address,const char (&expected)[N]) {
    unsigned char bytes[N-1]{};
    return copy(address,bytes,sizeof(bytes)) && !std::memcmp(bytes,expected,sizeof(bytes));
}

// The game's own name and placement branches consult the same eight-byte
// option block. Check both call sites and the getter chain before using the
// offsets. These are native settings, not reflected UObject properties.
bool supportedMatingOptions(Ptr base) {
    return base &&
        matingSignature(base+0x5a8770a,"\xe8\x31\xb9\xdf\xff\x80\x78\x03\x00\x74\x61") &&
        matingSignature(base+0x5a9704d,"\xe8\xee\xbf\xde\xff\x80\x78\x07\x00\x0f\x85\xa1\x00\x00\x00") &&
        matingSignature(base+0x5883040,"\x48\x83\xec\x28\xe8\xe7\x9e\x3e\x00\x48\x8b\x00\x48\x83\xc0\x6c\x48\x83\xc4\x28\xc3") &&
        matingSignature(base+0x5c6cf30,"\x48\x83\xec\x28\xe8\xe7\xf9\xf3\xff\x48\x8b\xc8\x48\x83\xc4\x28\xe9\xdb\xad\xf4\xff") &&
        matingSignature(base+0x5bb7d20,"\x48\x8d\x81\xc0\x05\x00\x00\xc3");
}

const char* readMatingOptions(Ptr base,bool gameThread,char (&wire)[2]) {
    if (!gameThread) return "mating settings require the game thread";
    if (!supportedMatingOptions(base)) return "unsupported mating settings layout";
    Ptr game{},system{},save{};
    if (!read(base+0xaffa648,game) || !game || game>UINTPTR_MAX-0x5c8 ||
        !read(game+0x5c8,save) || !save) return "no active save";
    uint8_t options[8]{};
    if (!read(game+0x5c0,system) || !system || system>UINTPTR_MAX-0x6c ||
        !read(system+0x6c,options)) return "mating settings unavailable";
    // Scout attack, field scout, hatching and mating, in that order, for
    // nickname skipping and then automatic placement. Only mating matters.
    if (options[3]>1 || options[7]>1) return "invalid mating settings";
    wire[0]=char('0'+options[3]);
    wire[1]=char('0'+options[7]);
    return nullptr;
}
