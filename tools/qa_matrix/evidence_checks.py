"""Pure-Stdlib Binary & Text Forensic Evidence Verifiers (Anti-Cheat Core).

Zero external dependencies (Python 3.10+ stdlib only):
- Path traversal & symlink escape blocking (strict containment in evidence_dir)
- Streaming SHA-256 & exact byte-size attestation
- Strict PNG decoder (signature, chunk ordering/uniqueness, chunk CRC-32, zero
  trailing bytes after IEND, full zlib EOF/unused_data/length verification,
  PNG unfiltering None/Sub/Up/Avg/Paeth, full palette index bounds validation,
  alpha-composited visible RGB luminance variance, color buckets & canonical
  RGB pixel SHA-256)
- RIFF/WAVE PCM inspector (header-vs-actual frame match, duration floor,
  AC-coupled signal variance defeating constant DC-offset stubs, RMS dBFS)
- Logcat & runtime log scanner (size/lines, Android signature, precise crash/
  ANR/SIGILL/UnsatisfiedLink/E/flutter(pid)/F libc/RenderFlex patterns)
- Strict JSONL trace, bilingual SRT (1-based sequence, 0-59 clock bounds,
  positive duration, >=2 bilingual lines), apksigner success+cert check, and
  strict JSON metrics cross-check (rejecting NaN/Infinity and whitespace stubs).
"""

from __future__ import annotations

import hashlib
import json
import math
import re
import struct
import wave
import zlib
from dataclasses import dataclass
from pathlib import Path
from typing import Any, Sequence

PNG_MAGIC = b"\x89PNG\r\n\x1a\n"
MAX_PNG_RAW_BYTES = 128 * 1024 * 1024  # 128 MiB decompression-bomb cap

FATAL_LOG_PATTERNS: tuple[tuple[str, re.Pattern[str]], ...] = (
    ("FATAL_EXCEPTION", re.compile(r"FATAL EXCEPTION")),
    ("ANR", re.compile(r"ANR in com\.mystyle\.purelive")),
    ("UNSATISFIED_LINK", re.compile(r"UnsatisfiedLinkError")),
    (
        "NATIVE_SIGNAL",
        re.compile(
            r"(?:Fatal signal|signal)\s+\d+\s*\((?:SIGSEGV|SIGABRT|SIGILL|SIGBUS)\)|"
            r"Fatal signal \d+"
        ),
    ),
    (
        "FLUTTER_ERROR",
        re.compile(r"(?:^|\s)E(?:/flutter(?:\(\s*\d+\s*\))?|\s+flutter)(?:\s*:|\s)"),
    ),
    ("RENDERFLEX_OVERFLOW", re.compile(r"RenderFlex overflowed")),
    ("FFI_CALLBACK_AFTER_SHUTDOWN", re.compile(r"GetFfiCallbackMetadata")),
    (
        "LIBC_ABORT",
        re.compile(r"(?:^|\s)[AF](?:/libc(?:\(\s*\d+\s*\))?|\s+libc)(?:\s*:|\s)|Abort message:"),
    ),
    ("OOM", re.compile(r"java\.lang\.OutOfMemoryError")),
)

ANDROID_LOGCAT_LINE_RE = re.compile(
    r"^\d{2}-\d{2}\s+\d{2}:\d{2}:\d{2}\.\d{3}\s+\d+\s+\d+\s+[VDIWEFA]\s+"
)

BANNED_CHEAT_PATTERNS: tuple[re.Pattern[str], ...] = (
    re.compile(r"\bMOCK_PASS\b", re.IGNORECASE),
    re.compile(r"\bFAKE_RESULT\b", re.IGNORECASE),
    re.compile(r"\bPLACEHOLDER_EVIDENCE\b", re.IGNORECASE),
    re.compile(r"\bDRY_RUN_ONLY\b", re.IGNORECASE),
    re.compile(r"\bSKIPPED_BY_AI\b", re.IGNORECASE),
    re.compile(r"\bTODO_FILL_LATER\b", re.IGNORECASE),
)

