"""Read every runtime source line. Compile Lua without running it. Report exact locations."""
import argparse
from collections import Counter
from hashlib import sha256
import json
from pathlib import Path
import re

from lupa.lua54 import LuaRuntime

from package import BAD_TEXT, MODS, ROOT, HELPERS

SOURCE = {".lua", ".cpp", ".h", ".hpp", ".inl", ".cs", ".manifest", ".ps1"}
DEPENDENCY = re.compile(r"""\b(?:require\s*(?:\(\s*)?|pcall\s*\(\s*require\s*,\s*)["']([\w.]+)["']""")
FORBIDDEN = re.compile(r"(?i)(?:[a-z]:[/\\](users|codexdata|codexprojects)[/\\]|^<<<<<<< |^>>>>>>> |^=======$|gh[pousr]_[0-9a-z]{30,}|github_pat_[0-9a-z_]{40,})")
SENSITIVE = re.compile(r"\b(?:io\.open|os\.(?:remove|rename)|package\.loadlib|RegisterKeyBind|hub\.(?:register|onApply|tick)|Process\.Start|WriteAllText|CreateFileW|MoveFileExW)\b")


def audit(root=ROOT):
    vm = LuaRuntime()
    compile_lua = vm.eval('function(source, path) local f,e=load(source,"@"..path,"t",{});return e end')
    records, errors = {}, []
    for folder in ("mods", "native"):
        base = root / folder
        for path in sorted(base.rglob("*")):
            rel = path.relative_to(root)
            if path.suffix not in SOURCE or "out" in rel.parts:
                continue
            key = rel.as_posix()
            raw = path.read_bytes()
            text = raw.decode("utf-8")
            mod = rel.parts[1]
            scripts = root / "mods" / mod / "Scripts"
            deps, sites = [], []
            if path.suffix == ".lua":
                problem = compile_lua(text, key)
                if problem:
                    errors.append(problem)
            lines = text.split("\n")
            if lines[-1] == "":
                lines.pop()
            for n, line in enumerate(lines, 1):
                if BAD_TEXT.search(line) or FORBIDDEN.search(line):
                    errors.append(f"{key}:{n} unexpected text, private path or conflict marker")
                if SENSITIVE.search(line):
                    sites.append(n)
                if path.suffix != ".lua" or line.lstrip().startswith("--"):
                    continue
                for name in DEPENDENCY.findall(line):
                    deps.append(name)
                    if name == "UEHelpers" or name.startswith(("modhub.", "mh.")):
                        continue
                    if (scripts / (name.replace(".", "/") + ".lua")).is_file():
                        continue
                    if name + ".dll" in HELPERS[mod]:
                        continue
                    errors.append(f"{key}:{n} missing local dependency {name}")
            records[key] = {"lines": len(lines), "sha256": sha256(raw).hexdigest(),
                            "dependencies": deps, "review_lines": sites}
    for shared, mods in [("game_language.lua", MODS), ("language_follow.lua", set(MODS)-{"SynthesisAssist"})]:
        if len({records[f"mods/{name}/Scripts/{shared}"]["sha256"] for name in mods}) != 1:
            errors.append(f"{shared} differs between mods")
    if errors:
        raise ValueError("\n".join(errors))
    return records


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--report", type=Path)
    args = parser.parse_args()
    result = audit()
    if args.report:
        args.report.write_text(json.dumps(result, indent=2) + "\n", encoding="utf-8")
    print(f"{len(result)} files, {sum(r['lines'] for r in result.values())} lines, "
          f"{sum(len(r['dependencies']) for r in result.values())} literal Lua dependencies")
    print(dict(Counter(Path(k).suffix for k in result)))
