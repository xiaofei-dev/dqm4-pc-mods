"""Verify release downloads and English guides, optionally against a UE4SS install."""
import argparse
from hashlib import sha256
from pathlib import Path
import re
from urllib.parse import unquote, urlsplit
from zipfile import ZipFile

import package


def check_links(root):
    sources = [*root.glob("*.md"), *(root / "docs").rglob("*.md")]
    for source in sources:
        text = source.read_text("utf-8")
        package.check_manual(source, text)
        for link in re.findall(r"\]\(([^)]+)\)", text):
            url = urlsplit(link)
            if url.scheme or url.netloc:
                continue
            target = (source.parent / unquote(url.path)).resolve() if url.path else source
            if not target.is_relative_to(root) or not target.exists():
                raise ValueError(f"Broken link in {source.name}: {link}")
            if url.fragment:
                headings = re.findall(r"^#+ (.+)$", target.read_text("utf-8"), re.M)
                anchors = {re.sub(r"[^\w -]", "", h.lower()).replace(" ", "-") for h in headings}
                if unquote(url.fragment) not in anchors:
                    raise ValueError(f"Broken section in {source.name}: {link}")


def check_install(ue4ss, mod, archive):
    location = ue4ss / "Mods" / mod
    with ZipFile(archive) as z:
        for entry in z.namelist():
            name = entry.removeprefix(f"{package.INSTALL}/{mod}/")
            path = location / name
            if name == "enabled.txt" and not path.exists():
                print(f"{mod}: loader marker absent")
                continue
            if not path.is_file() or path.read_bytes() != z.read(entry):
                raise ValueError(f"Installed file missing or different: {path}")


def check_download(readme, stem, version):
    # A stale table used to pass if a newer link existed elsewhere on the page.
    filename = package.archive_name(stem, version)
    links = re.findall(rf"\]\(packages/({re.escape(stem)}-[^/)]+\.zip)\)", readme)
    rows = [line for line in readme.splitlines() if line.startswith("| ")
            and f"](docs/{stem.lower()}.md)" in line]
    if links != [filename] or len(rows) != 1 or f"[{version} ZIP](packages/{filename})" not in rows[0]:
        raise ValueError(f"Check current README download for {stem}")


def check_document_revision(path, stem, version, guide):
    original = path.with_name(f"{stem}-{version}.zip")
    if path == original:
        return
    with ZipFile(original) as before, ZipFile(path) as after:
        if guide not in before.namelist() or sorted(before.namelist()) != sorted(after.namelist()):
            raise ValueError(f"Documentation revision changed the file list: {path.name}")
        for entry in before.namelist():
            if entry != guide and before.read(entry) != after.read(entry):
                raise ValueError(f"Documentation revision changed {entry} in {path.name}")


def check(ue4ss=None):
    root = package.ROOT
    check_links(root)
    readme = (root / "README.md").read_text("utf-8")
    audit = (root / "docs/release-audit.md").read_text("utf-8")
    history = (root / "docs/versioning.md").read_text("utf-8")
    picker_version = None
    for mod, (stem, _) in package.MODS.items():
        path, version, build = package.package(mod, verify=True)
        check_document_revision(path, stem, version, f"{package.INSTALL}/{mod}/GUIDE.md")
        check_download(readme, stem, version)
        label = stem.replace("-", " ")
        digest = sha256(path.read_bytes()).hexdigest()
        rows = [line for line in audit.splitlines() if f"](../packages/{path.name})" in line]
        if len(rows) != 1 or f"`{digest}`" not in rows[0]:
            raise ValueError(f"Check release audit hash for {path.name}")
        if (f"{label} uses build **{build}**" not in readme or
                f"**{build}** for {label}" not in audit or
                f"| {build} | {version} | {label}." not in history):
            raise ValueError(f"Check README, release audit and version history for {mod}")
        if ue4ss is not None:
            check_install(ue4ss, mod, path)
        if mod == "PartySwap":
            picker_version = version
    if picker_version:
        picker = package.picker(picker_version)
        check_document_revision(picker, "DQM4Launcher-Optional", picker_version, "DQM4Launcher-README.txt")
        digest = sha256(picker.read_bytes()).hexdigest()
        rows = [line for line in audit.splitlines() if f"](../packages/{picker.name})" in line]
        if len(rows) != 1 or f"`{digest}`" not in rows[0] or f"](packages/{picker.name})" not in readme:
            raise ValueError("Check optional launcher hash and download link")
    print("Verified downloads, guides, links, build numbers and checksums."
          + (" Installed files match." if ue4ss is not None else ""))


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--ue4ss", type=Path, help="compare installed files without changing settings")
    check(parser.parse_args().ue4ss)
