"""Check the release against the local, unmodified PC executable and UE4SS exports."""
import hashlib, sys, zipfile, re, struct
from pathlib import Path
import pefile
root=Path(__file__).resolve().parents[2]
game=Path(sys.argv[1])
sys.path.insert(0, str(root / "tools"))
from package import archive_name, package
release=root/"packages"/archive_name("Party-Swap", "1.1.12")
prefix="DragonQuestMonsters4/Binaries/Win64/ue4ss/Mods/PartySwap/"
with zipfile.ZipFile(release) as z:
    assert z.testzip() is None
    assert package("PartySwap", verify=True)[0] == release
    with zipfile.ZipFile(root/"packages"/archive_name("DQM4Launcher-Optional", "1.1.12")) as picker:
        assert sorted(picker.namelist())==["DQM4Launcher-README.txt", "DQM4Launcher.exe"]
        assert "DQM4_LAUNCHER_ACTIVE".encode("utf-16-le") in picker.read("DQM4Launcher.exe")
        assert b"--steam %command%" in picker.read("DQM4Launcher-README.txt")
    print("PASS: matching mod and separate optional launcher")
    dll=pefile.PE(data=z.read(prefix+"Scripts/party_swap_117.dll"))
assert dll.FILE_HEADER.Machine==0x8664
assert {s.name for s in dll.DIRECTORY_ENTRY_EXPORT.symbols}=={b"luaopen_party_swap"}
host=pefile.PE(str(game/"ue4ss/UE4SS.dll"),fast_load=True)
host.parse_data_directories(directories=[0])
exports={s.name for s in host.DIRECTORY_ENTRY_EXPORT.symbols}
need=next(e.imports for e in dll.DIRECTORY_ENTRY_IMPORT if e.dll.lower()==b"ue4ss.dll")
assert all(i.name in exports for i in need)
print("PASS: ZIP scope and contents, x64, %d matching UE4SS imports"%len(need))
pe=pefile.PE(str(game/"DragonQuestMonsters4-Win64-Shipping.exe"),fast_load=True)
def word(rva,size=4,signed=False):
    return int.from_bytes(pe.get_data(rva,size),"little",signed=signed)
pe.parse_data_directories(directories=[13])
reader=next(symbol for obj in pe.DIRECTORY_ENTRY_DELAY_IMPORT if obj.dll.lower()==b"xinput1_4.dll"
            for symbol in obj.imports if symbol.name==b"XInputGetState")
assert reader.address-pe.OPTIONAL_HEADER.ImageBase==0xace06c0
assert word(0x7bdb004,2)==0x25ff and 0x7bdb00a+word(0x7bdb006)==0xace06c0
assert word(0xace06c0,8)-pe.OPTIONAL_HEADER.ImageBase==0x7bdb083
for ref in [0x79f2438,0x79f2481,0x79f24ca,0x79f2513]:
    assert word(ref,1)==0xe8 and ref+5+word(ref+1,signed=True)==0x7bdb004
print("PASS: game's XInput reader, original delay slot and all four call sites")
assert pe.FILE_HEADER.TimeDateStamp==0x6aec8094 and pe.OPTIONAL_HEADER.SizeOfImage==0x25b6b000
assert all(word(addr)==0x245c8948 for addr in (0x59c4b00,0x5d50e50))
for slot,func in {0x9770a58:0x5d5a040,0x96642b0:0x5b328c0,0x93d62b0:0x5956dd0,
                  0x9932740:0x5d64940,0x9934378:0x453aeb0,0x93d62d8:0x5956cb0,
                  0x93d6108:0x594bde0}.items():
    assert word(slot,8)==pe.OPTIONAL_HEADER.ImageBase+func
for at,target in {
    0x5b11159:0x5af7020,0x5b111ad:0x5b12630,0x5b12715:0x5d5acc0,
    0x5b41aa7:0x5b34e10,0x5b351b7:0x5d5acc0,0x594bf47:0x5d5acc0,
    0x5d5adc3:0x5d42970,0x5d42cac:0x59c4b00,0x5d64c16:0x5d50e50,
    0x5d64cdb:0x59c4b00,0x5d64ce3:0x587a740,0x5956e35:0x5ba97e0,
    0x5d64a7c:0x5c04420,0x5955314:0x5c04420,0x5b12681:0x5c04420
}.items():
    assert word(at,1)==0xe8 and at+5+word(at+1,signed=True)==target,hex(at)
assert word(0x5d50e5a)==0xf8898b48 and word(0x453aeb0,5)==0xc308418d48
assert word(0x5d4c95f)==0x014890ff and word(0x5d50ee2)==0x000143c6
assert word(0x5c6cf30)==0x28ec8348 and word(0x587a740)==0x83485340
assert word(0x58971f2,7)==0x000002e0818b48 and word(0x5d64ce3)==0xb15a58e8
assert word(0x5b126f7,7)==0x00000278c18148 and word(0x5b126fe,5)==0x10ff018b48
for at,target in {0x5d50e6f:0x5884840,0x5d50e7a:0x588f7f0,0x5d50ec3:0x5882430,
                  0x587a755:0x5c6cf30,0x587a765:0x58970d0,0x587a77b:0x587a900,
                  0x5abaa28:0x587a740}.items():
    assert word(at,1)==(0xe9 if at==0x587a77b else 0xe8) and at+5+word(at+1,signed=True)==target,hex(at)
