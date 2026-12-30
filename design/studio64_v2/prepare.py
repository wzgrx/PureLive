#!/usr/bin/env python3
"""Prepare the base and extension catalogs, parity manifest and review assets."""

from __future__ import annotations

import argparse
import csv
import hashlib
import json
import os
import re
import shutil
from pathlib import Path

if __package__:
    from . import parity_scan
else:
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


def review_archive_errors(directory, base):
    """Inspect raw rows before metadata filtering can discard or merge them."""
    catalog = {row[0] for row in base["boards"]}
    full = len(catalog) == 10139
    errors = dict(malformed_rows=[], duplicate_keys=[], invalid_digests=[], hash_as_notes=[],
                  invalid_paired_keys=[], invalid_compared64_keys=[], cardinality_errors=[])
    digest = re.compile(r"[0-9a-fA-F]{64}")
    for name, key_col, width, hashes in (
            ("observations", 1, 4, ()), ("native", 1, 4, (2,)),
            ("paired", 0, 4, range(1, 4)), ("compared64", 0, 5, range(1, 5))):
        path = directory / f"{name}.tsv"
        seen = set()
        try:
            with path.open(encoding="utf-8-sig", newline="") as stream:
                for line, row in enumerate(csv.reader(stream, delimiter="\t", strict=True), 1):
                    location = f"{path.name}:{line}"
                    if len(row) != width or not all(field.strip() for field in row):
                        errors["malformed_rows"].append(location)
                        if len(row) != width:
                            continue
                    key = row[key_col]
                    if key in seen:
                        errors["duplicate_keys"].append(f"{location}:{key}")
                    seen.add(key)
                    if key not in catalog:
                        if name in ("paired", "compared64"):
                            errors[f"invalid_{name}_keys"].append(key)
                        else:
                            errors["malformed_rows"].append(f"{location}:{key}")
                    if name == "native" and digest.fullmatch(row[3].strip()):
                        errors["hash_as_notes"].append(key)
                    for index in hashes:
                        if not digest.fullmatch(row[index]):
                            errors["invalid_digests"].append(f"{location}:{key}[{index}]")
        except (OSError, UnicodeError, csv.Error) as exc:
            errors["malformed_rows"].append(f"{path.name}: {exc}")
        if (not seen or (name == "observations" and seen != catalog)
                or (full and name == "native" and len(seen) < 2387)
                or (full and name == "paired" and len(seen) != 1349)
                or (full and name == "compared64" and len(seen) != 196)):
            errors["cardinality_errors"].append(f"{path.name}: {len(seen)}")

    def unique_object(items):
        obj = {}
        for key, value in items:
            if key in obj:
                errors["duplicate_keys"].append(f"versions.json:{key}")
            obj[key] = value
        return obj

    try:
        versions = json.loads((directory / "versions.json").read_text(encoding="utf-8-sig"),
                              object_pairs_hook=unique_object)
        if not isinstance(versions, dict) or not all(isinstance(v, dict) for v in versions.values()):
            errors["malformed_rows"].append("versions.json")
        elif versions.keys() != base["entries"].keys():
            errors["cardinality_errors"].append(f"versions.json: {len(versions)}")
    except (OSError, ValueError) as exc:
        errors["malformed_rows"].append(f"versions.json: {exc}")
    return errors


def _audit_defects(report):
    """Return excluded keys, or None when the summary cannot establish a pass."""
    summary = report.get("summary") if isinstance(report, dict) else None
    checks = ("overflow_stripes", "red_error_screens", "corrupt_frames", "missing_frames", "missing_glyphs")
    if (not isinstance(summary, dict) or type(summary.get("frames_found", 0)) is not int
            or summary.get("frames_found", 0) < 0
            or any(type(summary.get(k)) is not int or summary[k] != 0 for k in checks)):
        return None
    excluded = set()
    for section in (report, report.get("inventory", {}), report.get("font_glyph_audit", {}),
                    report.get("static_ui_scan", {})):
        if not isinstance(section, dict):
            return None
        for hits in section.values():
            if isinstance(hits, list):
                for hit in hits:
                    key = hit.get("key") if isinstance(hit, dict) else hit
                    if isinstance(key, str):
                        excluded.add(key)
    return excluded


