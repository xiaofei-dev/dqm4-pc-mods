"""Build or verify the three installable ZIPs using only the Python standard library."""
import argparse
from hashlib import sha256
import json
from pathlib import Path, PureWindowsPath
import re
import stat
from tempfile import NamedTemporaryFile
from zipfile import ZIP_DEFLATED, ZipFile, ZipInfo

ROOT = Path(__file__).resolve().parents[1]
INSTALL = "DragonQuestMonsters4/Binaries/Win64/ue4ss/Mods"
HUB_PAGE = "https://www.nexusmods.com/dragonquestmonstersthewitheredworld/mods/3"
MODS = {
    "GamePace": ("Game-Pace", "Scripts/pace_settings.lua"),
    "MinimapExplorer": ("Minimap-Explorer", "Scripts/main.lua"),
    "SynthesisAssist": ("Synthesis-Assist", "Scripts/main.lua"),
}
HELPERS = {
    "GamePace": {"scout_throw_guard_104.dll"},
    "MinimapExplorer": {"minimap_chest_rewards_v2.dll"},
    "SynthesisAssist": {"synthesis_backup.dll", "synthesis_controller.dll",
                        "synthesis_roster.dll", "synthesis_selection.dll", "synthesis_pad.dll"},
}
BAD_TEXT = re.compile(r"[\x00-\x08\x0b\x0c\x0e-\x1f\x7f-\x9f\ufffd\ufeff\u202a-\u202e]|ï¿½|â€|Ã[\x80-\xbf]")


def runtime_files(folder, mod):
    files = {}
    if folder.resolve() != folder.absolute():
        raise ValueError(f"Linked mod folder: {folder}")
    seen = set()
    # Use one archive order on Windows, Linux and macOS.
    for path in sorted(folder.rglob("*"), key=lambda p: PureWindowsPath(p.relative_to(folder))):
        if path.is_symlink() or getattr(path.lstat(), "st_file_attributes", 0) & stat.FILE_ATTRIBUTE_REPARSE_POINT:
            raise ValueError(f"Unexpected link: {path}")
        if not path.is_file():
            continue
        name = path.relative_to(folder).as_posix()
        if name.casefold() in seen:
            raise ValueError(f"Duplicate Windows path: {name}")
        seen.add(name.casefold())
        script = re.fullmatch(r"Scripts/[A-Za-z0-9_-]+\.(?:lua|dll|png)", name)
        tempo = mod == "GamePace" and re.fullmatch(r"Scripts/tempo/(battle|doors|encounter)\.lua", name)
        icon = mod == "MinimapExplorer" and re.fullmatch(r"Icons/[A-Za-z0-9_-]+\.png", name)
        if name != "enabled.txt" and not script and not icon and not tempo:
            raise ValueError(f"Unexpected runtime file: {name}")
        data = path.read_bytes()
        if name == "enabled.txt" and data:
            raise ValueError(f"Nonempty loader flag: {path}")
        if path.suffix == ".lua":
            text = data.decode("utf-8")
            match = BAD_TEXT.search(text)
            if match or not text.strip():
                line = text.count("\n", 0, match.start()) + 1 if match else 1
                raise ValueError(f"Check Lua encoding or empty source at {name}:{line}")
        files[name] = data
    if {name for name in files if name.endswith(".dll")} != {"Scripts/" + n for n in HELPERS[mod]}:
        raise ValueError(f"Missing or unexpected native helper for {mod}")
    return {f"{INSTALL}/{mod}/{name}": data for name, data in files.items()}


def release_identity(mod, files):
    prefix = f"{INSTALL}/{mod}/"
    settings = files.get(prefix + MODS[mod][1], b"").decode("utf-8")
    main = files.get(prefix + "Scripts/main.lua", b"").decode("utf-8")
    version = re.search(r'\bversion\s*=\s*"([0-9]+\.[0-9]+\.[0-9]+)"', settings)
    if not version or prefix + "enabled.txt" not in files or not main:
        raise ValueError(f"Incomplete runtime: {mod}")
    # Read the same identity that users can find in their startup log.
    tags = re.findall(rf'^(?:print\("\[{mod}\] |log\(")(\d+\.\d+\.\d+) build ([0-9]{{3}}) ', main, re.M)
    if len(tags) != 1 or tags[0][0] != version[1]:
        raise ValueError(f"Check startup build and Mod Hub version for {mod}")
    return tags[0]


