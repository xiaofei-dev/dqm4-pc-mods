"""Fetch and verify the public headers and MinHook sources used by the native build."""
from concurrent.futures import ThreadPoolExecutor
from hashlib import sha256
from io import BytesIO
from pathlib import Path
from urllib.request import urlopen
from zipfile import ZipFile

ROOT = Path(__file__).resolve().parents[1] / "build/deps"
SDK = "https://raw.githubusercontent.com/UE4SS-RE/RE-UE4SS/30afe5ff/deps/first"
HEADERS = {
    "lauxlib.h": "2d9e18e577a6062646268e7f7228264c28bd9b972c186e1af81b8357179c0ab4",
    "lua.h": "8d9b3a2cfbb71eaf25af6f75e3ec9ea2cd6497664342191b1983e9ddcce8e51b",
    "luaconf.h": "60cd934392a0980ca29da34af12fbf86c0b912f627e5a952a0a99b182c10d4f2",
    "lualib.h": "4ea0f67d3e467f5d6a327616e22a3c2da8e03d47a3c3660916275f2842f521ea",
    "lua.hpp": "9f165f5cbbf9150b917008a38d37cf63ca8ed94dc5f9b1dcea3c281ec76ace32",
    "LuaMadeSimple/Common.hpp": "31f01abfcdddbbb1e82aba06636f20c8749460276900246799b0d0c0da13c846",
    "LuaMadeSimple/LuaMadeSimple.hpp": "660c4884c75398e66c250fd28deab1fa719e2114b2f6559de2ba9e9191aef475",
    "fmt/core.h": "143d591df63db5b20786eb8ca756012e0b7e2c6dab7f002488e2c701e897a91f",
}


def download(url, digest):
    with urlopen(url, timeout=30) as stream:
        data = stream.read()
    if sha256(data).hexdigest() != digest:
        raise ValueError(f"Dependency checksum mismatch: {url}")
    return data


def header(entry):
    name, digest = entry
    if name.startswith("fmt/"):
        url = "https://raw.githubusercontent.com/fmtlib/fmt/10.2.1/include/" + name
    else:
        module = "LuaMadeSimple" if "/" in name else "LuaRaw"
        url = f"{SDK}/{module}/include/{name}"
    dest = ROOT / "include" / name
    dest.parent.mkdir(parents=True, exist_ok=True)
    dest.write_bytes(download(url, digest))


if __name__ == "__main__":
    with ThreadPoolExecutor(4) as pool:
        list(pool.map(header, HEADERS.items()))
    data = download("https://codeload.github.com/TsudaKageyu/minhook/zip/refs/tags/v1.3.4",
                    "172708123daa0c98d20d3a980b16a50be14af243dc95dee6f79c24193ad010e4")
    with ZipFile(BytesIO(data)) as archive:
        archive.extractall(ROOT)
    print("Native dependencies verified in build/deps")
