#!/usr/bin/env python3
"""Compare PNG frame trees using a pixel threshold and local luminance SSIM."""

from __future__ import annotations

import argparse
import io
import json
import struct
import zlib
from pathlib import Path

try:
    from PIL import Image
except ImportError:
    Image = None

PNG = b"\x89PNG\r\n\x1a\n"
CHANNELS = {0: 1, 2: 3, 3: 1, 4: 2, 6: 4}
C1 = (0.01 * 255) ** 2
C2 = (0.03 * 255) ** 2


def _unfilter(raw: bytes, width: int, height: int, channels: int) -> bytearray:
    stride = width * channels
    if len(raw) != height * (stride + 1):
        raise ValueError("Invalid PNG scanline length")
    result = bytearray()
    previous = bytes(stride)
    for offset in range(0, len(raw), stride + 1):
        mode = raw[offset]
        row = bytearray(raw[offset + 1:offset + 1 + stride])
        if mode == 1:
            for i in range(channels, stride):
                row[i] = (row[i] + row[i - channels]) & 255
        elif mode == 2:
            for i in range(stride):
                row[i] = (row[i] + previous[i]) & 255
        elif mode in (3, 4):
            for i in range(stride):
                left = row[i - channels] if i >= channels else 0
                up = previous[i]
                if mode == 3:
                    predictor = (left + up) // 2
                else:
                    corner = previous[i - channels] if i >= channels else 0
                    p = left + up - corner
                    a, b, c = abs(p - left), abs(p - up), abs(p - corner)
                    predictor = left if a <= b and a <= c else up if b <= c else corner
                row[i] = (row[i] + predictor) & 255
        elif mode != 0:
            raise ValueError(f"Unknown PNG filter {mode}")
        result.extend(row)
        previous = row
    return result