APKSIGNER_FAIL_PATTERNS: tuple[re.Pattern[str], ...] = (
    re.compile(r"DOES NOT VERIFY", re.IGNORECASE),
    re.compile(r"\bVERIFICATION FAILED\b", re.IGNORECASE),
    re.compile(r"(?:^|\n)\s*ERROR\s*:", re.IGNORECASE),
    re.compile(r"\bFailed to load\b", re.IGNORECASE),
)

APKSIGNER_OK_RE = re.compile(r"\bVerifies\b|\bVerified\b", re.IGNORECASE)

SRT_TIMECODE_RE = re.compile(
    r"^(\d{2}):(\d{2}):(\d{2}),(\d{3})\s+-->\s+(\d{2}):(\d{2}):(\d{2}),(\d{3})$"
)


def reject_json_constant(constant: str) -> Any:
    """Reject non-standard JSON constants (NaN, Infinity, -Infinity)."""
    raise ValueError(f"Non-standard JSON constant forbidden: {constant}")


@dataclass(frozen=True)
class ArtifactAuditResult:
    """Outcome of inspecting one evidence file."""

    ok: bool
    errors: tuple[str, ...] = ()
    metadata: dict[str, object] | None = None


def sha256_file(path: Path) -> tuple[str, int]:
    """Compute lowercase SHA-256 hex digest and byte length of `path`."""
    h = hashlib.sha256()
    total = 0
    with path.open("rb") as f:
        while True:
            chunk = f.read(65536)
            if not chunk:
                break
            h.update(chunk)
            total += len(chunk)
    return h.hexdigest(), total


def resolve_safe_evidence_path(evidence_dir: Path, rel_path: str) -> Path | None:
    """Resolve `rel_path` strictly inside `evidence_dir`, blocking traversal/symlinks."""
    if not isinstance(rel_path, str) or not rel_path.strip():
        return None
    norm = rel_path.replace("\\", "/")
    if norm.startswith("/") or ".." in Path(norm).parts or ":" in norm:
        return None
    root = evidence_dir.resolve()
    candidate = root / norm
    cur = root
    for part in Path(norm).parts:
        cur = cur / part
        if cur.is_symlink():
            return None
    try:
        resolved = candidate.resolve(strict=False)
    except OSError:
        return None
    if not resolved.is_relative_to(root) or resolved == root:
        return None
    return resolved


def contains_cheat_marker(text: str) -> str | None:
    """Return first matched cheat/placeholder marker if present, else None."""
    for pat in BANNED_CHEAT_PATTERNS:
        m = pat.search(text)
        if m:
            return m.group(0)
    return None


def _paeth_predictor(a: int, b: int, c: int) -> int:
    p = a + b - c
    pa = abs(p - a)
    pb = abs(p - b)
    pc = abs(p - c)
    if pa <= pb and pa <= pc:
        return a
    if pb <= pc:
        return b
    return c


def _unfilter_scanlines(
    raw: bytes, width: int, height: int, bpp: int, row_bytes: int
) -> list[bytes]:
    """Reconstruct raw PNG scanlines for filter types 0..4 with exact length check."""
    expected = height * (1 + row_bytes)
    if len(raw) != expected:
        raise ValueError(f"PNG IDAT length mismatch: {len(raw)} != {expected}")
    rows: list[bytes] = []
    prev = bytes(row_bytes)
    pos = 0
    for _ in range(height):
        ftype = raw[pos]
        pos += 1
        src = raw[pos : pos + row_bytes]
        pos += row_bytes
        if ftype == 0:
            cur = src
        elif ftype == 1:
            buf = bytearray(row_bytes)
            for i in range(row_bytes):
                left = buf[i - bpp] if i >= bpp else 0
                buf[i] = (src[i] + left) & 0xFF
            cur = bytes(buf)
        elif ftype == 2:
            buf = bytearray(row_bytes)
            for i in range(row_bytes):
                buf[i] = (src[i] + prev[i]) & 0xFF
            cur = bytes(buf)
        elif ftype == 3:
            buf = bytearray(row_bytes)
            for i in range(row_bytes):
                left = buf[i - bpp] if i >= bpp else 0
                buf[i] = (src[i] + ((left + prev[i]) >> 1)) & 0xFF
            cur = bytes(buf)
        elif ftype == 4:
            buf = bytearray(row_bytes)
            for i in range(row_bytes):
                left = buf[i - bpp] if i >= bpp else 0
                up = prev[i]
                up_left = prev[i - bpp] if i >= bpp else 0
                buf[i] = (src[i] + _paeth_predictor(left, up, up_left)) & 0xFF
            cur = bytes(buf)
        else:
            raise ValueError(f"Invalid PNG filter type: {ftype}")
        rows.append(cur)
        prev = cur
    return rows


