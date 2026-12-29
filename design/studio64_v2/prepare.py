#!/usr/bin/env python3
"""Prepare the base and extension catalogs, parity manifest and review assets."""

from __future__ import annotations

import argparse
import csv
import hashlib
import json
import os
import shutil
from pathlib import Path

import parity_scan

here = Path(__file__).resolve().parent
root = here.parent.parent
DESIGN_ASSETS = here.parent / "assets"

ASSETS_DST = here / "assets"
COMPARE_DST = ASSETS_DST / "compare"
SAMPLES_DST = here / "samples"
FONTS_DST = here / "fonts"


def copy_if_changed(src: Path, dst: Path) -> bool:
    dst.parent.mkdir(parents=True, exist_ok=True)
    if (dst.is_file() and dst.stat().st_size == src.stat().st_size
            and dst.read_bytes() == src.read_bytes()):
        return False
    shutil.copy2(src, dst)
    return True


def build_review_meta() -> dict[str, int]:
    """Compile review/{observations.tsv, native.tsv, paired.tsv, versions.json} into compact JSON."""
    review_dir = here / "review"
    observations: dict[str, str] = {}
    native_notes: dict[str, str] = {}
    paired: dict[str, list[dict[str, str]]] = {}
    versions: dict[str, dict] = {}

    obs_path = review_dir / "observations.tsv"
    if obs_path.is_file():
        with obs_path.open("r", encoding="utf-8") as f:
            for row in csv.reader(f, delimiter="\t"):
                if len(row) >= 3 and row[1]:
                    observations[row[1]] = row[2]

    nat_path = review_dir / "native.tsv"
    if nat_path.is_file():
        with nat_path.open("r", encoding="utf-8") as f:
            for row in csv.reader(f, delimiter="\t"):
                if len(row) >= 3 and row[1]:
                    native_notes[row[1]] = row[2]

    pair_path = review_dir / "paired.tsv"
    if pair_path.is_file():
        with pair_path.open("r", encoding="utf-8") as f:
            for row in csv.reader(f, delimiter="\t"):
                if len(row) >= 4 and row[1]:
                    paired.setdefault(row[1], []).append(
                        {"version": row[2], "label": row[3]}
                    )

    ver_path = review_dir / "versions.json"
    if ver_path.is_file():
        raw_ver = json.loads(ver_path.read_text(encoding="utf-8-sig"))
        for k, v in raw_ver.items():
            if isinstance(v, dict):
                versions[k] = {
                    "neon": v.get("neon", ""),
                    "old": v.get("old", ""),
                }

    out = {
        "counts": {
            "observations": len(observations),
            "native": len(native_notes),
            "paired": len(paired),
            "versions": len(versions),
        },
        "observations": observations,
        "native": native_notes,
        "paired": paired,
        "versions": versions,
    }
    dst = ASSETS_DST / "review_meta.json"
    data = json.dumps(out, ensure_ascii=False, separators=(",", ":")).encode("utf-8")
    if not dst.is_file() or dst.read_bytes() != data:
        dst.write_bytes(data)
    return out["counts"]