def _is_valid_png_structure(data: bytes) -> bool:
    if len(data) < 33 or not data.startswith(b"\x89PNG\r\n\x1a\n"):
        return False
    pos, has_ihdr, has_idat, has_iend = 8, False, False, False
    while pos + 12 <= len(data):
        length = int.from_bytes(data[pos:pos + 4], "big")
        ctype = data[pos + 4:pos + 8]
        end = pos + 12 + length
        if end > len(data):
            return False
        if ctype == b"IHDR" and length == 13:
            w = int.from_bytes(data[pos + 8:pos + 12], "big")
            h = int.from_bytes(data[pos + 12:pos + 16], "big")
            has_ihdr = w > 0 and h > 0
        elif ctype == b"IDAT" and length > 0:
            has_idat = True
        elif ctype == b"IEND" and length == 0:
            has_iend = end == len(data)
            break
        pos = end
    return has_ihdr and has_idat and has_iend


def _matches_audited_png(path: Path, digest) -> bool:
    if not isinstance(digest, str) or not re.fullmatch(r"[0-9a-f]{64}", digest):
        return False
    try:
        data = path.read_bytes()
    except OSError:
        return False
    return _is_valid_png_structure(data) and hashlib.sha256(data).hexdigest() == digest


def build_review_meta(ext_data: dict, review_dir: Path | None = None,
                      audit_report=None, frames_dir=None) -> dict:
    """Compile archive data in memory so audits never rewrite Studio assets."""
    if review_dir is None:
        review_dir = here / "review"
        frames_dir = frames_dir or here / "frames"
        report_path = here / "audit_10420_report.json"
        if audit_report is None and report_path.is_file():
            try:
                audit_report = json.loads(report_path.read_text(encoding="utf-8-sig"))
            except (OSError, ValueError):
                audit_report = None
    excluded = _audit_defects(audit_report)
    if excluded is None:
        audit_report = {}
    audited_extension_hashes = audit_report.get("audited_extension_hashes")
    if not isinstance(audited_extension_hashes, dict):
        audited_extension_hashes = {}
    summary = audit_report.get("summary", {})
    verified_frames = summary.get("frames_found", len(audited_extension_hashes))
    observations: dict[str, str] = {}
    native_notes: dict[str, str] = {}
    native_sha: dict[str, str] = {}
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
                if len(row) != 4 or not row[1]:
                    continue
                note = row[3].strip()
                if note and not re.fullmatch(r"[0-9a-fA-F]{64}", note):
                    native_notes[row[1]] = note
                    native_sha[row[1]] = row[2]

    def comparisons(filename, fields):
        path = review_dir / filename
        if not path.is_file():
            return {}
        with path.open(encoding="utf-8-sig") as f:
            return {row[0]: dict(zip(fields, row[1:])) for row in csv.reader(f, delimiter="\t")
                    if len(row) == len(fields) + 1 and all(row)}

    paired = comparisons("paired.tsv", ("ref_sha", "current_sha", "baseline_sha"))
    compared64 = comparisons("compared64.tsv", ("sha64", "sha58", "sha60", "sha63"))
    extension_reviews = {}
    audited = 0
    for row in ext_data["boards"]:
        key = row[0]
        identity, _, *stages = key.split("--")
        entry = ext_data["entries"][identity]
        passed = (excluded is not None and key not in excluded and frames_dir is not None
                  and _matches_audited_png(frames_dir / f"{key}.png", audited_extension_hashes.get(key)))
        audited += int(passed)
        note = (f"已通过 {verified_frames:,} 帧机器审计且 SHA-256 核验一致；无 5.8 历史旧图"
                if passed else "待完成机器与视觉审计")
        extension_reviews[key] = {
            "pack": entry["pack"], "group": entry["group"], "identity": identity,
            "stage": stages[0] if stages else "main", "status": "machine_audited" if passed else "pending_audit",
            "note": f"{entry['title']} · {row[5]} · 6.4+ 扩展画板（{note}）",
        }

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
        "observations": observations,
        "native": native_notes,
        "paired": paired,
        "compared64": compared64,
        "extension_reviews": extension_reviews,
        "versions": versions,
    }
    counts = {name: len(rows) for name, rows in out.items()}
    stats = {f"{name}_count": count for name, count in counts.items()}
    stats.update(extension_audited_count=audited, extension_pending_count=len(extension_reviews) - audited)
    return {**out, "native_sha": native_sha, "counts": counts, "stats": stats}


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

    meta = build_review_meta(ext)
    counts = meta["counts"]
    dst = ASSETS_DST / "review_meta.json"
    data = json.dumps(meta, ensure_ascii=False, separators=(",", ":")).encode("utf-8")
    if not dst.is_file() or dst.read_bytes() != data:
        dst.write_bytes(data)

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