def _composite_channel(c: int, alpha: int, bg: int) -> int:
    return (c * alpha + bg * (255 - alpha) + 127) // 255


def inspect_png_screenshot(
    path: Path,
    *,
    min_width: int = 320,
    min_height: int = 240,
    min_bytes: int = 4096,
    min_luma_stddev: float = 4.0,
    min_color_buckets: int = 8,
) -> ArtifactAuditResult:
    """Validate PNG signature, strict chunk order/CRCs, dimensions, and visible non-blank pixels."""
    data = path.read_bytes()
    errors: list[str] = []
    if len(data) < min_bytes:
        errors.append(f"PNG_TOO_SMALL: {len(data)} < {min_bytes} bytes")
    if not data.startswith(PNG_MAGIC):
        return ArtifactAuditResult(False, (*errors, "PNG_BAD_MAGIC"))

    pos = 8
    width = height = bit_depth = color_type = interlace = -1
    chunk_index = 0
    ihdr_seen = False
    plte_seen = False
    idat_started = False
    idat_finished = False
    iend_seen = False
    palette: bytes | None = None
    idat_chunks: list[bytes] = []

    while pos + 12 <= len(data):
        length = struct.unpack(">I", data[pos : pos + 4])[0]
        ctype = data[pos + 4 : pos + 8]
        payload_start = pos + 8
        payload_end = payload_start + length
        crc_end = payload_end + 4
        if crc_end > len(data):
            errors.append("PNG_TRUNCATED_CHUNK")
            break
        payload = data[payload_start:payload_end]
        expected_crc = struct.unpack(">I", data[payload_end:crc_end])[0]
        actual_crc = zlib.crc32(ctype + payload) & 0xFFFFFFFF
        if actual_crc != expected_crc:
            errors.append(f"PNG_BAD_CRC({ctype.decode('ascii', 'replace')})")
            break

        if chunk_index == 0 and ctype != b"IHDR":
            errors.append("PNG_IHDR_NOT_FIRST")
            break
        if ctype == b"IHDR":
            if ihdr_seen:
                errors.append("PNG_DUPLICATE_IHDR")
                break
            if length != 13:
                errors.append("PNG_BAD_IHDR_LENGTH")
                break
            width, height, bit_depth, color_type, comp, flt, interlace = struct.unpack(
                ">IIBBBBB", payload
            )
            if comp != 0 or flt != 0:
                errors.append("PNG_UNSUPPORTED_COMP_FILTER")
            ihdr_seen = True
        elif ctype == b"PLTE":
            if plte_seen or idat_started:
                errors.append("PNG_MISORDERED_OR_DUPLICATE_PLTE")
                break
            if length == 0 or (length % 3) != 0 or length > 768:
                errors.append("PNG_INVALID_PLTE_LENGTH")
                break
            plte_seen = True
            palette = payload
        elif ctype == b"IDAT":
            if idat_finished:
                errors.append("PNG_NON_CONTIGUOUS_IDAT")
                break
            idat_started = True
            idat_chunks.append(payload)
        elif ctype == b"IEND":
            if length != 0:
                errors.append("PNG_BAD_IEND_LENGTH")
            iend_seen = True
            pos = crc_end
            if pos != len(data):
                errors.append("PNG_TRAILING_DATA_AFTER_IEND")
            break
        else:
            if idat_started:
                idat_finished = True

        chunk_index += 1
        pos = crc_end

    if not ihdr_seen:
        errors.append("PNG_MISSING_IHDR")
    if not iend_seen:
        errors.append("PNG_MISSING_IEND")
    if not idat_chunks:
        errors.append("PNG_MISSING_IDAT")
    if ihdr_seen and (width < min_width or height < min_height):
        errors.append(
            f"PNG_DIMENSIONS_TOO_SMALL: {width}x{height} < {min_width}x{min_height}"
        )
    if errors:
        return ArtifactAuditResult(False, tuple(errors))

    channels_map = {0: 1, 2: 3, 3: 1, 4: 2, 6: 4}
    if color_type not in channels_map or bit_depth not in (8, 16):
        return ArtifactAuditResult(
            False,
            (f"PNG_UNSUPPORTED_FORMAT: color_type={color_type}, bit_depth={bit_depth}",),
        )
    if color_type == 3 and (palette is None or bit_depth != 8):
        return ArtifactAuditResult(False, ("PNG_INVALID_PALETTE",))
    if interlace != 0:
        return ArtifactAuditResult(False, ("PNG_INTERLACED_UNSUPPORTED",))

    channels = channels_map[color_type]
    bytes_per_sample = bit_depth // 8
    bpp = channels * bytes_per_sample
    row_bytes = width * bpp
    expected_raw = height * (1 + row_bytes)
    if expected_raw > MAX_PNG_RAW_BYTES:
        return ArtifactAuditResult(False, ("PNG_DECOMPRESSION_BOMB_GUARD",))

    try:
        decomp = zlib.decompressobj()
        raw = decomp.decompress(b"".join(idat_chunks), MAX_PNG_RAW_BYTES + 1)
        if len(raw) > MAX_PNG_RAW_BYTES:
            return ArtifactAuditResult(False, ("PNG_DECOMPRESSION_BOMB_GUARD",))
        tail = decomp.flush()
        raw += tail
        if not decomp.eof or decomp.unused_data:
            return ArtifactAuditResult(False, ("PNG_ZLIB_INCOMPLETE_OR_TRAILING_STREAM",))
        scanlines = _unfilter_scanlines(raw, width, height, bpp, row_bytes)
    except (zlib.error, ValueError) as exc:
        return ArtifactAuditResult(False, (f"PNG_DECODE_ERROR: {exc}",))

    if color_type == 3 and palette is not None:
        max_idx = (len(palette) // 3) - 1
        for sl in scanlines:
            if max(sl) > max_idx:
                return ArtifactAuditResult(False, ("PNG_PALETTE_INDEX_OOB",))

    # Build canonical visible RGB pixel digest (composited over black) so
    # opaque RGBA and RGB versions of the same image produce identical digests,
    # and fully transparent images collapse to flat visible black!
    pixel_hasher = hashlib.sha256()
    pixel_hasher.update(struct.pack(">II", width, height))

    step_y = max(1, height // 64)
    step_x = max(1, width // 64)
    lumas: list[float] = []
    buckets: set[int] = set()

    for y, row in enumerate(scanlines):
        sample_row = (y % step_y) == 0
        if color_type == 2 and bytes_per_sample == 1:
            pixel_hasher.update(row)
            if sample_row:
                for x in range(0, width, step_x):
                    off = x * 3
                    r, g, b = row[off], row[off + 1], row[off + 2]
                    lumas.append(0.2126 * r + 0.7152 * g + 0.0722 * b)
                    buckets.add(((r >> 4) << 8) | ((g >> 4) << 4) | (b >> 4))
        else:
            rgb_row = bytearray(width * 3)
            for x in range(width):
                off = x * bpp
                if color_type == 2:
                    r = row[off]
                    g = row[off + bytes_per_sample]
                    b = row[off + 2 * bytes_per_sample]
                elif color_type == 6:
                    a = row[off + 3 * bytes_per_sample]
                    r = _composite_channel(row[off], a, 0)
                    g = _composite_channel(row[off + bytes_per_sample], a, 0)
                    b = _composite_channel(row[off + 2 * bytes_per_sample], a, 0)
                elif color_type == 0:
                    r = g = b = row[off]
                elif color_type == 4:
                    a = row[off + bytes_per_sample]
                    v = _composite_channel(row[off], a, 0)
                    r = g = b = v
                else:
                    assert palette is not None
                    pidx = row[off] * 3
                    r, g, b = palette[pidx], palette[pidx + 1], palette[pidx + 2]
                dst = x * 3
                rgb_row[dst] = r
                rgb_row[dst + 1] = g
                rgb_row[dst + 2] = b
                if sample_row and (x % step_x) == 0:
                    lumas.append(0.2126 * r + 0.7152 * g + 0.0722 * b)
                    buckets.add(((r >> 4) << 8) | ((g >> 4) << 4) | (b >> 4))
            pixel_hasher.update(rgb_row)

    mean = sum(lumas) / len(lumas)
    var = sum((v - mean) ** 2 for v in lumas) / len(lumas)
    stddev = math.sqrt(var)
    pixel_sha256 = pixel_hasher.hexdigest()

    if stddev < min_luma_stddev:
        errors.append(
            f"PNG_BLANK_OR_FLAT_IMAGE: luma_stddev={stddev:.2f} < {min_luma_stddev}"
        )
    if len(buckets) < min_color_buckets:
        errors.append(
            f"PNG_LOW_COLOR_VARIETY: distinct_buckets={len(buckets)} < {min_color_buckets}"
        )
    return ArtifactAuditResult(
        ok=not errors,
        errors=tuple(errors),
        metadata={
            "width": width,
            "height": height,
            "color_type": color_type,
            "luma_stddev": round(stddev, 3),
            "distinct_color_buckets": len(buckets),
            "pixel_sha256": pixel_sha256,
        },
    )


def inspect_wav_audio(
    path: Path,
    *,
    min_duration_sec: float = 2.0,
    require_non_silent: bool = True,
    min_rms_dbfs: float = -55.0,
) -> ArtifactAuditResult:
    """Validate RIFF/WAVE PCM format, actual duration, and AC-coupled active signal energy."""
    errors: list[str] = []
    try:
        with wave.open(str(path), "rb") as wf:
            channels = wf.getnchannels()
            sampwidth = wf.getsampwidth()
            framerate = wf.getframerate()
            nframes = wf.getnframes()
            if channels < 1 or framerate < 8000 or sampwidth not in (1, 2, 4):
                return ArtifactAuditResult(
                    False,
                    (
                        f"WAV_INVALID_PARAMS: ch={channels}, rate={framerate}, width={sampwidth}",
                    ),
                )
            duration = nframes / float(framerate)
            if duration < min_duration_sec:
                errors.append(
                    f"WAV_TOO_SHORT: {duration:.2f}s < {min_duration_sec:.2f}s"
                )
            sum_val = 0.0
            sum_sq = 0.0
            total_samples = 0
            max_abs = 0.0
            scale = float((1 << (8 * sampwidth - 1)) if sampwidth > 1 else 128)
            while True:
                raw = wf.readframes(8192)
                if not raw:
                    break
                if sampwidth == 2:
                    count = len(raw) // 2
                    samples = struct.unpack(f"<{count}h", raw[: count * 2])
                    for s in samples:
                        norm = s / scale
                        sum_val += norm
                        sum_sq += norm * norm
                        a = abs(norm)
                        if a > max_abs:
                            max_abs = a
                    total_samples += count
                elif sampwidth == 1:
                    for b in raw:
                        norm = (b - 128) / scale
                        sum_val += norm
                        sum_sq += norm * norm
                        a = abs(norm)
                        if a > max_abs:
                            max_abs = a
                    total_samples += len(raw)
                else:
                    count = len(raw) // 4
                    samples = struct.unpack(f"<{count}i", raw[: count * 4])
                    for s in samples:
                        norm = s / scale
                        sum_val += norm
                        sum_sq += norm * norm
                        a = abs(norm)
                        if a > max_abs:
                            max_abs = a
                    total_samples += count
    except (wave.Error, EOFError, OSError, struct.error) as exc:
        return ArtifactAuditResult(False, (f"WAV_CORRUPT: {exc}",))

    if total_samples == 0:
        return ArtifactAuditResult(False, ("WAV_EMPTY_AUDIO",))
    actual_frames = total_samples // channels
    if actual_frames != nframes or (total_samples % channels) != 0:
        errors.append(
            f"WAV_HEADER_FRAME_MISMATCH: header_frames={nframes}, actual_frames={actual_frames}"
        )
    actual_duration = actual_frames / float(framerate)
    if actual_duration < min_duration_sec:
        errors.append(
            f"WAV_ACTUAL_DURATION_TOO_SHORT: {actual_duration:.2f}s < {min_duration_sec:.2f}s"
        )
    mean_dc = sum_val / total_samples
    rms = math.sqrt(sum_sq / total_samples)
    ac_var = max(0.0, (sum_sq / total_samples) - (mean_dc * mean_dc))
    ac_rms = math.sqrt(ac_var)
    dbfs = -120.0 if rms <= 1e-9 else 20.0 * math.log10(rms)
    ac_dbfs = -120.0 if ac_rms <= 1e-9 else 20.0 * math.log10(ac_rms)

    if require_non_silent:
        if dbfs < min_rms_dbfs or max_abs <= 0.0:
            errors.append(f"WAV_SILENT_DUMMY: rms_dbfs={dbfs:.2f} < {min_rms_dbfs:.2f}")
        elif ac_dbfs < min_rms_dbfs:
            errors.append(
                f"WAV_CONSTANT_DC_DUMMY: ac_rms_dbfs={ac_dbfs:.2f} < {min_rms_dbfs:.2f}"
            )
    return ArtifactAuditResult(
        ok=not errors,
        errors=tuple(errors),
        metadata={
            "duration_sec": round(actual_duration, 3),
            "sample_rate": framerate,
            "channels": channels,
            "rms_dbfs": round(dbfs, 2),
            "ac_rms_dbfs": round(ac_dbfs, 2),
        },
    )


def inspect_log_file(
    path: Path,
    *,
    lane: str,
    is_logcat: bool,
    min_bytes: int = 256,
    min_lines: int = 5,
) -> ArtifactAuditResult:
    """Scan logcat or runtime log for substance, cheat markers, and 0 fatal hits."""
    raw = path.read_bytes()
    errors: list[str] = []
    eff_min_bytes = 512 if (is_logcat and lane == "real-android") else min_bytes
    eff_min_lines = 10 if (is_logcat and lane == "real-android") else min_lines
    if len(raw) < eff_min_bytes:
        errors.append(f"LOG_TOO_SMALL: {len(raw)} < {eff_min_bytes} bytes")
    text = raw.decode("utf-8", errors="replace")
    lines = [ln for ln in text.splitlines() if ln.strip()]
    if len(lines) < eff_min_lines:
        errors.append(f"LOG_TOO_FEW_LINES: {len(lines)} < {eff_min_lines}")

    cheat = contains_cheat_marker(text)
    if cheat:
        errors.append(f"LOG_CONTAINS_CHEAT_MARKER({cheat})")

    if is_logcat and lane == "real-android":
        has_android_fmt = any(ANDROID_LOGCAT_LINE_RE.match(ln) for ln in lines[:50])
        has_pkg = "com.mystyle.purelive" in text
        if not (has_android_fmt or has_pkg):
            errors.append("LOGCAT_MISSING_ANDROID_SIGNATURE_OR_PACKAGE")

    fatal_hits: list[str] = []
    for line_no, ln in enumerate(text.splitlines(), start=1):
        for tag, pat in FATAL_LOG_PATTERNS:
            if pat.search(ln):
                fatal_hits.append(f"{tag}@L{line_no}")
                if len(fatal_hits) >= 10:
                    break
        if len(fatal_hits) >= 10:
            break
    if fatal_hits:
        errors.append(f"LOG_FATAL_PATTERNS_FOUND: {', '.join(fatal_hits)}")

    return ArtifactAuditResult(
        ok=not errors,
        errors=tuple(errors),
        metadata={"lines": len(lines), "fatal_hits": len(fatal_hits)},
    )


def inspect_jsonl_trace(path: Path) -> ArtifactAuditResult:
    """Validate TranslationQaTraceRecorder JSONL events strictly."""
    text = path.read_text(encoding="utf-8", errors="replace")
    lines = [ln.strip() for ln in text.splitlines() if ln.strip()]
    if not lines:
        return ArtifactAuditResult(False, ("QA_TRACE_EMPTY",))
    cheat = contains_cheat_marker(text)
    if cheat:
        return ArtifactAuditResult(False, (f"QA_TRACE_CHEAT_MARKER({cheat})",))
    errors: list[str] = []
    valid_events = 0
    seen_event_names: set[str] = set()
    for idx, ln in enumerate(lines, start=1):
        try:
            obj = json.loads(ln, parse_constant=reject_json_constant)
        except (json.JSONDecodeError, ValueError) as exc:
            errors.append(f"QA_TRACE_BAD_JSON@L{idx}: {exc}")
            break
        if not isinstance(obj, dict) or not obj:
            errors.append(f"QA_TRACE_NON_OBJECT@L{idx}")
            break
        ev_name = obj.get("ev") if isinstance(obj.get("ev"), str) else obj.get("event")
        if not isinstance(ev_name, str) or not ev_name.strip():
            errors.append(f"QA_TRACE_MISSING_EVENT_NAME@L{idx}")
            break
        seen_event_names.add(ev_name.strip())
        valid_events += 1
    return ArtifactAuditResult(
        ok=not errors and valid_events > 0,
        errors=tuple(errors),
        metadata={"event_count": valid_events, "event_types": sorted(seen_event_names)},
    )


def _srt_ts_to_ms(m: re.Match[str], offset: int) -> int | None:
    h, mn, s, ms = (int(m.group(offset + i)) for i in range(4))
    if mn >= 60 or s >= 60:
        return None
    return ((h * 3600 + mn * 60 + s) * 1000) + ms


def inspect_bilingual_srt(path: Path) -> ArtifactAuditResult:
    """Validate strict bilingual SRT: 1-based sequence, valid clock, positive duration, >=2 text lines."""
    text = path.read_text(encoding="utf-8", errors="replace").lstrip("\ufeff")
    cheat = contains_cheat_marker(text)
    if cheat:
        return ArtifactAuditResult(False, (f"SRT_CHEAT_MARKER({cheat})",))
    blocks = [b.strip() for b in re.split(r"\r?\n\r?\n+", text.strip()) if b.strip()]
    if not blocks:
        return ArtifactAuditResult(False, ("SRT_EMPTY",))
    errors: list[str] = []
    prev_start = -1
    first_start: int | None = None
    for idx, blk in enumerate(blocks, start=1):
        lines = [ln.strip() for ln in blk.splitlines()]
        if len(lines) < 4:
            errors.append(f"SRT_MISSING_BILINGUAL_LINES@{idx}")
            break
        if lines[0] != str(idx):
            errors.append(f"SRT_BAD_CUE_INDEX@{idx}: got {lines[0]!r}")
            break
        m = SRT_TIMECODE_RE.match(lines[1])
        if not m:
            errors.append(f"SRT_BAD_TIMECODE@{idx}")
            break
        start_ms = _srt_ts_to_ms(m, 1)
        end_ms = _srt_ts_to_ms(m, 5)
        if start_ms is None or end_ms is None:
            errors.append(f"SRT_INVALID_CLOCK_FIELD@{idx}")
            break
        if end_ms <= start_ms:
            errors.append(f"SRT_NON_POSITIVE_DURATION@{idx}")
            break
        if start_ms < prev_start:
            errors.append(f"SRT_NON_MONOTONIC@{idx}")
            break
        non_empty_text = [ln for ln in lines[2:] if ln]
        if len(non_empty_text) < 2:
            errors.append(f"SRT_NOT_BILINGUAL@{idx}")
            break
        if first_start is None:
            first_start = start_ms
        prev_start = start_ms
    return ArtifactAuditResult(
        ok=not errors,
        errors=tuple(errors),
        metadata={"cue_count": len(blocks), "first_start_ms": first_start},
    )


def inspect_apksigner_artifact(path: Path, canonical_cert_sha: str) -> ArtifactAuditResult:
    """Validate apksigner output confirms verification passed AND matches canonical SHA-256."""
    text = path.read_text(encoding="utf-8", errors="replace")
    if not text.strip():
        return ArtifactAuditResult(False, ("ARTIFACT_EMPTY_OR_WHITESPACE_ONLY",))
    errors: list[str] = []
    cheat = contains_cheat_marker(text)
    if cheat:
        errors.append(f"ARTIFACT_CHEAT_MARKER({cheat})")
    for pat in APKSIGNER_FAIL_PATTERNS:
        if pat.search(text):
            errors.append(f"APKSIGNER_VERIFICATION_FAILED_TEXT({pat.pattern})")
            break
    if not APKSIGNER_OK_RE.search(text):
        errors.append("APKSIGNER_MISSING_VERIFIED_CONFIRMATION")
    norm_lower = text.lower().replace(":", "")
    if canonical_cert_sha.lower().replace(":", "") not in norm_lower:
        errors.append(f"ARTIFACT_MISSING_REQUIRED_TOKEN({canonical_cert_sha})")
    return ArtifactAuditResult(ok=not errors, errors=tuple(errors))


def inspect_generic_text_artifact(
    path: Path,
    *,
    required_substrings: Sequence[str] = (),
    expect_json: bool = False,
) -> ArtifactAuditResult:
    """Verify non-whitespace text/JSON artifacts with zero cheat markers or NaN/Inf."""
    raw = path.read_bytes()
    if not raw:
        return ArtifactAuditResult(False, ("ARTIFACT_EMPTY",))
    text = raw.decode("utf-8", errors="replace")
    if not text.strip():
        return ArtifactAuditResult(False, ("ARTIFACT_EMPTY_OR_WHITESPACE_ONLY",))
    errors: list[str] = []
    meta: dict[str, object] | None = None
    cheat = contains_cheat_marker(text)
    if cheat:
        errors.append(f"ARTIFACT_CHEAT_MARKER({cheat})")
    if expect_json:
        try:
            parsed = json.loads(text, parse_constant=reject_json_constant)
            if not isinstance(parsed, dict) or not parsed:
                errors.append("METRICS_JSON_MUST_BE_NONEMPTY_OBJECT")
            else:
                meta = {"parsed_json": parsed}
        except (json.JSONDecodeError, ValueError) as exc:
            errors.append(f"METRICS_JSON_INVALID: {exc}")
    norm_lower = text.lower().replace(":", "")
    for sub in required_substrings:
        if sub.lower().replace(":", "") not in norm_lower:
            errors.append(f"ARTIFACT_MISSING_REQUIRED_TOKEN({sub})")
    return ArtifactAuditResult(ok=not errors, errors=tuple(errors), metadata=meta)
