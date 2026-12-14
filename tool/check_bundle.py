"""Inspect a local release product without running it or downloading assets."""
import json
from pathlib import Path
import subprocess
import sys
import tempfile
import zipfile

PACKAGES = Path(__file__).resolve().parents[1] / "packages"
DEVICE = "package:cantus_playback/src/device.dart"
SYMBOLS = {"cantus_" + name for name in (
    "open", "start", "write", "played", "error", "underruns", "close"
)}


def check_assets(assets):
    for key, source in {
        "assets/morning.musicxml": "cantus_core/example/morning.musicxml",
        "packages/cantus_flutter/assets/bravura/Bravura.otf": "cantus_flutter/assets/bravura/Bravura.otf",
        "packages/cantus_flutter/assets/bravura/OFL.txt": "cantus_flutter/assets/bravura/OFL.txt",
    }.items():
        if (assets / key).read_bytes() != (PACKAGES / source).read_bytes():
            raise SystemExit(f"Changed or incomplete asset: {key}")
    fonts = json.loads((assets / "FontManifest.json").read_bytes())
    if not any(f["family"] == "packages/cantus_flutter/Bravura" and
               f["fonts"][0]["asset"] == "packages/cantus_flutter/assets/bravura/Bravura.otf"
               for f in fonts):
        raise SystemExit("Bravura is not registered")
    return json.loads((assets / "NativeAssetsManifest.json").read_bytes())["native-assets"]


def check_symbols(command, prefix=""):
    names = subprocess.check_output(command, text=True).split()
    missing = {prefix + s for s in SYMBOLS}.difference(names)
    if missing:
        raise SystemExit(f"Missing playback exports: {sorted(missing)}")


def check_apk(product):
    with zipfile.ZipFile(product) as apk, tempfile.TemporaryDirectory() as tmp:
        manifest = check_assets(zipfile.Path(apk, "assets/flutter_assets/"))
        for abi, arch in (("armeabi-v7a", "arm"), ("arm64-v8a", "arm64"), ("x86_64", "x64")):
            lib = "libcantus_playback.so"
            if manifest["android_" + arch][DEVICE] != ["absolute", lib]:
                raise SystemExit(f"Incorrect native asset for {abi}")
            binary = Path(tmp) / lib
            binary.write_bytes(apk.read(f"lib/{abi}/{lib}"))
            check_symbols(["nm", "-D", "--defined-only", binary])


def check_apple(target, product):
    frameworks = (product / "Contents" if target == "macos" else product) / "Frameworks"
    app = frameworks / "App.framework"
    assets = app / "Resources/flutter_assets" if target == "macos" else app / "flutter_assets"
    manifest = check_assets(assets)
    library = "cantus_playback.framework/cantus_playback"
    allowed = [["absolute", "@rpath/" + library]]
    if target == "macos":
        # Flutter also emits the path relative to Contents/Frameworks.
        allowed.append(["absolute", library])
    for arch in subprocess.check_output(["lipo", "-archs", app / "App"], text=True).split():
        name = "x64" if arch == "x86_64" else arch
        if manifest[f"{target}_{name}"][DEVICE] not in allowed:
            raise SystemExit(f"Incorrect native asset for {arch}")
        check_symbols(["nm", "-arch", arch, "-gUj", frameworks / library], "_")


if __name__ == "__main__":
    target, path = sys.argv[1:]
    product = Path(path)
    if target == "android":
        check_apk(product)
    elif target in ("macos", "ios"):
        check_apple(target, product)
    elif target == "linux-aot":
        check_assets(product)
    else:
        raise SystemExit(f"Unknown target: {target}")
    print(f"Verified {target}: {product.resolve()}")