def _decode_png(data: bytes) -> tuple[int, int, bytes]:
    if not data.startswith(PNG):
        raise ValueError("Expected a PNG file")
    if Image is not None:
        with Image.open(io.BytesIO(data)) as image:
            return image.width, image.height, image.convert("RGBA").tobytes()

    offset = len(PNG)
    palette = transparency = b""
    compressed = bytearray()
    header = None
    while offset + 12 <= len(data):
        size, kind = struct.unpack_from(">I4s", data, offset)
        end = offset + 8 + size
        if end + 4 > len(data) or zlib.crc32(data[offset + 4:end]) != struct.unpack_from(">I", data, end)[0]:
            raise ValueError(f"Truncated PNG or invalid CRC for {kind!r}")
        chunk = data[offset + 8:end]
        offset = end + 4
        if kind == b"IHDR":
            header = struct.unpack(">IIBBBBB", chunk)
        elif kind == b"PLTE":
            palette = chunk
        elif kind == b"tRNS":
            transparency = chunk
        elif kind == b"IDAT":
            compressed.extend(chunk)
        elif kind == b"IEND":
            break
    else:
        raise ValueError("Missing PNG end chunk")
    if header is None:
        raise ValueError("Missing PNG header")
    width, height, depth, color, compression, filtering, interlace = header
    if not width or not height or depth != 8 or color not in CHANNELS or compression or filtering or interlace:
        raise ValueError("Expected non-interlaced 8-bit grayscale, indexed, RGB or RGBA PNG")
    channels = CHANNELS[color]
    pixels = _unfilter(zlib.decompress(compressed), width, height, channels)
    if color == 6:
        return width, height, bytes(pixels)

    if color == 3:
        if not palette or len(palette) % 3 or max(pixels) >= len(palette) // 3:
            raise ValueError("Invalid PNG palette or index")
        table = [palette[i:i + 3] + (transparency[i // 3:i // 3 + 1] or b"\xff")
                 for i in range(0, len(palette), 3)]
        rgba = bytearray()
        for index in pixels:
            rgba.extend(table[index])
    else:
        rgba = bytearray(b"\xff") * (width * height * 4)
        for c in range(3):
            channel = c if color == 2 else 0
            rgba[c::4] = pixels[channel::channels]
        if color == 4:
            rgba[3::4] = pixels[1::2]
        elif transparency:
            # tRNS stores each 8-bit sample in a big-endian 16-bit field.
            key = transparency[1::2]
            for i in range(0, len(pixels), channels):
                if pixels[i:i + channels] == key:
                    rgba[4 * (i // channels) + 3] = 0
    return width, height, bytes(rgba)


def _scores(a: bytes, b: bytes, width: int, height: int, tol: int) -> tuple[float, float]:
    """Area-weighted SSIM over 8x8 tiles, including partial tiles along both edges."""
    if a == b:
        return 0.0, 1.0
    changed = 0
    weighted = 0.0
    for top in range(0, height, 8):
        bottom = min(top + 8, height)
        for left in range(0, width, 8):
            right = min(left + 8, width)
            n = (bottom - top) * (right - left)
            sx = sy = sxx = syy = sxy = 0
            for y in range(top, bottom):
                start = y * width
                for i in range(4 * (start + left), 4 * (start + right), 4):
                    r, g, blue, alpha = a[i:i + 4]
                    rr, gg, bb, aa = b[i:i + 4]
                    if (abs(r - rr) > tol or abs(g - gg) > tol or
                            abs(blue - bb) > tol or abs(alpha - aa) > tol):
                        changed += 1
                    # Integer BT.601 luminance in thousandths avoids cancellation.
                    x = 299 * r + 587 * g + 114 * blue
                    z = 299 * rr + 587 * gg + 114 * bb
                    sx += x
                    sy += z
                    sxx += x * x
                    syy += z * z
                    sxy += x * z
            # Scale both SSIM factors by (1000*n)^2 for population moments.
            scale = (1000 * n) ** 2
            light = (2 * sx * sy + C1 * scale) / (sx * sx + sy * sy + C1 * scale)
            covariance = n * sxy - sx * sy
            variance_sum = n * (sxx + syy) - sx * sx - sy * sy
            weighted += n * light * (2 * covariance + C2 * scale) / (variance_sum + C2 * scale)
    count = width * height
    return changed / count, max(0.0, min(1.0, weighted / count))


def _frames(directory: Path) -> set[str]:
    if not directory.is_dir():
        raise NotADirectoryError(directory)
    return {p.relative_to(directory).as_posix() for p in directory.rglob("*")
            if p.suffix.lower() == ".png" and p.is_file()}


def audit_dirs(baseline_dir: Path, current_dir: Path, *, threshold: float = 0.002,
               channel_tol: int = 1) -> dict:
    """Check common frames. Missing frames fail the gate and new frames are informational."""
    if not 0 <= threshold <= 1 or not 0 <= channel_tol <= 255:
        raise ValueError("Expected threshold in [0, 1] and channel_tol in [0, 255]")
    baseline, current = _frames(baseline_dir), _frames(current_dir)
    missing = sorted(baseline - current)
    new = sorted(current - baseline)
    unchanged, changed = [], []
    for name in sorted(baseline & current):
        before = (baseline_dir / name).read_bytes()
        after = (current_dir / name).read_bytes()
        if before == after:
            unchanged.append(name)
            continue
        w, h, a = _decode_png(before)
        cw, ch, b = _decode_png(after)
        resized = (w, h) != (cw, ch)
        ratio, ssim = (1.0, 0.0) if resized else _scores(a, b, w, h, channel_tol)
        if ratio > threshold:
            changed.append({"file": name, "diff_ratio": ratio, "ssim": ssim,
                            "baseline_size": [w, h], "current_size": [cw, ch],
                            "size_changed": resized})
        else:
            unchanged.append(name)
    changed.sort(key=lambda item: (-item["diff_ratio"], item["ssim"]))
    return {
        "threshold": threshold, "channel_tol": channel_tol,
        "total_checked": len(unchanged) + len(changed),
        "unchanged_count": len(unchanged), "changed_count": len(changed),
        "missing_count": len(missing), "new_count": len(new),
        "passed": not changed and not missing,
        "unchanged": unchanged, "changed": changed, "missing": missing, "new": new,
    }


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("baseline_dir", type=Path)
    parser.add_argument("current_dir", type=Path)
    parser.add_argument("--out", type=Path)
    parser.add_argument("--threshold", type=float, default=0.002)
    parser.add_argument("--channel-tol", type=int, default=1)
    parser.add_argument("--fail-on-diff", action="store_true")
    args = parser.parse_args()
    report = audit_dirs(args.baseline_dir, args.current_dir, threshold=args.threshold,
                        channel_tol=args.channel_tol)
    if args.out:
        args.out.parent.mkdir(parents=True, exist_ok=True)
        args.out.write_text(json.dumps(report, ensure_ascii=False, indent=2) + "\n", encoding="utf-8")
    print("PASS" if report["passed"] else "FAIL",
          "{total_checked} checked, {unchanged_count} unchanged, {changed_count} changed, "
          "{missing_count} missing, {new_count} new".format(**report))
    return int(args.fail_on_diff and not report["passed"])


if __name__ == "__main__":
    raise SystemExit(main())
