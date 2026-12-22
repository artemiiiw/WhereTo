#!/usr/bin/env python3
"""Deploy WhereTo to WoW Forever AddOns folder and build CurseForge/Wago/GitHub release zip."""
import pathlib
import shutil
import zipfile

SRC_DIR = pathlib.Path("/Users/mine/Documents/WOW/WhereTo")
WOW_ADDONS = pathlib.Path("/Applications/World of Warcraft/_forever_/Interface/AddOns")
DEST_DIR = WOW_ADDONS / "WhereTo"
DIST_ZIP = pathlib.Path("/Users/mine/Documents/WOW/dist/WhereTo-v1.2.0.zip")

RELEASE_FILES = [
    "WhereTo.toc",
    "WhereTo_Forever.toc",
    "WhereTo_Camelot.toc",
    "WhereTo_Vanilla.toc",
    "Bindings.xml",
    "Locale.lua",
    "TextSearch.lua",
    "TravelGraph.lua",
    "OverridesDB.lua",
    "ServiceFinder.lua",
    "TomTomBridge.lua",
    "NavigatorEngine.lua",
    "MeshBridge.lua",
    "MinimapLine.lua",
    "RouteChain.lua",
    "QuestScout.lua",
    "WhereTo.lua",
    "Media/Icon.tga",
    "LICENSE",
    "README.md",
    "CHANGELOG.md",
]


def main():
    # 1. Install modular release files into /Applications/World of Warcraft/_forever_/Interface/AddOns/WhereTo
    if DEST_DIR.exists():
        shutil.rmtree(DEST_DIR)
    (DEST_DIR / "Media").mkdir(parents=True, exist_ok=True)
    for rel in RELEASE_FILES:
        src = SRC_DIR / rel
        dst = DEST_DIR / rel
        dst.parent.mkdir(parents=True, exist_ok=True)
        shutil.copy2(src, dst)

    # 2. Build CurseForge / Wago / GitHub release archive (top-level folder `WhereTo/`)
    DIST_ZIP.parent.mkdir(parents=True, exist_ok=True)
    if DIST_ZIP.exists():
        DIST_ZIP.unlink()
    with zipfile.ZipFile(DIST_ZIP, "w", compression=zipfile.ZIP_DEFLATED, compresslevel=9) as zf:
        for rel in RELEASE_FILES:
            zf.write(SRC_DIR / rel, arcname=f"WhereTo/{rel}")

    print(f"Installed WhereTo -> {DEST_DIR}")
    print(f"Packaged release  -> {DIST_ZIP} ({DIST_ZIP.stat().st_size} bytes)")


if __name__ == "__main__":
    main()