def load_extensions(cat: dict, base_keys: list[str]) -> dict:
    path = ASSETS_DST / "catalog_extensions.json"
    ext = json.loads(path.read_text(encoding="utf-8-sig"))
    if not isinstance(ext, dict) or type(ext.get("version")) is not int or ext["version"] != 1:
        raise ValueError("Expected catalog_extensions.json version 1")
    for name, kind in (("packs", list), ("groups", dict), ("entries", dict), ("boards", list)):
        if not isinstance(ext.get(name), kind) or not ext[name]:
            raise ValueError(f"Expected non-empty extension {name} ({kind.__name__})")

    pack_ids = set()
    for pack in ext["packs"]:
        if not isinstance(pack, dict):
            raise ValueError(f"Invalid extension pack: {pack!r}")
        for field in ("id", "label", "group", "source", "summary"):
            if not isinstance(pack.get(field), str) or not pack[field].strip():
                raise ValueError(f"Invalid extension pack {field}: {pack!r}")
        if pack["group"] not in ext["groups"]:
            raise ValueError(f"Unknown extension pack group: {pack['group']}")
        if pack["id"] in pack_ids:
            raise ValueError(f"Duplicate extension pack: {pack['id']}")
        pack_ids.add(pack["id"])

    groups = cat["groups"].keys() | ext["groups"].keys()
    for identity, entry in ext["entries"].items():
        if identity in cat["entries"]:
            raise ValueError(f"Extension identity collides with base: {identity}")
        if not identity.strip() or not isinstance(entry, dict):
            raise ValueError(f"Invalid extension entry: {identity!r}")
        if not isinstance(entry.get("group"), str) or entry["group"] not in groups:
            raise ValueError(f"Unknown group for extension entry: {identity}")
        if not isinstance(entry.get("pack"), str) or entry["pack"] not in pack_ids:
            raise ValueError(f"Unknown pack for extension entry: {identity}")
        if not isinstance(entry.get("title"), str) or not entry["title"].strip():
            raise ValueError(f"Missing extension title: {identity}")
        if not isinstance(entry.get("modes"), dict) or "main" not in entry["modes"]:
            raise ValueError(f"Missing main mode: {identity}")

    seen = set(base_keys)
    for row in ext["boards"]:
        if not isinstance(row, list) or len(row) != 8:
            raise ValueError(f"Expected eight fields in extension board: {row!r}")
        key, width, height, dark, *labels = row
        if not isinstance(key, str) or not all(isinstance(s, str) for s in labels):
            raise ValueError(f"Invalid extension board text: {row!r}")
        if not all(type(n) in (int, float) and 0 < n < float("inf") for n in (width, height)):
            raise ValueError(f"Invalid extension board dimensions: {key}")
        if not isinstance(dark, bool):
            raise ValueError(f"Expected boolean dark flag: {key}")
        if key in seen:
            raise ValueError(f"Duplicate or colliding extension board: {key}")
        seen.add(key)

        parts = key.split("--")
        if len(parts) not in (2, 3) or not all(parts) or any(c.isspace() for c in key):
            raise ValueError(f"Invalid extension board key: {key!r}")
        entry = ext["entries"].get(parts[0])
        stage = parts[2] if len(parts) == 3 else "main"
        if entry is None or stage not in entry["modes"]:
            raise ValueError(f"Unknown extension identity or mode: {key}")
    return ext


