"""Audit every Studio board, its stage variants, Dart sources and font coverage."""

import argparse
from collections import defaultdict
from concurrent.futures import ProcessPoolExecutor
import hashlib
import json
import math
import os
from pathlib import Path
import re
import struct
import time
import unicodedata
import zlib

if __package__:
    from . import prepare
else:
    import prepare

HERE = Path(__file__).resolve().parent
PNG = b"\x89PNG\r\n\x1a\n"
CHANNELS = {0: 1, 2: 3, 3: 1, 4: 2, 6: 4}
CATEGORIES = ("overflow_stripes", "red_error_screens", "blank_or_tiny_outliers")


def chunk(kind, payload):
    body = kind + payload
    return struct.pack(">I", len(payload)) + body + struct.pack(">I", zlib.crc32(body))


def encode_png(w, h, pixels):
    if len(pixels) != w * h * 4:
        raise ValueError("Expected RGBA pixels")
    header = struct.pack(">IIBBBBB", w, h, 8, 6, 0, 0, 0)
    raw = b"".join(b"\0" + pixels[i:i+w*4] for i in range(0, len(pixels), w*4))
    return PNG + chunk(b"IHDR", header) + chunk(b"IDAT", zlib.compress(raw, 3)) + chunk(b"IEND", b"")


def unfilter(raw, stride, channels):
    result = bytearray()
    previous = zero = bytes(stride)
    # Add all Up residuals at once, isolating the high bits to avoid byte carries.
    low = int.from_bytes(b"\x7f" * stride, "little")
    high = int.from_bytes(b"\x80" * stride, "little")
    for pos in range(0, len(raw), stride + 1):
        mode = raw[pos]
        row = raw[pos+1:pos+stride+1]
        if mode == 2:
            if row == zero:
                row = previous
            else:
                a, b = int.from_bytes(row, "little"), int.from_bytes(previous, "little")
                row = (((a & low) + (b & low)) ^ ((a ^ b) & high)).to_bytes(stride, "little")
        elif mode == 1:
            row = bytearray(row)
            for i in range(channels, stride):
                row[i] = (row[i] + row[i-channels]) & 255
        elif mode in (3, 4):
            row = bytearray(row)
            for i in range(stride):
                left = row[i-channels] if i >= channels else 0
                up = previous[i]
                if mode == 3:
                    p = (left + up) >> 1
                else:
                    corner = previous[i-channels] if i >= channels else 0
                    if corner == up:
                        p = left
                    elif corner == left:
                        p = up
                    else:
                        a, b = up - corner, left - corner
                        c = abs(a + b)
                        p = left if abs(a) <= min(abs(b), c) else up if abs(b) <= c else corner
                row[i] = (row[i] + p) & 255
        elif mode:
            raise ValueError("Unknown PNG filter")
        result.extend(row)
        previous = row
    return result