def record_archive(mod, version, build, output, count, verify):
    path = ROOT / "build" / "manifests" / f"{output.stem}-build-{build}.json"
    data = {"mod": mod, "version": version, "build": build, "archive": output.name,
            "files": count, "sha256": sha256(output.read_bytes()).hexdigest()}
    if verify:
        # A fresh checkout contains the ZIPs but no local build history.
        if path.exists() and json.loads(path.read_text("utf-8")) != data:
            raise ValueError(f"Archive does not match its local build manifest: {path.name}")
    else:
        path.parent.mkdir(parents=True, exist_ok=True)
        with NamedTemporaryFile(dir=path.parent, delete=False) as tmp:
            staged = Path(tmp.name)
        try:
            staged.write_bytes((json.dumps(data, indent=2) + "\n").encode("utf-8"))
            staged.replace(path)
        finally:
            staged.unlink(missing_ok=True)
    print(f"{output.name}: {count} files verified | build {build} | SHA-256 {data['sha256']}")


def package(mod, verify):
    files = runtime_files(ROOT / "mods" / mod, mod)
    version, build = release_identity(mod, files)
    # Include the actual source of the GitHub guide, never a second hand-edited copy.
    guide = ROOT / "docs" / (MODS[mod][0].lower() + ".md")
    if guide.is_symlink() or guide.resolve() != guide.absolute():
        raise ValueError(f"Linked guide: {guide}")
    data = guide.read_bytes()
    text = data.decode("utf-8")
    tags = re.findall(r"\b(\d+\.\d+\.\d+) (?:· )?[Bb]uild (\d{3})\b", text)
    if tags != [(version, build)] or BAD_TEXT.search(text) or "## Installation" not in text:
        raise ValueError(f"Check installation guide, encoding and build for {mod}")
    if (f"]({HUB_PAGE})" not in text or "github.com/xiaofei-dev/dqm4-mods" in text.lower()
            or f"{INSTALL}/{mod}/Scripts/main.lua" not in text):
        raise ValueError(f"Check public Mod Hub link and standalone install path in the guide for {mod}")
    files[f"{INSTALL}/{mod}/GUIDE.md"] = data
    output = ROOT / "packages" / f"{MODS[mod][0]}-{version}.zip"
    if not verify:
        output.parent.mkdir(parents=True, exist_ok=True)
        with NamedTemporaryFile(dir=output.parent, delete=False) as tmp:
            staged = Path(tmp.name)
        try:
            with ZipFile(staged, "w") as archive:
                for name, content in files.items():
                    info = ZipInfo(name)
                    info.create_system = 3
                    info.external_attr = 0o100644 << 16
                    archive.writestr(info, content, compress_type=ZIP_DEFLATED)
            verify_archive(staged, files)
            staged.replace(output)
        finally:
            staged.unlink(missing_ok=True)
    else:
        verify_archive(output, files)
    record_archive(mod, version, build, output, len(files), verify)
    return output, version, build


def verify_archive(output, files):
    with ZipFile(output) as archive:
        for info in archive.infolist():
            if (info.filename not in files or info.file_size != len(files[info.filename])
                    or stat.S_IFMT(info.external_attr >> 16) not in (0, stat.S_IFREG)
                    or info.flag_bits & 1):
                raise ValueError(f"Unexpected archive entry: {info.filename}")
        if sorted(archive.namelist()) != sorted(files) or any(archive.read(n) != b for n, b in files.items()):
            raise ValueError(f"Archive does not match runtime: {output.name}")


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--mod", choices=MODS, help="build or verify one independent download")
    parser.add_argument("--verify", action="store_true", help="check existing ZIPs without rebuilding")
    args = parser.parse_args()
    for name in ([args.mod] if args.mod else MODS):
        package(name, args.verify)