def prepare(compare_dirs=(), compare_files=()) -> dict:
    """Validate the local inventory, prepare assets and return the catalog."""
    cat = json.loads((ASSETS_DST / "catalog.json").read_text(encoding="utf-8-sig"))
    keys = [row[0] for row in cat["boards"]]
    if len(keys) != 10139 or len(set(keys)) != 10139:
        raise ValueError("Expected 10139 unique boards")
    if len(cat["entries"]) != 1120:
        raise ValueError(f"Expected 1120 identities, got {len(cat['entries'])}")
    digest = hashlib.sha256("\n".join(sorted(keys)).encode()).hexdigest()
    if digest != (here / "inventory.sha256").read_text(encoding="utf-8").strip():
        raise ValueError("inventory.sha256 mismatch")

    ext = load_extensions(cat, keys)
    parity = parity_scan.write_parity_manifest(ASSETS_DST / "parity_manifest.json")
    catalog = {
        **cat,
        "base_boards": cat["boards"],
        "extension_boards": ext["boards"],
        "boards": cat["boards"] + ext["boards"],
        "base_entries": cat["entries"],
        "extension_entries": ext["entries"],
        "entries": {**cat["entries"], **ext["entries"]},
        "groups": {**cat["groups"], **ext["groups"]},
        "packs": ext["packs"],
        "parity": parity,
    }

    for font in (FONTS_DST / "HangulSample.ttf", FONTS_DST / "OFL.txt"):
        if not font.is_file() or not font.stat().st_size:
            raise ValueError(f"Missing or empty font asset: {font}")

    sheets = ASSETS_DST / "translation_sheets"
    for page in range(1, 7):
        pattern = f"translate_sheet_{page:02d}_*.png"
        matches = list(sheets.glob(pattern))
        if len(matches) != 1:
            raise ValueError(f"Expected one sheet matching {sheets / pattern}")
        copy_if_changed(matches[0], SAMPLES_DST / f"sheet{page:02d}.png")

    sample_files = [
        "NotoSansSC.ttf",
        *[f"avatar_{i}.jpg" for i in range(11)],
        "fly_2.jpg", "sleep_8.jpg", "fly_4.jpg", "eat_5.jpg", "eat_0.jpg",
        "fly_9.jpg", "fly_10.jpg", "sleep_2.jpg", "fly_0.jpg", "fly_1.jpg",
        "fly_11.jpg", "fly_12.jpg", "fly_8.jpg", "sleep_7.jpg", "fly_6.jpg",
        "eat_9.jpg", "sleep_11.jpg", "fly_5.jpg",
    ]
    for name in sample_files:
        src = DESIGN_ASSETS / name
        if src.is_file():
            copy_if_changed(src, SAMPLES_DST / name)

    icon_dirs = [
        DESIGN_ASSETS / "platforms",
        root / "apps" / "client" / "assets" / "platforms",
    ]
    icon_src = next((d for d in icon_dirs if d.is_dir() and any(d.glob("*.webp"))), None)
    if icon_src is None:
        raise FileNotFoundError(f"Missing platform icons in {[str(d) for d in icon_dirs]}")
    for icon in sorted(icon_src.glob("*.webp")):
        copy_if_changed(icon, SAMPLES_DST / icon.name)

    brand = root / "native" / "astra_ui" / "assets" / "brand.png"
    sample = SAMPLES_DST / "brand.png"
    if brand.is_file():
        copy_if_changed(brand, sample)
    elif not sample.is_file():
        raise FileNotFoundError(f"Missing brand.png at both {brand} and {sample}")

    counts = build_review_meta()

    COMPARE_DST.mkdir(parents=True, exist_ok=True)
    gitkeep = COMPARE_DST / ".gitkeep"
    if not gitkeep.exists():
        gitkeep.write_text("", encoding="utf-8")

    env_dirs = [p for p in os.environ.get("PURELIVE_COMPARE_DIRS", "").split(os.pathsep) if p]
    for raw_dir in [*compare_dirs, *env_dirs]:
        d = Path(raw_dir)
        if d.is_dir():
            for png in sorted(d.glob("*.png")):
                copy_if_changed(png, COMPARE_DST / png.name)
    for raw_file in compare_files:
        f = Path(raw_file)
        if f.is_file() and f.suffix.lower() in {".png", ".jpg", ".jpeg", ".webp"}:
            copy_if_changed(f, COMPARE_DST / f.name)

    sample_count = sum(1 for _ in SAMPLES_DST.iterdir())
    compare_count = len(list(COMPARE_DST.glob("*.png")))
    print(
        f"[studio64_v2] Ready: {len(keys)} base + {len(ext['boards'])} extension "
        f"= {len(catalog['boards'])} total boards, {len(catalog['entries'])} identities, "
        f"{len(ext['packs'])} packs, parity=assets/parity_manifest.json, "
        f"{sample_count} samples, {compare_count} compare PNGs, review={counts}"
    )
    return catalog


def main() -> int:
    parser = argparse.ArgumentParser(description="Prepare full PureLive Studio 6.4 assets")
    parser.add_argument("--compare-dir", action="append", default=[])
    parser.add_argument("--compare-file", action="append", default=[])
    args = parser.parse_args()
    prepare(args.compare_dir, args.compare_file)
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