def decode_png(data):
    if not data.startswith(PNG):
        raise ValueError("Bad signature")
    pos = 8
    compressed = bytearray()
    palette = transparency = last = b""
    while pos + 12 <= len(data):
        size, kind = struct.unpack_from(">I4s", data, pos)
        end = pos + 8 + size
        if end + 4 > len(data) or zlib.crc32(data[pos+4:end]) != struct.unpack_from(">I", data, end)[0]:
            raise ValueError("Truncated chunk or bad CRC")
        body = data[pos+8:end]
        pos = end + 4
        if not last:
            if kind != b"IHDR":
                raise ValueError("Missing IHDR")
            w, h, depth, color, comp, filt, inter = struct.unpack(">IIBBBBB", body)
            if not w or not h or depth != 8 or color not in CHANNELS or comp or filt or inter:
                raise ValueError("Expected non-interlaced 8-bit PNG")
        elif kind == b"IDAT":
            if compressed and last != kind:
                raise ValueError("Nonconsecutive IDAT")
            compressed.extend(body)
        elif kind == b"IEND":
            if size or pos != len(data) or not compressed:
                raise ValueError("Invalid IDAT/IEND")
            break
        elif kind == b"PLTE":
            palette = body
        elif kind == b"tRNS":
            transparency = body
        elif not kind[0] & 32:
            raise ValueError("Unexpected critical chunk")
        last = kind
    else:
        raise ValueError("Missing IEND")
    channels = CHANNELS[color]
    expected = h * (w * channels + 1)
    stream = zlib.decompressobj()
    raw = stream.decompress(compressed, expected + 1)
    if len(raw) != expected or not stream.eof or stream.unused_data:
        raise ValueError("Invalid image data")
    pixels = unfilter(raw, w * channels, channels)
    if color == 6:
        return w, h, bytes(pixels)
    if color == 3:
        if len(palette) % 3 or max(pixels) >= len(palette) // 3:
            raise ValueError("Bad palette")
        table = [palette[i:i+3] + (transparency[i//3:i//3+1] or b"\xff")
                 for i in range(0, len(palette), 3)]
        return w, h, b"".join(map(table.__getitem__, pixels))
    rgba = bytearray(b"\xff") * (w * h * 4)
    for c in range(3):
        rgba[c::4] = pixels[c if color == 2 else 0::channels]
    if color == 4:
        rgba[3::4] = pixels[1::2]
    elif transparency:
        for i in range(w * h):
            if pixels[i*channels:(i+1)*channels] == transparency[1::2]:
                rgba[4*i+3] = 0
    return w, h, bytes(rgba)


def stripe_lines(line):
    # A transition is anchored at the start of the next colored segment.
    edges = []
    end = -3
    for m in re.finditer(b"Y+|D+", line):
        if m.start() - end > 2:
            if len(edges) >= 3 and end - start >= 14:
                yield start, end, edges
            start, edges = m.start(), []
        elif line[m.start()] != line[end-1]:
            edges.append((m.start(), line[m.start()]))
        end = m.end()
    if len(edges) >= 3 and end - start >= 14:
        yield start, end, edges


def stripes(mask, w, h):
    count = best = 0
    bbox = None
    for vertical in (False, True):
        previous = []
        for i in range(w if vertical else h):
            line = mask[i::w] if vertical else mask[i*w:(i+1)*w]
            runs = list(stripe_lines(line)) if line.count(b"Y") >= 2 else []
            for left, right, edges in runs:
                for a, b, prior in previous:
                    if min(right, b) - max(left, a) < 11:
                        continue
                    aligned = set(prior)
                    if any(sum((x+d, c) in aligned for x, c in edges) >= 3 for d in (-2, -1, 1, 2)):
                        count += 1
                        best = max(best, len(edges), len(prior))
                        if bbox is None:
                            box = [min(left, a), i-1, max(right, b)-1, i]
                            bbox = [box[1], box[0], box[3], box[2]] if vertical else box
                        break
            previous = runs
    if count:
        return dict(stripe_runs=count, max_transitions=best, sample_bbox=bbox)


# Intersect channel flags in C before checking the remaining cross-channel inequalities.
TABLES = [bytes((i <= 60) + 2*yellow(i) + 4*red(i) for i in range(256))
          for yellow, red in ((lambda i: i >= 200, lambda i: i >= 120),
                              (lambda i: i >= 175, lambda i: i <= 45),
                              (lambda i: i <= 75, lambda i: i <= 45))]


def flatten_rgba(w, h, pixels, bg=255):
    if len(pixels) != w * h * 4:
        raise ValueError("Expected RGBA pixels")
    alpha = bytes(pixels[3::4])
    if alpha == b"\xff" * (w * h):
        return pixels
    out = bytearray(pixels)
    for i, a in enumerate(alpha):
        if a != 255:
            p = i * 4
            inv = bg * (255 - a)
            out[p] = (out[p] * a + inv + 127) // 255
            out[p + 1] = (out[p + 1] * a + inv + 127) // 255
            out[p + 2] = (out[p + 2] * a + inv + 127) // 255
            out[p + 3] = 255
    return bytes(out)


def hazards(w, h, pixels):
    pixels = flatten_rgba(w, h, pixels)
    r, g, b = pixels[::4], pixels[1::4], pixels[2::4]
    size = w * h
    a, c, d = (int.from_bytes(ch.translate(t), "little") for ch, t in zip((r, g, b), TABLES))
    mask = bytearray((a & c & d).to_bytes(size, "little"))
    yellow = []
    for m in re.finditer(b"\x02", mask):
        i = m.start()
        yellow.append(i)
        if r[i]-b[i] >= 135 and g[i]-b[i] >= 115:
            mask[i] = 89  # Y
    overflow = stripes(mask.replace(b"\x01", b"D"), w, h) if len(yellow) >= 4 else None
    if mask.count(4) * 100 < 6 * size:
        return overflow, None
    for m in re.finditer(b"\x04", mask):
        i = m.start()
        if r[i] < 3 * max(g[i], b[i]):
            mask[i] = 0
    red = mask.count(4)
    # Require red on opposite sides of the lettering, never wrap across rows.
    embedded = 0
    for i in yellow:
        if g[i] >= 185 and b[i] <= 70:
            x, y = i % w, i // w
            if (4 in mask[i-min(x, 5):i] and 4 in mask[i+1:i+min(w-x, 6)] or
                    4 in mask[i-min(y, 5)*w:i:w] and 4 in mask[i+w:i+6*w:w]):
                embedded += 1
    if red * 100 >= (6 if embedded else 12) * size:
        return overflow, dict(red_ratio=red / size, yellow_on_red_pixels=embedded)
    return overflow, None


def outlier(w, h, pixels, size):
    pixels = flatten_rgba(w, h, pixels)
    colors = set()
    total = squares = n = 0
    for y in range(0, h, (h+47)//48):
        for x in range(4*w*y, 4*w*(y+1), 4*((w+47)//48)):
            rgb = pixels[x:x+3]
            colors.add(rgb)
            value = 299*rgb[0] + 587*rgb[1] + 114*rgb[2]
            total += value
            squares += value * value
            n += 1
    std = math.sqrt(n*squares - total*total) / (1000*n)
    reasons = [name for name, hit in (("low_luma_std", std < 6), ("few_colors", len(colors) < 10),
                                      ("tiny_file", size < 2500)) if hit]
    if reasons:
        return dict(width=w, height=h, bytes=size, luma_std=round(std, 4),
                    unique_colors=len(colors), reasons=reasons)


def scan_frame(path):
    digest = None
    try:
        data = Path(path).read_bytes()
        digest = hashlib.sha256(data).hexdigest()
        w, h, pixels = decode_png(data)
    except (OSError, ValueError, OverflowError, struct.error, zlib.error) as exc:
        return digest, str(exc), ()
    pixels = flatten_rgba(w, h, pixels)
    return digest, (w, h), (*hazards(w, h, pixels), outlier(w, h, pixels, len(data)))


def duplicates(hashes, extensions):
    buckets = defaultdict(set)
    for key, digest in hashes.items():
        identity, profile, *stage = key.split("--")
        buckets[identity, profile, digest].add(stage[0] if stage else "main")
    result = {"base_identical_stages": [], "extension_identical_stages": []}
    for (identity, profile, digest), stages in sorted(buckets.items()):
        if len(stages) > 1:
            kind = "extension" if identity in extensions else "base"
            result[kind + "_identical_stages"].append(dict(
                identity=identity, profile=profile, sha256=digest, stages=sorted(stages)))
    return result


def cmap(path):
    data = path.read_bytes()

    def u16(offset):
        return struct.unpack_from(">H", data, offset)[0]

    def u32(offset):
        return struct.unpack_from(">I", data, offset)[0]

    base = next(u32(i+8) for i in range(12, 12+16*u16(4), 16) if data[i:i+4] == b"cmap")
    offsets = {base + u32(i+4) for i in range(base+4, base+4+8*u16(base+2), 8)
               if u16(i) == 0 or (u16(i) == 3 and u16(i+2) in (1, 10))}
    covered = set()
    for sub in offsets:
        if u16(sub) == 12:
            for i in range(sub+16, sub+16+12*u32(sub+12), 12):
                start, end, glyph = struct.unpack_from(">III", data, i)
                covered.update(range(start + (glyph == 0), end+1))
        elif u16(sub) == 4:
            span = u16(sub+6)
            for i in range(sub+14, sub+14+span, 2):
                start = u16(i+span+2)
                delta = u16(i+2*span+2)
                pos = i+3*span+2
                offset = u16(pos)
                for code in range(start, u16(i)+1):
                    glyph = u16(pos+offset+2*(code-start)) if offset else code
                    if (glyph or not offset) and (glyph+delta) & 65535:
                        covered.add(code)
    return covered


TOKEN = re.compile(r"""//[^\n]*|/\*.*?\*/|r?(?P<q>'''|\"\"\"|'|")(?:\\.|(?!(?P=q))[^\\])*(?P=q)""", re.S)
STR_LIT = re.compile(r"""r?(?P<q>'''|\"\"\"|'|")(?:\\.|(?!(?P=q))[^\\])*(?P=q)""", re.S)
ESCAPE = re.compile(r"\\(?:u(?:\{([0-9a-fA-F]{1,6})\}|([0-9a-fA-F]{4}))|x([0-9a-fA-F]{2})|.)")
ID_EXPR = r"(?:\bspec\.id|(?<![.\w])id)\b"


def _unquote(match):
    text, q = match[0], match["q"]
    raw = text.startswith("r")
    value = text[len(q) + raw:-len(q)]
    return value if raw else ESCAPE.sub(
        lambda m: chr(int(m[1] or m[2] or m[3], 16)) if m.lastindex else m[0][-1], value)


def _strip_comments(source):
    return TOKEN.sub(lambda m: m[0] if m["q"] else re.sub(r"[^\n]", " ", m[0]), source)


def dart_parts(source):
    literals, comments = [], []

    def remove(match):
        text = match[0]
        if match["q"]:
            literals.append(_unquote(match))
        else:
            comments.append((match.start(), text))
        return re.sub(r"[^\n]", " ", text)

    return TOKEN.sub(remove, source), literals, comments


def _balanced_call(code, start):
    depth = 0
    for i in range(start, len(code)):
        ch = code[i]
        if ch == "(":
            depth += 1
        elif ch == ")":
            depth -= 1
            if depth == 0:
                return code[start:i + 1]
    return code[start:]


def _walk_top(text, start=0):
    depth, i, n = 0, start, len(text)
    while i < n:
        sm = STR_LIT.match(text, i)
        if sm:
            i = sm.end()
            continue
        ch = text[i]
        if ch in "([{":
            yield i, ch, depth
            depth += 1
        elif ch in ")]}":
            depth -= 1
            yield i, ch, depth
        else:
            yield i, ch, depth
        i += 1


def _balanced_block(src, start, open_ch, close_ch):
    for i, ch, depth in _walk_top(src, start):
        if ch == close_ch and depth == 0:
            return src[start:i + 1], i + 1
    return src[start:], len(src)


def _extract_fn_body(src, match):
    _, pos = _balanced_block(src, match.end() - 1, "(", ")")
    while pos < len(src) and src[pos].isspace():
        pos += 1
    if pos < len(src) and src[pos] == "{":
        return _balanced_block(src, pos, "{", "}")[0]
    if src[pos:pos + 2] == "=>":
        for i, ch, depth in _walk_top(src, pos + 2):
            if ch == ";" and depth == 0:
                return src[pos + 2:i]
        return src[pos + 2:]
    return ""


def _is_null_expr(expr):
    cleaned = re.sub(r"\s+", " ", expr.strip()).strip("{}; ").strip()
    return cleaned in ("", "null", "return null")


def _switch_arms(block):
    inner = block[1:-1]
    arrows = [i for i, ch, d in _walk_top(inner) if d == 0 and ch == "=" and inner[i:i + 2] == "=>"]
    if arrows:
        cuts = [0] + [i + 1 for i, ch, d in _walk_top(inner) if d == 0 and ch == ","] + [len(inner)]
        arms = []
        for s, e in zip(cuts, cuts[1:]):
            part = inner[s:e].rstrip(",")
            hit = next((i for i, ch, d in _walk_top(part) if d == 0 and ch == "=" and part[i:i + 2] == "=>"), -1)
            if hit >= 0:
                arms.append(([_unquote(m) for m in STR_LIT.finditer(part[:hit])], part[hit + 2:].strip()))
        return arms
    tokens = []
    for i, _, d in _walk_top(inner):
        if d == 0 and (i == 0 or not (inner[i - 1].isalnum() or inner[i - 1] == "_")):
            cm = re.match(r"(?:case|default)\b", inner[i:])
            if cm:
                colon = next((k for k, ch, dd in _walk_top(inner, i + cm.end()) if ch == ":" and dd == 0), -1)
                if colon != -1:
                    tokens.append((i, colon + 1, inner[i:colon]))
    arms, pending = [], []
    for idx, (s, e, head) in enumerate(tokens):
        nxt = tokens[idx + 1][0] if idx + 1 < len(tokens) else len(inner)
        body = inner[e:nxt].strip()
        pending = pending + [_unquote(m) for m in STR_LIT.finditer(head)] if head.startswith("case") else []
        if body:
            arms.append((list(pending), body))
            pending.clear()
    return arms


def _extract_map_entries(src, map_name):
    m = re.search(rf"\b{re.escape(map_name)}\s*=\s*(?:const\s+)?(?:<[^;={{}}]*>\s*)?\{{", src)
    if not m:
        return {}
    inner = _balanced_block(src, m.end() - 1, "{", "}")[0][1:-1]
    cuts = [0] + [i + 1 for i, ch, d in _walk_top(inner) if d == 0 and ch == ","] + [len(inner)]
    entries = {}
    for s, e in zip(cuts, cuts[1:]):
        part = inner[s:e].strip().rstrip(",").strip()
        sm = STR_LIT.match(part)
        if sm and part[sm.end():].lstrip().startswith(":"):
            entries[_unquote(sm)] = part[sm.end():].lstrip()[1:].strip()
    return entries


def _extract_if_branch(src, pos):
    while pos < len(src) and src[pos].isspace():
        pos += 1
    if pos < len(src) and src[pos] == "{":
        return _balanced_block(src, pos, "{", "}")
    for i, ch, depth in _walk_top(src, pos):
        if ch == ";" and depth == 0:
            return src[pos:i + 1], i + 1
    return src[pos:], len(src)


def _id_switches(body):
    out, pos = [], 0
    pat = re.compile(rf"\bswitch\s*\(\s*{ID_EXPR}\s*\)\s*\{{")
    while (m := pat.search(body, pos)):
        block, end = _balanced_block(body, m.end() - 1, "{", "}")
        out.append((m.start(), end, block))
        pos = end
    return out


ID_EQ_R = re.compile(rf"^\s*{ID_EXPR}\s*==\s*({STR_LIT.pattern})\s*$", re.S)
ID_EQ_L = re.compile(rf"^\s*({STR_LIT.pattern})\s*==\s*{ID_EXPR}\s*$", re.S)


def _id_ifs(body):
    out = []
    for m in re.finditer(r"\bif\s*\(", body):
        cond, after = _balanced_block(body, m.end() - 1, "(", ")")
        inner = cond[1:-1]
        hit = ID_EQ_R.match(inner) or ID_EQ_L.match(inner)
        if hit:
            branch, end = _extract_if_branch(body, after)
            out.append((m.start(), end, _unquote(STR_LIT.match(hit[1])), branch))
    return out


def _builder_handled_ids(src, body):
    switches, ifs = _id_switches(body), _id_ifs(body)
    maps = list(re.finditer(rf"\b([A-Za-z_]\w*)\s*\[\s*{ID_EXPR}\s*\]", body))
    if not (switches or ifs or maps):
        return None
    handled = set()
    for _, _, block in switches:
        for arm_ids, expr in _switch_arms(block):
            if arm_ids and not _is_null_expr(expr):
                handled.update(arm_ids)
    for m in maps:
        handled.update(k for k, v in _extract_map_entries(src, m[1]).items() if not _is_null_expr(v))
    for _, _, eid, branch in ifs:
        if not _is_null_expr(branch):
            handled.add(eid)
    return handled


def _parse_dispatch(src):
    has_source_map, source_map = False, {}
    sm_fn = re.search(r"^\s*String\??\s+studioSourceExt64\s*\(", src, re.M)
    if sm_fn:
        has_source_map = True
        sbody = _extract_fn_body(src, sm_fn)
        for _, _, block in _id_switches(sbody):
            for arm_ids, expr in _switch_arms(block):
                lit = STR_LIT.search(expr)
                if arm_ids and lit and not _is_null_expr(expr):
                    target = Path(_unquote(lit)).name
                    for eid in arm_ids:
                        source_map[eid] = target
    dispatched_builders, chain_builders, direct_ids, blocked_ids = set(), set(), set(), set()
    explicit_routes = defaultdict(set)
    bd_fn = re.search(r"^\s*Widget\??\s+buildStudioExtension64\s*\(", src, re.M)
    if bd_fn:
        dbody = _extract_fn_body(src, bd_fn)
        dispatched_builders.update(re.findall(r"\b(buildExt\w+)\s*\(", dbody))
        masked = list(dbody)
        for s, e, block in _id_switches(dbody):
            masked[s:e] = " " * (e - s)
            for arm_ids, expr in _switch_arms(block):
                arm_builders = set(re.findall(r"\b(buildExt\w+)\s*\(", expr))
                if not arm_ids:
                    chain_builders.update(arm_builders)
                elif _is_null_expr(expr):
                    blocked_ids.update(arm_ids)
                elif arm_builders:
                    for eid in arm_ids:
                        explicit_routes[eid].update(arm_builders)
                else:
                    direct_ids.update(arm_ids)
        rest = "".join(masked)
        for s, e, eid, branch in _id_ifs(rest):
            masked[s:e] = " " * (e - s)
            if _is_null_expr(branch):
                blocked_ids.add(eid)
            else:
                br_builders = set(re.findall(r"\b(buildExt\w+)\s*\(", branch))
                if br_builders:
                    explicit_routes[eid].update(br_builders)
                else:
                    direct_ids.add(eid)
        rest = "".join(masked)
        for m in re.finditer(rf"\b([A-Za-z_]\w*)\s*\[\s*{ID_EXPR}\s*\]", rest):
            for k, v in _extract_map_entries(src, m[1]).items():
                if _is_null_expr(v):
                    blocked_ids.add(k)
                elif (mb := set(re.findall(r"\b(buildExt\w+)\b", v))):
                    explicit_routes[k].update(mb)
                    dispatched_builders.update(mb)
                else:
                    direct_ids.add(k)
        chain_builders.update(re.findall(r"\b(buildExt\w+)\s*\(", rest))
    return has_source_map, source_map, dispatched_builders, chain_builders, explicit_routes, direct_ids, blocked_ids


def scan_sources(studio, extensions):
    root = studio.parent.parent
    native = root / "native/astra_ui/lib/src"
    primary = studio / "samples/NotoSansSC.ttf"
    normal = cmap(primary if primary.exists() else studio.parent / "assets/NotoSansSC.ttf")
    hangul = cmap(studio / "fonts/HangulSample.ttf")
    glyphs = {"missing_glyphs": [], "covered_by_hangul_fallback": [], "language_selector_script": []}
    missing = defaultdict(list)
    ui = {k: [] for k in ("RoomSheetTitle", "showDialog", "showModalBottomSheet", "TODO", "FIXME",
                          "monospace_font_drops", "astra_theme_missing_font_family")}
    builder_file, builder_ids, builder_null = {}, {}, set()
    dispatch_src = ""
    mono_re = re.compile(r"""fontFamily\s*:\s*['"]monospace['"]""")
    theme_re = re.compile(r"\bAstraTheme\s*\.\s*build\s*\(")
    for directory in (native, studio / "lib"):
        for path in sorted(directory.rglob("*.dart")):
            name = path.relative_to(root).as_posix()
            source = path.read_text(encoding="utf-8-sig")
            code, strings, comments = dart_parts(source)
            nocomments = _strip_comments(source)
            for m in mono_re.finditer(nocomments):
                ui["monospace_font_drops"].append(name + ":" + str(nocomments.count("\n", 0, m.start()) + 1))
            for m in theme_re.finditer(code):
                if not re.search(r"\bfontFamily\s*:", _balanced_call(code, m.end() - 1)):
                    ui["astra_theme_missing_font_family"].append(name + ":" + str(code.count("\n", 0, m.start()) + 1))
            for ch in set("".join(strings)):
                if ord(ch) > 127 and ord(ch) not in normal and unicodedata.category(ch) not in ("Cf", "Cc", "Cs"):
                    missing[ch].append(name)
            if native / "studio64" not in path.parents:
                continue
            if path.name == "ext_dispatch.dart":
                dispatch_src = nocomments
            elif path.name.startswith("ext_"):
                for bm in re.finditer(r"^\s*Widget\??\s+(buildExt\w+)\s*\(", nocomments, re.M):
                    bname = bm[1]
                    body = _extract_fn_body(nocomments, bm)
                    builder_file[bname] = path.name
                    builder_ids[bname] = _builder_handled_ids(nocomments, body)
                    if _is_null_expr(body):
                        builder_null.add(bname)
            for offset, comment in comments:
                for m in re.finditer(r"\b(?:TODO|FIXME)\b", comment):
                    ui[m[0]].append(name + ":" + str(source.count("\n", 0, offset+m.start())+1))
            depth = panel = 0
            for m in re.finditer(r"\bclass\s+PanelHost64\b[^{]*\{|[{}]|\bRoomSheetTitle\b|"
                                 r"\b(?:showDialog|showModalBottomSheet)\b(?=\s*(?:<[^;()]*>)?\s*\()", code):
                token = m[0]
                if token.endswith("{"):
                    depth += 1
                    if token != "{":
                        panel = depth
                elif token == "}":
                    if depth == panel:
                        panel = 0
                    depth -= 1
                elif token != "showDialog" or not (panel or re.search(r"\bPanelHost64\s*\.\s*$", code[:m.start()])):
                    ui[token].append(name + ":" + str(code.count("\n", 0, m.start())+1))
    for ch, files in sorted(missing.items()):
        cp = ord(ch)
        if cp in hangul:
            group = "covered_by_hangul_fallback"
        elif 0x0E00 <= cp <= 0x0E7F:
            group = "language_selector_script"
        else:
            group = "missing_glyphs"
        glyphs[group].append(dict(char=ch, codepoint=f"U+{cp:04X}", files_sample=files[:4]))
    has_source_map, source_map, dispatched_builders, chain_builders, explicit_routes, direct_ids, blocked_ids = (
        _parse_dispatch(dispatch_src))
    unreferenced, mismatched = [], []
    for eid in sorted(extensions):
        routed_files = set()
        if eid in direct_ids:
            routed_files.add("ext_dispatch.dart")
        for bname in sorted(explicit_routes.get(eid, ())):
            if bname not in builder_file:
                mismatched.append(f"{eid}: unknown dispatched builder {bname}")
            elif bname in builder_null or (builder_ids[bname] is not None and eid not in builder_ids[bname]):
                mismatched.append(f"{eid}: {bname} ({builder_file[bname]}) does not handle {eid}")
            else:
                routed_files.add(builder_file[bname])
        if eid not in blocked_ids:
            for bname in chain_builders:
                if bname in builder_file and builder_ids[bname] and eid in builder_ids[bname]:
                    routed_files.add(builder_file[bname])
        if not routed_files:
            unreferenced.append(eid)
        elif has_source_map:
            mapped = source_map.get(eid)
            if mapped is None:
                mismatched.append(f"{eid}: missing studioSourceExt64 route (dispatched={','.join(sorted(routed_files))})")
            elif mapped not in routed_files:
                mismatched.append(f"{eid}: studioSourceExt64={mapped} != dispatched={','.join(sorted(routed_files))}")
    ui["unreferenced_extension_ids"] = unreferenced
    ui["mismatched_extension_routes"] = mismatched
    ui["undispatched_builders"] = sorted(set(builder_file) - dispatched_builders)
    return glyphs, dict(ui)


# Five columns per glyph, least significant bit at the top.
FONT = dict(zip("0123456789ABCDEFGHIJKLMNOPQRSTUVWXYZ#-_. /:",
    (bytes.fromhex(s) for s in """3e5149453e 00427f4000 4261514946 2141454b31 1814127f10
    2745454539 3c4a494930 0171090503 3649494936 064949291e 7e1111117e 7f49494936
    3e41414122 7f4141221c 7f49494941 7f09090901 3e4149497a 7f0808087f 00417f4100
    2040413f01 7f08142241 7f40404040 7f020c027f 7f0408107f 3e4141413e 7f09090906
    3e4151215e 7f09192946 2649494932 01017f0101 3f4040403f 1f2040201f 3f4038403f
    6314081463 0708700807 6151494543 147f147f14 0808080808 4040404040 0060600000
    0000000000 2010080402 0036360000""".split())))


def contact_sheets(directory, category, hits, paths):
    directory.mkdir(parents=True, exist_ok=True)
    saved = []
    border = bytes.fromhex(("ffcf40ff", "fa5252ff", "69bcffff")[CATEGORIES.index(category)])
    tw = max(240, 6 * (max(len(hit["key"]) for hit in hits) + 8))
    width = tw * 4
    for base in range(0, len(hits), 24):
        batch = hits[base:base+24]
        height = 180 * math.ceil(len(batch)/4)
        canvas = bytearray(b"\x14\x18\x20\xff") * (width * height)
        for j, hit in enumerate(batch):
            x, y = j % 4 * tw + 4, j // 4 * 180 + 4
            label = f"#{base+j+1} " + hit["key"]
            for k, char in enumerate(label.upper()):
                for dx, bits in enumerate(FONT.get(char, b"\x02\x01\x51\x09\x06")):
                    for dy in range(7):
                        if bits & (1 << dy):
                            p = ((y+dy)*width+x+k*6+dx)*4
                            canvas[p:p+4] = b"\xff"*4
            w, h, pixels = decode_png(paths[hit["key"]].read_bytes())
            scale = min((tw-12)/w, 154/h, 1)
            dw, dh = max(1, int(w*scale)), max(1, int(h*scale))
            offsets = [4*(i*w//dw) for i in range(dw)]
            for row in range(-2, dh+2):
                p = ((y+14+row)*width+x+(tw-8-dw)//2-2)*4
                line = border*(dw+4)
                if 0 <= row < dh:
                    src = row*h//dh*w*4
                    line = border*2 + b"".join(pixels[src+i:src+i+4] for i in offsets) + border*2
                canvas[p:p+len(line)] = line
        path = directory / f"{category}_sheet_{base//24+1:02d}.png"
        path.write_bytes(encode_png(width, height, canvas))
        saved.append(str(path))
    return saved


def read_json(path):
    return json.loads(path.read_text(encoding="utf-8-sig"))


def review_archive_integrity(studio, base, ext, report=None, frames_dir=None):
    if not (studio / "review").is_dir():
        return {"ok": False, "error": "Missing review archive"}
    errors = prepare.review_archive_errors(studio / "review", base)
    if errors["malformed_rows"]:
        return dict(ok=False, pending_extension_reviews=[], **errors)
    meta = prepare.build_review_meta(ext, studio / "review", audit_report=report,
                                     frames_dir=frames_dir or studio / "frames")
    expected = {row[0] for row in ext["boards"]}
    reviews = meta["extension_reviews"]
    errors["missing_extension_reviews"] = sorted(expected - reviews.keys())
    errors["pending_extension_reviews"] = sorted(k for k, v in reviews.items() if v["status"] == "pending_audit")
    if len(base["boards"]) == 10139 and len(expected) != 511:
        errors["cardinality_errors"].append(f"extension_reviews: {len(expected)}")
    return dict(ok=not any(errors.values()), **errors, **meta["stats"])


def audit(studio, workers, sheets=None, gaps=None):
    start = time.perf_counter()
    base, ext = (read_json(studio / "assets" / name) for name in ("catalog.json", "catalog_extensions.json"))
    expected = {row[0]: row[1:3] for row in base["boards"] + ext["boards"]}
    frames = studio / "frames"
    paths = {p.relative_to(frames).as_posix()[:-4]: p for p in sorted(frames.rglob("*"))
             if p.suffix.lower() == ".png" and p.is_file()}
    inventory = dict(missing_frames=sorted(expected.keys()-paths.keys()),
                     orphan_frames=sorted(paths.keys()-expected.keys()), corrupt_frames=[], dimension_mismatches=[])
    summary = dict(workers=workers, expected_boards=len(expected), frames_found=len(paths),
                   extension_packs=len(ext.get("packs", [])),
                   base_boards=len(base["boards"]), extension_boards=len(ext["boards"]),
                   base_identities=len(base["entries"]), extension_identities=len(ext["entries"]),
                   identities=len(base["entries"])+len(ext["entries"]), hashed_frames=0)
    report = dict(summary=summary, inventory=inventory, contact_sheets={},
                  blueprint_gaps=read_json(gaps) if gaps else [], **{k: [] for k in CATEGORIES})
    hashes = {}
    with ProcessPoolExecutor(max_workers=workers) as pool:
        for key, (digest, dims, hits) in zip(paths, pool.map(scan_frame, map(str, paths.values()), chunksize=12)):
            summary["hashed_frames"] += int(digest is not None)
            if isinstance(dims, str):
                inventory["corrupt_frames"].append(dict(key=key, error=dims))
                continue
            if digest and key in expected:
                hashes[key] = digest
            if key in expected:
                target = [v*.35 for v in expected[key]]
                if any(abs(a-b) > 1 for a, b in zip(dims, target)):
                    inventory["dimension_mismatches"].append(dict(key=key, actual=dims, expected=target))
            for category, hit in zip(CATEGORIES, hits):
                if hit:
                    report[category].append(dict(key=key, is_extension=key.split("--")[0] in ext["entries"], **hit))
    summary["decoded_frames"] = len(paths)-len(inventory["corrupt_frames"])
    dup = report["duplicate_stages"] = duplicates(hashes, ext["entries"])
    for kind, suffix in (("base", "base"), ("extension", "ext")):
        groups = dup[kind+"_identical_stages"]
        summary["identical_stage_groups_"+suffix] = len(groups)
        summary["identical_stage_pairs_"+suffix] = sum(math.comb(len(g["stages"]), 2) for g in groups)
    glyphs, ui = scan_sources(studio, ext["entries"])
    report.update(font_glyph_audit=glyphs, static_ui_scan=ui)
    for category in CATEGORIES:
        summary[category] = len(report[category])
        if sheets and report[category]:
            report["contact_sheets"][category] = contact_sheets(sheets, category, report[category], paths)
    for section in (inventory, glyphs, ui):
        summary.update({key: len(values) for key, values in section.items()})
    ext_keys = {row[0] for row in ext["boards"]}
    defective_keys = {
        hit["key"]
        for hits in (inventory["corrupt_frames"], inventory["dimension_mismatches"],
                     report["overflow_stripes"], report["red_error_screens"])
        for hit in hits
    }
    report["audited_extension_hashes"] = {
        k: hashes[k] for k in sorted(ext_keys) if k in hashes and k not in defective_keys
    }
    archive = report["review_archive_integrity"] = review_archive_integrity(
        studio, base, ext, report=report, frames_dir=frames)
    summary["review_archive_integrity"] = archive["ok"]
    summary["contact_sheets"] = sum(map(len, report["contact_sheets"].values()))
    bg = report["blueprint_gaps"]
    summary["blueprint_gaps"] = len(bg["gaps"]) if isinstance(bg, dict) and isinstance(bg.get("gaps"), list) else len(bg)
    if isinstance(bg, dict) and "resolved_count" in bg:
        summary["blueprint_gaps_resolved"] = bg["resolved_count"]
    if isinstance(bg, dict) and "open_count" in bg:
        summary["blueprint_gaps_open"] = bg["open_count"]
    summary["elapsed_seconds"] = round(time.perf_counter()-start, 3)
    return report


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--studio-dir", type=Path, default=HERE)
    parser.add_argument("--write-report", type=Path)
    parser.add_argument("--contact-sheets", type=Path)
    parser.add_argument("--blueprint-gaps-json", type=Path)
    parser.add_argument("--workers", type=int, default=min(os.cpu_count() or 1, 61))
    args = parser.parse_args()
    report = audit(args.studio_dir.resolve(), args.workers, args.contact_sheets, args.blueprint_gaps_json)
    if args.write_report:
        args.write_report.parent.mkdir(parents=True, exist_ok=True)
        args.write_report.write_text(json.dumps(report, ensure_ascii=False, separators=(",", ":")), encoding="utf-8")
    print(json.dumps(report["summary"] if args.write_report else report, ensure_ascii=False))


if __name__ == "__main__":
    main()
