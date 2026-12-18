"""Build or verify each installable ZIP independently with the standard library."""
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
    "PartySwap": ("Party-Swap", "Scripts/main.lua"),
}
HELPERS = {
    "GamePace": {"scout_throw_guard_104.dll"},
    "PartySwap": {"party_swap_117.dll"},
    "MinimapExplorer": {"minimap_chest_rewards_v2.dll"},
    "SynthesisAssist": {"synthesis_backup.dll", "synthesis_controller.dll",
                        "synthesis_roster.dll", "synthesis_selection.dll", "synthesis_pad.dll"},
}
BAD_TEXT = re.compile(r"[\x00-\x08\x0b\x0c\x0e-\x1f\x7f-\x9f\ufffd\ufeff\u202a-\u202e]|ï¿½|â€|Ã[\x80-\xbf]")


# A new runtime version automatically returns to its usual archive name.
DOC_REVISIONS = {
    ("Party-Swap", "1.1.12"): 1,
    ("DQM4Launcher-Optional", "1.1.12"): 1,
}


def archive_name(stem, version):
    revision = DOC_REVISIONS.get((stem, version))
    suffix = f"-docs.{revision}" if revision else ""
    return f"{stem}-{version}{suffix}.zip"


def check_manual(path, text):
    if BAD_TEXT.search(text):
        raise ValueError(f"Check documentation encoding: {path}")
    # Catch accidental copies from East Asian translations. Review other
    # languages manually. Runtime localization data stays outside this check.
    match = re.search(r"[\u3040-\u30ff\u3400-\u9fff\uac00-\ud7af\uf900-\ufaff]", text)
    if match:
        line = text.count("\n", 0, match.start()) + 1
        raise ValueError(f"{path}:{line}: use English for documentation")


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
    check_manual(guide, text)
    tags = re.findall(r"\b(\d+\.\d+\.\d+) (?:· )?[Bb]uild (\d{3})\b", text)
    if tags != [(version, build)] or "## Installation" not in text:
        raise ValueError(f"Check installation guide, encoding and build for {mod}")
    if (f"]({HUB_PAGE})" not in text or "github.com/xiaofei-dev/dqm4-mods" in text.lower()
            or f"{INSTALL}/{mod}/Scripts/main.lua" not in text):
        raise ValueError(f"Check public Mod Hub link and standalone install path in the guide for {mod}")
    files[f"{INSTALL}/{mod}/GUIDE.md"] = data
    if mod == "SynthesisAssist":
        lineage = guide.with_name("secondary-lineage.md")
        if lineage.is_symlink() or lineage.resolve() != lineage.absolute():
            raise ValueError(f"Linked guide: {lineage}")
        table = lineage.read_bytes()
        check_manual(lineage, table.decode("utf-8"))
        files[f"{INSTALL}/{mod}/{lineage.name}"] = table
    output = ROOT / "packages" / archive_name(MODS[mod][0], version)
    write_or_verify(output, files, verify)
    record_archive(mod, version, build, output, len(files), verify)
    return output, version, build


def write_or_verify(output, files, verify):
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


def picker(version, executable=None):
    """Keep the opt-in Windows launcher separate. Never run code from an archive."""
    name = "DQM4Launcher.exe"
    path = ROOT / "packages" / archive_name("DQM4Launcher-Optional", version)
    if executable is None:
        with ZipFile(path) as z:
            binary = z.read(name)
    else:
        binary = executable.read_bytes()
    if not binary.startswith(b"MZ") or "DQM4_LAUNCHER_ACTIVE".encode("utf-16-le") not in binary:
        raise ValueError("Check optional launcher binary")
    source = ROOT / "docs/launcher.md"
    manual = source.read_bytes()
    check_manual(source, manual.decode("utf-8"))
    if b"--steam %command%" not in manual:
        raise ValueError("Check optional launcher instructions")
    write_or_verify(path, {"DQM4Launcher-README.txt": manual, name: binary}, executable is None)
    print(f"{path.name}: optional launcher | SHA-256 {sha256(path.read_bytes()).hexdigest()}")
    return path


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
    parser.add_argument("--launcher", type=Path, help="also package a locally built optional launcher")
    args = parser.parse_args()
    if args.launcher and (args.verify or args.mod not in (None, "PartySwap")):
        parser.error("--launcher requires a Party Swap build")
    for name in ([args.mod] if args.mod else MODS):
        _, version, _ = package(name, args.verify)
        if name == "PartySwap" and (args.launcher or args.verify):
            picker(version, args.launcher)