print("PASS: field roster getter, validator receiver + candidate row checks and team synchronization routine.")
assert word(0x5b12bda)==0xe80e578d and word(0x5b12bdd,8)==0x8b4890fffa3e3ee8
assert word(0x5aa6668+13*4)==0x5aa63de and word(0x5aa6668+8*4)==0x5aa6161
for at,target in {0x5b12bdd:0x5ab6a20,0x5ac1eee:0x5ab6a20,0x5aba838:0x5aa5ef0,
                  0x5aa63f5:0x54ef820,0x5aa6178:0x54ee7e0,0x5aaf489:0x5aa7b50,
                  0x5aa7b79:0x5884840,0x5ab1f82:0x5ab6a20}.items():
    assert word(at,1)==0xe8 and at+5+word(at+1,signed=True)==target,hex(at)
for at,expected in [(0x54ef866,"LevelFieldState_ChangeCharacter"),(0x54ee826,"LevelFieldState_Playable")]:
    rva=at+7+word(at+3,signed=True)
    encoded=(expected+"\0").encode("utf-16-le")
    assert pe.get_data(rva,len(encoded))==encoded
assert word(0x94a5c98,8)-pe.OPTIONAL_HEADER.ImageBase==0x5aaf440
assert word(0x94a5ca0,8)-pe.OPTIONAL_HEADER.ImageBase==0x5ab1690
print("PASS: native field action, state queue, Playable / ChangeCharacter class names, comparison and return path.")
assert word(0x5b12676)==0x1d and word(0x5955308)==0x2c and word(0x5d64a71)==0x31
assert word(0x5955284+3*4)==0x5955137 and word(0x595a9bc+5*4)==0x595a8ed
assert word(0x59575cc+6*4)==0x5957032
print("PASS: PE version, 7 virtual methods, 15 native call sites, 3 shortcuts and 3 dispatch states.")
for call,target in {
    0x59ddda7:0x578c010,0x59e0f17:0x578c010,
    0x5e375d8:0x588fb40,0x5e375e3:0x5cf4f60,0x5e376a4:0x5ced7f0,
    0x5e49819:0x588e270,0x5e49afa:0x5566ae0,0x5e49b09:0x1267f70,
    0x5e387af:0x465fc60,0x5e48c4e:0x5e3e990,0x5e3eb22:0x5e4a4c0
}.items():
    assert word(call,1)==0xe8 and call+5+word(call+1,signed=True)==target,hex(call)
source=(root/"native/PartySwap/game_extras.hpp").read_text(encoding="utf-8")
signatures=re.findall(r'read<Ptr>\(base,(0x\w+)\)==(0x[0-9a-f]+)ull',source)
assert len(signatures)>=16
for at,expected in signatures:
    assert word(int(at,16),8)==int(expected,16),at
for at,value in [(0x98fd5f8,1800.0),(0x836fb18,0.5),(0x83836d0,3600.0),(0x83836a8,1.0/60)]:
    assert struct.unpack("<d",pe.get_data(at,8))[0]==value
for at,target in [(0x5bad97f,0x5bacfa0),(0x5bad98d,0x5bacb50),(0x5bad996,0x5883120),
                  (0x5ad4602,0x5bac930),(0x5ad4612,0x5884430),(0x5ad68f9,0x58845a0),
                  (0x5ad68e4,0x5883220),(0x5ad68ec,0x5890460),(0x5cf39e9,0x5acc210),
                  (0x5cf3c6b,0x5baca00),(0x5bfac46,0x5bad970)]:
    assert word(at,1)==0xe8 and at+5+word(at+1,signed=True)==target,hex(at)
for at,label in [(0x9922710,"SpectacleRingIntervalMinute"),(0x9922748,"SafariParkIntervalMinute")]:
    assert pe.get_data(at,len(label)*2)==label.encode('utf-16-le')
for addr,expected in [(0x8f9ce00,"モンスター探検隊"),(0x8f9ce28,"サファリパーク"),(0x8f9ce50,"スペクタクルリング")]:
    assert expected.encode("utf-8") in pe.get_data(addr,48)
print("PASS: DLC checks and timer layout, both interval labels, clock, cooldown readers and writers")
assert 0x578c017+word(0x578c013,signed=True)==0xabf6698
assert word(0x578c057)==0x100f41f3 and word(0x5e46d8c+8*4)==0x5e45d2a
for slot,target in {0x993f3d8:0x5e459a0,0x993f0b8:0x5e393a0,0x993f0c0:0x5e34120,
                    0x993f228:0x5e39f90,0x993f270:0x5e33d80,0x993f278:0x5e41a70}.items():
    assert word(slot,8)==pe.OPTIONAL_HEADER.ImageBase+target
print("PASS: expedition reward lookup + display, online shop provider, gold wallet, checkout and refresh paths.")
print("SHA256",hashlib.sha256(release.read_bytes()).hexdigest())
