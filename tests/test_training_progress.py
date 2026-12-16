"""Exercise the postgame proof against a synthetic save, without the game."""
from pathlib import Path
import re
import shutil
import subprocess
from tempfile import TemporaryDirectory
import unittest

from mod_paths import MAP_SCRIPTS, MODS


class TrainingProgressTests(unittest.TestCase):
    def test_only_postgame_field_variants_are_allowlisted(self):
        data = (MAP_SCRIPTS / "field_map_names.lua").read_text(encoding="utf-8")
        maps = {int(k): v for k, v in re.findall(r'\[(\d+)\]\s*=\s*"([^"]+)"', data)}
        self.assertEqual(set(maps), set(range(99)))
        self.assertEqual({k for k, v in maps.items() if v.endswith("クリア後")}, set(range(62, 80)))

    @unittest.skipUnless(shutil.which("cl") or shutil.which("g++"), "Requires x64 C++ compiler")
    def test_field_position_and_verified_history(self):
        with TemporaryDirectory() as tmp:
            source = Path(tmp) / "training_progress.cpp"
            source.write_text(FIXTURE, encoding="utf-8")
            exe = source.with_suffix(".exe")
            headers = str(MODS.parent / "native/SynthesisAssist")
            if shutil.which("cl"):
                cmd = ["cl", "/nologo", "/W4", "/WX", "/O2", "/EHsc", "/utf-8", "/std:c++17",
                       "/UNDEBUG", "/I" + headers, str(source), "/Fe:" + str(exe)]
            else:
                cmd = ["g++", "-std=c++17", "-Wall", "-Wextra", "-Werror", "-O2", "-I", headers,
                       str(source), "-o", str(exe)]
            subprocess.run(cmd, cwd=tmp, check=True, timeout=40)
            subprocess.run([exe], cwd=tmp, check=True, timeout=10)


FIXTURE = r"""
#include <cassert>
#include <cstdint>
#include <cstring>
using Ptr = uintptr_t;
constexpr Ptr saveAddr=0x10000, field=saveAddr+0x378, tree=field+0x60;
constexpr Ptr headAddr=saveAddr+0x400, root=headAddr+32, left=root+32, right=left+32;
unsigned char memory[0x500];
bool mutate=false;

template<class T> void put(Ptr p,T value) {
    assert(p>=saveAddr && p-saveAddr<=sizeof(memory)-sizeof(T));
    std::memcpy(memory+(p-saveAddr),&value,sizeof(T));
}
template<class T> bool read(Ptr p,T& out) {
    if (p<saveAddr || p-saveAddr>sizeof(memory)-sizeof(T)) return false;
    std::memcpy(&out,memory+(p-saveAddr),sizeof(T));
    if (mutate && p==right) put(tree+8,Ptr{2});
    return true;
}
#include "training_progress.inl"

void node(Ptr p,Ptr a,Ptr parent,Ptr b,int id) {
    put(p,a); put(p+8,parent); put(p+16,b);
    put(p+24,static_cast<unsigned char>(1));
    put(p+25,static_cast<unsigned char>(p==headAddr));
    put(p+28,id);
}
void history(int id=62) {
    put(field,2);
    put(tree,headAddr); put(tree+8,Ptr{3});
    node(headAddr,left,root,right,75); // Sentinel payload is never a visited map.
    node(root,left,headAddr,right,id);
    node(left,headAddr,root,headAddr,0);
    node(right,headAddr,root,headAddr,98);
}
int main() {
    static_assert(noexcept(trainingPostgame(saveAddr)));
    assert(!trainingPostgame(0) && !trainingPostgame(~Ptr{0}));
    for (int i=-1;i<=99;++i) {
        put(field,i);
        assert(trainingPostgame(saveAddr)==(i>=62 && i<=79));
    }
    for (int i=1;i<98;++i) {
        history(i);
        assert(trainingPostgame(saveAddr)==(i>=62 && i<=79));
    }
    history(80); put(left+28,62); assert(trainingPostgame(saveAddr));
    history(61); put(right+28,79); assert(trainingPostgame(saveAddr));
    history(); put(field,-1); assert(!trainingPostgame(saveAddr));
    history(); put(tree,Ptr{0}); assert(!trainingPostgame(saveAddr));
    history(); put(tree+8,Ptr{0}); assert(!trainingPostgame(saveAddr));
    history(); put(tree+8,Ptr{4}); assert(!trainingPostgame(saveAddr));
    history(); put(tree+8,Ptr{100}); assert(!trainingPostgame(saveAddr));
    history(); put(headAddr+25,0); assert(!trainingPostgame(saveAddr));
    history(); put(headAddr,root); assert(!trainingPostgame(saveAddr));
    history(); put(headAddr+16,root); assert(!trainingPostgame(saveAddr));
    history(); put(root+16,root); assert(!trainingPostgame(saveAddr));
    history(); put(root+16,saveAddr+0x1000); assert(!trainingPostgame(saveAddr));
    history(); put(root+16,~Ptr{0}); assert(!trainingPostgame(saveAddr));
    history(); put(right+8,left); assert(!trainingPostgame(saveAddr));
    history(); put(right+25,1); assert(!trainingPostgame(saveAddr));
    history(); put(right+28,62); assert(!trainingPostgame(saveAddr));
    history(); put(right+28,110); assert(!trainingPostgame(saveAddr));
    history(); put(left+28,75); assert(!trainingPostgame(saveAddr));
    history(); mutate=true; assert(!trainingPostgame(saveAddr));
}
"""


if __name__ == "__main__":
    unittest.main()
