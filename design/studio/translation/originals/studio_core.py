# -*- coding: utf-8 -*-
import os
import subprocess
from pathlib import Path

GEN_DIR = Path(__file__).resolve().parent
BRAIN_DIR = GEN_DIR.parent
CHROME_EXE = os.environ.get("STUDIO_CHROMIUM")

# Exact PureLive Studio (astra-6.3-max) Style A 2px rounded-cap SVG icons
def icon(name: str, size: int = 20, color: str = "currentColor", active: bool = False, fill_tint: str = None) -> str:
    sw = "2" if size >= 20 else "1.9"
    # Active interior soft tint (distinct from --soft container background)
    tint = fill_tint if fill_tint else ("#DCEBFF" if color in ("#235BC6", "#235FD0") else "#254573")
    f_act = tint if active else "none"

    paths = {
        "brand": f'''<rect x="2.5" y="5.5" width="19" height="14.5" rx="4.5" fill="url(#plGrad)" stroke="none"/>
            <path d="M8.5 2.5L11 5.5M15.5 2.5L13 5.5" stroke="#2692F6" stroke-width="2.1" stroke-linecap="round"/>
            <path d="M10 9.6L15.2 12.75L10 15.9Z" fill="#FFFFFF" stroke="none"/>
            <defs><linearGradient id="plGrad" x1="2" y1="5" x2="22" y2="20" gradientUnits="userSpaceOnUse">
            <stop stop-color="#22B8FF"/><stop offset="1" stop-color="#1E5AE8"/></linearGradient></defs>''',
        "back": '<path d="M19 12H5M11 6l-6 6 6 6"/>',
        "chevron": '<path d="M9 6l6 6-6 6"/>',
        "chevronDown": '<path d="M6 9l6 6 6-6"/>',
        "more": '<circle cx="12" cy="5.5" r="1.3" fill="currentColor" stroke="none"/><circle cx="12" cy="12" r="1.3" fill="currentColor" stroke="none"/><circle cx="12" cy="18.5" r="1.3" fill="currentColor" stroke="none"/>',
        "grid4": '<rect x="4" y="4" width="6.5" height="6.5" rx="2"/><rect x="13.5" y="4" width="6.5" height="6.5" rx="2"/><rect x="4" y="13.5" width="6.5" height="6.5" rx="2"/><rect x="13.5" y="13.5" width="6.5" height="6.5" rx="2"/>',
        "close": '<path d="M6 6l12 12M18 6L6 18"/>',
        "refresh": '<path d="M20 12a8 8 0 1 1-2.34-5.66L20 8.5M20 4v4.5h-4.5"/>',
        "search": '<circle cx="11" cy="11" r="6.5"/><path d="M16 16l4 4"/>',
        "settings": f'<circle cx="12" cy="12" r="3.2" fill="{f_act}"/><path d="M19.4 15a1.65 1.65 0 0 0 .33 1.82l.06.06a2 2 0 1 1-2.83 2.83l-.06-.06a1.65 1.65 0 0 0-1.82-.33 1.65 1.65 0 0 0-1 1.51V21a2 2 0 1 1-4 0v-.09a1.65 1.65 0 0 0-1-1.51 1.65 1.65 0 0 0-1.82.33l-.06.06a2 2 0 1 1-2.83-2.83l.06-.06a1.65 1.65 0 0 0 .33-1.82 1.65 1.65 0 0 0-1.51-1H3a2 2 0 1 1 0-4h.09a1.65 1.65 0 0 0 1.51-1 1.65 1.65 0 0 0-.33-1.82l-.06-.06a2 2 0 1 1 2.83-2.83l.06.06a1.65 1.65 0 0 0 1.82.33h.08a1.65 1.65 0 0 0 1-1.51V3a2 2 0 1 1 4 0v.09a1.65 1.65 0 0 0 1 1.51 1.65 1.65 0 0 0 1.82-.33l.06-.06a2 2 0 1 1 2.83 2.83l-.06.06a1.65 1.65 0 0 0-.33 1.82v.08a1.65 1.65 0 0 0 1.51 1H21a2 2 0 1 1 0 4h-.09a1.65 1.65 0 0 0-1.51 1z"/>',
        "pause": '<path d="M8.5 5.5v13M15.5 5.5v13"/>',
        "play": f'<path d="M7.5 5.5L18.5 12L7.5 18.5Z" fill="{f_act}"/>',
        "volume": f'<path d="M11 6L6.5 9.5H3.5v5h3L11 18V6z" fill="{f_act}"/><path d="M15 9.2a4 4 0 0 1 0 5.6M17.8 6.8a7.5 7.5 0 0 1 0 10.4"/>',
        "mute": '<path d="M11 6L6.5 9.5H3.5v5h3L11 18V6z"/><path d="M15.5 9.5l5 5M20.5 9.5l-5 5"/>',
        "fullscreen": '<path d="M4 9V5.5A1.5 1.5 0 0 1 5.5 4H9M15 4h3.5A1.5 1.5 0 0 1 20 5.5V9M20 15v3.5a1.5 1.5 0 0 1-1.5 1.5H15M9 20H5.5A1.5 1.5 0 0 1 4 18.5V15"/>',
        "exitFullscreen": '<path d="M9 4v3.5A1.5 1.5 0 0 1 7.5 9H4M20 9h-3.5A1.5 1.5 0 0 1 15 7.5V4M15 20v-3.5a1.5 1.5 0 0 1 1.5-1.5H20M4 15h3.5A1.5 1.5 0 0 1 9 16.5V20"/>',
        "lock": f'<rect x="5" y="10.5" width="14" height="9.5" rx="2.5" fill="{f_act}"/><path d="M8.5 10.5V7.5a3.5 3.5 0 0 1 7 0v3"/>',
        "audioOnly": '<path d="M4.5 13v-1a7.5 7.5 0 0 1 15 0v1"/><rect x="4" y="13" width="3.5" height="6" rx="1.6"/><rect x="16.5" y="13" width="3.5" height="6" rx="1.6"/>',
        "cast": '<rect x="3.5" y="5" width="17" height="12" rx="2.5"/><path d="M8.5 20h7"/>',
        "pip": f'<rect x="3.5" y="5" width="17" height="14" rx="2.5"/><rect x="11.5" y="11" width="6.5" height="5" rx="1.2" fill="{f_act}"/>',
        "send": '<path d="M4 11.5l15.5-6.5-4.5 14.5-3.2-5.2L4 11.5z"/>',
        "star": '<path d="M12 4l2.1 4.6 5 .6-3.7 3.5 1 4.9L12 15.1 7.6 17.6l1-4.9-3.7-3.5 5-.6L12 4z"/>',
        "heart": '<path d="M12 19.5s-7-4.4-7-9.6A4.2 4.2 0 0 1 12 6.8a4.2 4.2 0 0 1 7 3.1c0 5.2-7 9.6-7 9.6z"/>',
        "heartFill": '<path d="M12 19.5s-7-4.4-7-9.6A4.2 4.2 0 0 1 12 6.8a4.2 4.2 0 0 1 7 3.1c0 5.2-7 9.6-7 9.6z" fill="currentColor"/>',
        "fire": '<path d="M12.5 3.5c.8 3.2-2 4.8-2 7.2 0 1.4 1 2.3 2.2 2.3 1.4 0 2.3-1.2 2.3-2.6 2.2 1.8 3 4.2 3 6A6 6 0 1 1 6 16c0-3.2 2.5-6 6.5-12.5z"/>',
        "record": f'<circle cx="12" cy="12" r="8" fill="{f_act}"/><circle cx="12" cy="12" r="3.2" fill="currentColor" stroke="none"/>',
        "history": '<path d="M4.5 12a7.5 7.5 0 1 0 2.2-5.3L4.5 8.8"/><path d="M4.5 4.8v4h4M12 8v4.2l2.8 1.6"/>',
        "collapse": '<rect x="4" y="4.5" width="16" height="15" rx="2.5"/><path d="M9.5 4.5v15"/>',
        "danmakuOn": f'<rect x="3.5" y="6" width="17" height="12.5" rx="3" fill="{f_act}"/><path d="M9 3.5L11.5 6M15 3.5L12.5 6M7.5 10h6M7.5 13.5h3.5"/><path d="M13.5 14.5l2 2 3.8-4.2"/>',
        "danmakuSettings": f'<rect x="3.5" y="6" width="17" height="12.5" rx="3" fill="{f_act}"/><path d="M9 3.5L11.5 6M15 3.5L12.5 6M7.5 10h6M7.5 13.5h3.5"/><circle cx="16.5" cy="15.5" r="2.2"/>',
        # PureLive Studio Style A Translate/CC Icon (reuses captionsActive rounded frame, clean CC monogram, NO stacked badges)
        "cc": f'''<rect x="3" y="5" width="18" height="14" rx="3.2" fill="{f_act}"/>
            <path d="M10.6 9.8a2.2 2.2 0 1 0 0 4.4M16.4 9.8a2.2 2.2 0 1 0 0 4.4"/>''',
        "aiOffline": f'''<rect x="6" y="6" width="12" height="12" rx="2.6" fill="{f_act}"/>
            <rect x="9.5" y="9.5" width="5" height="5" rx="1" fill="currentColor" stroke="none"/>
            <path d="M9.5 3.2v2.8M14.5 3.2v2.8M9.5 18v2.8M14.5 18v2.8M3.2 9.5H6M3.2 14.5H6M18 9.5h2.8M18 14.5h2.8"/>''',
        "companion": f'''<rect x="3.5" y="5.5" width="13" height="9.5" rx="2" fill="{f_act}"/>
            <path d="M7.5 18.5h5M10 15v3.5"/>
            <path d="M18.5 8.5a4.5 4.5 0 0 1 0 6M20.8 6.5a7.5 7.5 0 0 1 0 10"/>''',
        "transcript": f'''<rect x="4.5" y="3.5" width="15" height="17" rx="2.8" fill="{f_act}"/>
            <path d="M8 8.5h8M8 12h8M8 15.5h5"/>''',
        "glossary": f'''<path d="M5 4.5h11a3 3 0 0 1 3 3v12H7.5A2.5 2.5 0 0 0 5 22V4.5z" fill="{f_act}"/>
            <path d="M5 17.5h14M9 8.5h6M9 12h4.5"/>''',
        "srtExport": f'''<rect x="3.5" y="4.5" width="17" height="11.5" rx="2.8" fill="{f_act}"/>
            <path d="M7.5 9.5h4.5M14 9.5h2.5M7.5 12.5h9"/>
            <path d="M12 16v5M9.5 18.8L12 21.2l2.5-2.4"/>''',
        "cloud": f'<path d="M7 18.5h10.5a4 4 0 0 0 .8-7.9A5.5 5.5 0 0 0 7.6 9.2 3.8 3.8 0 0 0 7 18.5z" fill="{f_act}"/>',
        "key": '<circle cx="8.5" cy="14" r="3.5"/><path d="M11.2 11.5L19 4m-2.5 2.5L19 9m-4.5-1.5L16.8 9.8"/>',
        "shield": f'<path d="M12 3.5l7 2.8v5.5c0 4.5-3 7.5-7 9-4-1.5-7-4.5-7-9V6.3l7-2.8z" fill="{f_act}"/><path d="M9.5 12l1.8 1.8 3.5-3.8"/>',
        "sliders": '<path d="M4 7h16M4 12h16M4 17h16"/><circle cx="9" cy="7" r="2" fill="currentColor"/><circle cx="15" cy="12" r="2" fill="currentColor"/><circle cx="10" cy="17" r="2" fill="currentColor"/>',
        "folder": f'<path d="M3.5 7.5A2 2 0 0 1 5.5 5.5h4l2 2h7a2 2 0 0 1 2 2v8a2 2 0 0 1-2 2h-13a2 2 0 0 1-2-2v-10z" fill="{f_act}"/>',
        "download": '<path d="M12 4.5v10.5M8 11.5l4 4 4-4M4.5 19h15"/>',
        "check": '<path d="M5.5 12.5l4.2 4.2L18.5 8"/>',
        "checkCircle": f'<circle cx="12" cy="12" r="8.5" fill="{f_act}"/><path d="M8.5 12.2l2.4 2.4 4.8-4.8"/>',
        "warning": f'<path d="M12 4L3.5 19h17L12 4z" fill="{f_act}"/><path d="M12 10v4.2"/><circle cx="12" cy="16.8" r="0.9" fill="currentColor" stroke="none"/>',
        "error": f'<circle cx="12" cy="12" r="8.5" fill="{f_act}"/><path d="M12 8.2v4.6"/><circle cx="12" cy="15.8" r="0.9" fill="currentColor" stroke="none"/>',
        "palette": '<circle cx="12" cy="12" r="8.5"/><circle cx="9" cy="10" r="1.2" fill="currentColor" stroke="none"/><circle cx="12.5" cy="8" r="1.2" fill="currentColor" stroke="none"/><circle cx="15.5" cy="10.5" r="1.2" fill="currentColor" stroke="none"/>',
        "menuLines": '<path d="M4.5 7h15M4.5 12h15M4.5 17h10"/>',
        "film": '<rect x="3.5" y="5" width="17" height="14" rx="2.5"/><path d="M7.5 5v14M16.5 5v14M3.5 12h17"/>',
        "chatBubble": f'<path d="M5 18.5l1.5-3.5A7.5 7.5 0 1 1 12 19.5c-1.5 0-3-.4-4.2-1L5 18.5z" fill="{f_act}"/>',
        "userBox": '<rect x="4" y="4.5" width="16" height="15" rx="2.5"/><circle cx="12" cy="10" r="2.5"/><path d="M7.5 17a4.5 4.5 0 0 1 9 0"/>',
        "tv": '<rect x="3.5" y="6.5" width="17" height="12" rx="2.5"/><path d="M9 3.5l3 3 3-3"/>',
        "db": '<ellipse cx="12" cy="6.5" rx="7" ry="2.8"/><path d="M5 6.5v5c0 1.5 3.1 2.8 7 2.8s7-1.3 7-2.8v-5M5 11.5v5c0 1.5 3.1 2.8 7 2.8s7-1.3 7-2.8v-5"/>',
        "info": '<circle cx="12" cy="12" r="8.5"/><path d="M12 11v5"/><circle cx="12" cy="8.2" r="0.9" fill="currentColor" stroke="none"/>',
        "share": '<circle cx="17.5" cy="6" r="2.2"/><circle cx="6.5" cy="12" r="2.2"/><circle cx="17.5" cy="18" r="2.2"/><path d="M8.5 11l7-4M8.5 13l7 4"/>',
        "layers": '<path d="M12 4.5L3.5 9 12 13.5 20.5 9 12 4.5zM3.5 13.5L12 18l8.5-4.5"/>',
        "qr": '<rect x="4" y="4" width="6" height="6" rx="1"/><rect x="14" y="4" width="6" height="6" rx="1"/><rect x="4" y="14" width="6" height="6" rx="1"/><path d="M14 14h2.5v2.5H14zM18 14h2v6h-6v-2"/>',
        "globe": '<circle cx="12" cy="12" r="8.5"/><path d="M3.5 12h17M12 3.5a12 12 0 0 1 0 17M12 3.5a12 12 0 0 0 0 17"/>',
        "wallet": '<rect x="3.5" y="6" width="17" height="12.5" rx="2.8"/><path d="M15 12.2h5.5"/>',
        "speed": '<path d="M4.5 16.5a8 8 0 1 1 15 0"/><path d="M12 13l3.8-3.8"/>',
        "pin": '<path d="M9 4.5h6l-1 5 2.5 2.5v1.5h-9V12L10 9.5l-1-5zM12 13.5v6"/>',
        "minus": '<path d="M5 12h14"/>',
        "square": '<rect x="5" y="5" width="14" height="14" rx="1.5"/>',
        "arrowDown": '<path d="M12 5v14M6.5 13.5L12 19l5.5-5.5"/>',
        "drag": '<path d="M9 5h.01M15 5h.01M9 12h.01M15 12h.01M9 19h.01M15 19h.01"/>',
    }
    body = paths.get(name, '<circle cx="12" cy="12" r="8"/>')
    return (
        f'<svg width="{size}" height="{size}" viewBox="0 0 24 24" fill="none" '
        f'stroke="{color}" stroke-width="{sw}" stroke-linecap="round" stroke-linejoin="round" '
        f'style="display:inline-block;flex:none;vertical-align:middle">{body}</svg>'
    )


def qr_svg(size: int = 128) -> str:
    # Deterministic, scannable-looking high-contrast QR matrix (21x21)
    grid = [
        "111111101011001111111",
        "100000100100101000001",
        "101110101101001011101",
        "101110100011101011101",
        "101110101010001011101",
        "100000100110101000001",
        "111111101010101111111",
        "000000001101000000000",
        "101101110010110110101",
        "010010001101001001010",
        "110111101011101101100",
        "001001010100110010011",
        "101110101110011011101",
        "000000001001101000110",
        "111111100110101011010",
        "100000101011000100101",
        "101110101100111110011",
        "101110100111001001100",
        "101110101001101110111",
        "100000101110010001001",
        "111111100101101101110",
    ]
    rects = []
    for r, row in enumerate(grid):
        for c, ch in enumerate(row):
            if ch == "1":
                rects.append(f'<rect x="{c+1}" y="{r+1}" width="1" height="1" fill="#11141C"/>')
    return (
        f'<svg width="{size}" height="{size}" viewBox="0 0 23 23" shape-rendering="crispEdges" '
        f'style="display:block;background:#FFFFFF;border-radius:10px;border:1px solid #DFE4EC">'
        + "".join(rects) + "</svg>"
    )


# Rich self-contained atmospheric live-stream visual scenes (zero external URLs, 100% crisp)
def scene_bg(kind: str) -> str:
    if kind == "jp_vtuber":
        # Japanese concert / late-night game studio stage (indigo-violet-cyan neon stage lighting)
        return '''<svg viewBox="0 0 640 360" preserveAspectRatio="xMidYMid slice" style="position:absolute;inset:0;width:100%;height:100%">
        <defs>
          <linearGradient id="gJp" x1="0" y1="0" x2="1" y2="1">
            <stop offset="0%" stop-color="#171B3A"/><stop offset="48%" stop-color="#282356"/><stop offset="100%" stop-color="#0E1A30"/>
          </linearGradient>
          <radialGradient id="spot1" cx="0.28" cy="0.25" r="0.55">
            <stop offset="0%" stop-color="#5B93F5" stop-opacity="0.52"/><stop offset="100%" stop-color="#5B93F5" stop-opacity="0"/>
          </radialGradient>
          <radialGradient id="spot2" cx="0.76" cy="0.32" r="0.5">
            <stop offset="0%" stop-color="#C06CF5" stop-opacity="0.45"/><stop offset="100%" stop-color="#C06CF5" stop-opacity="0"/>
          </radialGradient>
        </defs>
        <rect width="640" height="360" fill="url(#gJp)"/>
        <rect width="640" height="360" fill="url(#spot1)"/>
        <rect width="640" height="360" fill="url(#spot2)"/>
        <!-- Stage light beams -->
        <polygon points="110,0 240,0 380,360 150,360" fill="#7AB4FF" opacity="0.09"/>
        <polygon points="440,0 560,0 410,360 270,360" fill="#E08CFF" opacity="0.09"/>
        <!-- Studio desk & monitors silhouette -->
        <rect x="34" y="76" width="128" height="74" rx="8" fill="#0F1528" stroke="#5B93F5" stroke-opacity="0.35" stroke-width="1.5"/>
        <rect x="44" y="88" width="64" height="8" rx="3" fill="#5B93F5" opacity="0.45"/>
        <rect x="44" y="102" width="102" height="6" rx="3" fill="#93BAFF" opacity="0.28"/>
        <rect x="44" y="114" width="84" height="6" rx="3" fill="#C06CF5" opacity="0.32"/>
        <!-- Stylish anime-inspired studio avatar silhouette center -->
        <circle cx="320" cy="144" r="56" fill="#2A3463" stroke="#93BAFF" stroke-opacity="0.45" stroke-width="2"/>
        <circle cx="320" cy="136" r="24" fill="#E8D8F5" opacity="0.92"/>
        <path d="M276 218c8-36 28-52 44-52s36 16 44 52" fill="#3B4F8A" opacity="0.92"/>
        <path d="M294 126c4-20 48-20 52 0 4 16 8 34 6 46-8-14-14-18-26-18s-18 4-26 18c-2-12 2-30 6-46z" fill="#6387E8" opacity="0.9"/>
        <!-- Mic arm & sound waves -->
        <path d="M352 178l44-16 14 26" stroke="#93BAFF" stroke-width="2.5" fill="none" opacity="0.7"/>
        <rect x="344" y="164" width="12" height="22" rx="6" fill="#E2ECFF" opacity="0.88"/>
        <!-- Bokeh lights -->
        <circle cx="520" cy="96" r="18" fill="#93BAFF" opacity="0.18"/>
        <circle cx="556" cy="126" r="10" fill="#F09CFF" opacity="0.25"/>
        <circle cx="96" cy="212" r="22" fill="#5B93F5" opacity="0.16"/>
        <circle cx="486" cy="196" r="14" fill="#7DE0FF" opacity="0.18"/>
        <!-- Game HUD subtle top-right bar -->
        <rect x="466" y="48" width="140" height="26" rx="6" fill="#0A1020" opacity="0.58"/>
        <rect x="476" y="57" width="88" height="8" rx="4" fill="#57D9A3" opacity="0.85"/>
        <rect x="570" y="57" width="26" height="8" rx="4" fill="#93BAFF" opacity="0.65"/>
        </svg>'''
    elif kind == "en_dev":
        # English indie game engine / coding stream (crisp IDE + 3D wireframe viewport)
        return '''<svg viewBox="0 0 800 400" preserveAspectRatio="xMidYMid slice" style="position:absolute;inset:0;width:100%;height:100%">
        <defs>
          <linearGradient id="gEn" x1="0" y1="0" x2="1" y2="1">
            <stop offset="0%" stop-color="#0C1422"/><stop offset="55%" stop-color="#132238"/><stop offset="100%" stop-color="#0B121F"/>
          </linearGradient>
        </defs>
        <rect width="800" height="400" fill="url(#gEn)"/>
        <!-- Left code editor pane -->
        <rect x="24" y="54" width="290" height="268" rx="10" fill="#0F1829" stroke="#2B3D5E" stroke-width="1.2"/>
        <g opacity="0.72">
          <rect x="42" y="76" width="90" height="7" rx="3" fill="#6AA8FF"/>
          <rect x="142" y="76" width="120" height="7" rx="3" fill="#9AE6B4"/>
          <rect x="54" y="96" width="165" height="6" rx="3" fill="#CBD5E1" opacity="0.5"/>
          <rect x="54" y="112" width="198" height="6" rx="3" fill="#FBD38D" opacity="0.6"/>
          <rect x="68" y="128" width="142" height="6" rx="3" fill="#93BAFF" opacity="0.6"/>
          <rect x="68" y="144" width="180" height="6" rx="3" fill="#CBD5E1" opacity="0.4"/>
          <rect x="54" y="164" width="130" height="6" rx="3" fill="#6AA8FF" opacity="0.65"/>
          <rect x="68" y="180" width="210" height="6" rx="3" fill="#81E6D9" opacity="0.55"/>
          <rect x="68" y="196" width="155" height="6" rx="3" fill="#CBD5E1" opacity="0.4"/>
          <rect x="42" y="220" width="110" height="7" rx="3" fill="#C4B5FD" opacity="0.65"/>
          <rect x="54" y="238" width="190" height="6" rx="3" fill="#CBD5E1" opacity="0.4"/>
        </g>
        <!-- Right 3D engine viewport -->
        <rect x="330" y="54" width="446" height="268" rx="10" fill="#0A1320" stroke="#2D4A73" stroke-width="1.2"/>
        <g stroke="#3B82F6" stroke-opacity="0.28" stroke-width="1">
          <line x1="340" y1="245" x2="766" y2="245"/><line x1="365" y1="220" x2="740" y2="220"/>
          <line x1="395" y1="198" x2="710" y2="198"/><line x1="553" y1="198" x2="553" y2="305"/>
          <line x1="485" y1="198" x2="415" y2="305"/><line x1="621" y1="198" x2="691" y2="305"/>
        </g>
        <!-- Wireframe 3D geometric mesh -->
        <polygon points="553,95 628,148 553,205 478,148" fill="#2563EB" fill-opacity="0.22" stroke="#60A5FA" stroke-width="2"/>
        <polygon points="553,95 628,148 553,166 478,148" fill="#93C5FD" fill-opacity="0.18"/>
        <line x1="553" y1="95" x2="553" y2="205" stroke="#93C5FD" stroke-width="1.5" opacity="0.8"/>
        <!-- Frame time graph -->
        <rect x="642" y="68" width="118" height="46" rx="7" fill="#0F1D33" stroke="#355586"/>
        <polyline points="652,102 666,98 680,100 694,88 708,92 722,82 736,85 750,80" fill="none" stroke="#4ADE80" stroke-width="2"/>
        <!-- Webcam PiP corner -->
        <rect x="650" y="218" width="108" height="72" rx="8" fill="#1D2B44" stroke="#60A5FA" stroke-opacity="0.5"/>
        <circle cx="704" cy="246" r="14" fill="#DCE6F5" opacity="0.85"/>
        <path d="M680 286c4-18 14-24 24-24s20 6 24 24" fill="#3B5998" opacity="0.9"/>
        </svg>'''
    elif kind == "kr_vertical":
        # Seoul twilight vertical street walk (warm amber + twilight cobalt sky, realistic urban depth)
        return '''<svg viewBox="0 0 393 852" preserveAspectRatio="xMidYMid slice" style="position:absolute;inset:0;width:100%;height:100%">
        <defs>
          <linearGradient id="gKr" x1="0" y1="0" x2="0" y2="1">
            <stop offset="0%" stop-color="#172447"/><stop offset="32%" stop-color="#35426E"/>
            <stop offset="56%" stop-color="#C87E62"/><stop offset="76%" stop-color="#27263A"/><stop offset="100%" stop-color="#0E1019"/>
          </linearGradient>
          <radialGradient id="krGlow" cx="0.52" cy="0.52" r="0.45">
            <stop offset="0%" stop-color="#FFB478" stop-opacity="0.55"/><stop offset="100%" stop-color="#FFB478" stop-opacity="0"/>
          </radialGradient>
        </defs>
        <rect width="393" height="852" fill="url(#gKr)"/>
        <rect width="393" height="852" fill="url(#krGlow)"/>
        <!-- City skyline & Namsan tower silhouette -->
        <rect x="18" y="340" width="54" height="220" fill="#182038" opacity="0.9"/>
        <rect x="80" y="376" width="46" height="190" fill="#1E2744" opacity="0.88"/>
        <rect x="268" y="325" width="58" height="240" fill="#19223B" opacity="0.9"/>
        <rect x="334" y="362" width="50" height="205" fill="#141B30" opacity="0.92"/>
        <rect x="193" y="232" width="7" height="145" fill="#232B47"/>
        <rect x="181" y="275" width="31" height="16" rx="4" fill="#2C385E"/>
        <circle cx="196.5" cy="232" r="4" fill="#FF9AA3"/>
        <!-- Warm street lamps & neon signs -->
        <rect x="30" y="422" width="28" height="62" rx="4" fill="#FF9E64" opacity="0.65"/>
        <rect x="282" y="405" width="32" height="72" rx="4" fill="#6CA6FF" opacity="0.58"/>
        <circle cx="105" cy="488" r="24" fill="#FFD18C" opacity="0.28"/>
        <circle cx="295" cy="498" r="28" fill="#82B6FF" opacity="0.24"/>
        <!-- Foreground streamer portrait silhouette walking -->
        <circle cx="196" cy="420" r="34" fill="#F2E2D8" opacity="0.88"/>
        <path d="M164 416c4-28 60-28 64 0 2 18 0 38-6 48-10-12-16-14-26-14s-16 2-26 14c-6-10-8-30-6-48z" fill="#232234" opacity="0.9"/>
        <path d="M132 586c10-68 34-104 64-104s54 36 64 104" fill="#3B4D75" opacity="0.92"/>
        <!-- Street reflections -->
        <ellipse cx="122" cy="672" rx="64" ry="12" fill="#FFB876" opacity="0.18"/>
        <ellipse cx="275" cy="688" rx="70" ry="12" fill="#7BB0FF" opacity="0.18"/>
        </svg>'''
    elif kind == "tv_concert":
        # Wide cinematic Japanese acoustic / live music stage (warm gold + deep cobalt, great contrast for 28sp TV captions)
        return '''<svg viewBox="0 0 1280 720" preserveAspectRatio="xMidYMid slice" style="position:absolute;inset:0;width:100%;height:100%">
        <defs>
          <linearGradient id="gTv" x1="0" y1="0" x2="1" y2="1">
            <stop offset="0%" stop-color="#0E172A"/><stop offset="45%" stop-color="#1B2A4A"/><stop offset="100%" stop-color="#0A0E18"/>
          </linearGradient>
          <radialGradient id="tvSpotA" cx="0.32" cy="0.28" r="0.5">
            <stop offset="0%" stop-color="#4A88F0" stop-opacity="0.46"/><stop offset="100%" stop-color="#4A88F0" stop-opacity="0"/>
          </radialGradient>
          <radialGradient id="tvSpotB" cx="0.72" cy="0.36" r="0.45">
            <stop offset="0%" stop-color="#F5A962" stop-opacity="0.34"/><stop offset="100%" stop-color="#F5A962" stop-opacity="0"/>
          </radialGradient>
        </defs>
        <rect width="1280" height="720" fill="url(#gTv)"/>
        <rect width="1280" height="720" fill="url(#tvSpotA)"/>
        <rect width="1280" height="720" fill="url(#tvSpotB)"/>
        <polygon points="180,0 380,0 590,720 260,720" fill="#7AB4FF" opacity="0.08"/>
        <polygon points="880,0 1080,0 820,720 620,720" fill="#FFD093" opacity="0.07"/>
        <!-- Stage horizon & piano/guitar silhouettes -->
        <rect x="0" y="510" width="1280" height="210" fill="#090D16" opacity="0.72"/>
        <circle cx="380" cy="290" r="95" fill="#2A3F6E" opacity="0.5"/>
        <circle cx="380" cy="278" r="36" fill="#E8EEF8" opacity="0.86"/>
        <path d="M312 420c12-66 40-90 68-90s56 24 68 90" fill="#324B80" opacity="0.9"/>
        <!-- Soft stage bokeh -->
        <circle cx="195" cy="190" r="24" fill="#93BAFF" opacity="0.2"/>
        <circle cx="1050" cy="220" r="32" fill="#F8CF73" opacity="0.18"/>
        <circle cx="960" cy="150" r="16" fill="#93BAFF" opacity="0.22"/>
        <circle cx="1130" cy="310" r="18" fill="#C084FC" opacity="0.2"/>
        </svg>'''
    elif kind == "mv_cooking":
        return '''<svg viewBox="0 0 400 240" preserveAspectRatio="xMidYMid slice" style="position:absolute;inset:0;width:100%;height:100%">
        <defs><linearGradient id="gCk" x1="0" y1="0" x2="1" y2="1"><stop offset="0%" stop-color="#3A1F16"/><stop offset="55%" stop-color="#6B3A24"/><stop offset="100%" stop-color="#1E1410"/></linearGradient></defs>
        <rect width="400" height="240" fill="url(#gCk)"/>
        <circle cx="200" cy="135" r="76" fill="#D98245" opacity="0.42"/>
        <ellipse cx="200" cy="154" rx="112" ry="44" fill="#F2B872" opacity="0.55"/>
        <ellipse cx="200" cy="148" rx="92" ry="34" fill="#E8924C" opacity="0.65"/>
        <circle cx="170" cy="142" r="12" fill="#FFF3D6" opacity="0.6"/><circle cx="226" cy="152" r="10" fill="#B83B2A" opacity="0.7"/>
        </svg>'''
    else: # mountain / coastal
        return '''<svg viewBox="0 0 400 240" preserveAspectRatio="xMidYMid slice" style="position:absolute;inset:0;width:100%;height:100%">
        <defs><linearGradient id="gMt" x1="0" y1="0" x2="0" y2="1"><stop offset="0%" stop-color="#164E9E"/><stop offset="55%" stop-color="#4A8FE0"/><stop offset="100%" stop-color="#182C4C"/></linearGradient></defs>
        <rect width="400" height="240" fill="url(#gMt)"/>
        <polygon points="0,240 120,100 245,240" fill="#DCE8F8" opacity="0.82"/>
        <polygon points="155,240 285,78 400,240" fill="#EFF5FD" opacity="0.88"/>
        <polygon points="155,240 285,78 240,240" fill="#7AA7DC" opacity="0.45"/>
        </svg>'''


STUDIO_CSS = r"""
:root {
  --font-ui: "Noto Sans SC", "Microsoft YaHei UI", "Yu Gothic UI", "Malgun Gothic", "Segoe UI", sans-serif;
  /* Light Studio Baseline */
  --bg: #F4F6FA;
  --canvas: #FFFFFF;
  --bar: #E9EEF7;
  --ink: #11141C;
  --dim: #3F4859;
  --sub: #536179;
  --line: #DFE4EC;
  --brand: #235BC6;
  --soft: #E2ECFF;
  --blue: #235FD0;
  --red: #B82838;
  --red-solid: #BA2A38;
  --red-soft: rgba(184, 40, 56, 0.11);
  --warn: #7A5200;
  --warn-soft: rgba(154, 107, 10, 0.10);
  --preview-bg: #101520;
  --cap-scrim: rgba(8, 12, 20, 0.74);
  --cap-target: #FFFFFF;
  --cap-source: #D4DFEE;
  --cap-draft: rgba(212, 223, 238, 0.68);
  --overlay-pill: rgba(8, 21, 36, 0.62);
}

.dark {
  --bg: #0F1116;
  --canvas: #161922;
  --bar: #1E2330;
  --ink: #F2F4F8;
  --dim: #BDC8DB;
  --sub: #A6B0C3;
  --line: #2B303D;
  --brand: #93BAFF;
  --soft: #203457;
  --blue: #5B93F5;
  --red: #FF9AA3;
  --red-soft: rgba(255, 154, 163, 0.14);
  --warn: #F8CF73;
  --warn-soft: rgba(248, 207, 115, 0.14);
}

.tv-theme {
  --bg: #0D1017;
  --canvas: #1C2331;
  --bar: #252E40;
  --ink: #F3F6FF;
  --dim: #CAD3DE;
  --sub: #B8C3D8;
  --line: #2B3548;
  --brand: #B5CEFF;
  --soft: #2A487A;
  --blue: #62A7FF;
  --red: #FFADAE;
  --warn: #FFD982;
}

* { box-sizing: border-box; }
html, body {
  margin: 0;
  padding: 0;
  font-family: var(--font-ui);
  -webkit-font-smoothing: antialiased;
  text-rendering: optimizeLegibility;
}
.tnum { font-variant-numeric: tabular-nums; }

/* Sheet Presentation Board */
body.board-light {
  background: #E8EDF5;
  color: #11141C;
}
body.board-dark {
  background: #0B0E14;
  color: #F2F4F8;
}
.sheet-wrap {
  padding: 28px 34px 26px;
  display: flex;
  flex-direction: column;
  gap: 18px;
}
.sheet-header {
  display: flex;
  align-items: center;
  justify-content: space-between;
  padding-bottom: 14px;
  border-bottom: 1px solid rgba(128, 145, 175, 0.24);
}
.sheet-title-group {
  display: flex;
  align-items: center;
  gap: 12px;
}
.sheet-kicker {
  font-size: 11px;
  font-weight: 700;
  letter-spacing: 0.08em;
  text-transform: uppercase;
  padding: 4px 10px;
  border-radius: 999px;
  background: #E2ECFF;
  color: #235BC6;
}
.board-dark .sheet-kicker {
  background: #203457;
  color: #93BAFF;
}
.sheet-h1 {
  font-size: 20px;
  font-weight: 700;
  letter-spacing: -0.01em;
}
.sheet-sub {
  font-size: 12.5px;
  color: #536179;
  margin-top: 2px;
}
.board-dark .sheet-sub { color: #9BA7BE; }
.sheet-meta {
  font-size: 12px;
  color: #536179;
  text-align: right;
  font-variant-numeric: tabular-nums;
}
.board-dark .sheet-meta { color: #9BA7BE; }

/* Reusable Studio Panel & Card Primitives */
.studio-card {
  background: var(--canvas);
  border-radius: 14px;
  box-shadow: inset 0 0 0 1px color-mix(in srgb, var(--line) 70%, transparent);
  overflow: hidden;
}
.studio-row {
  display: flex;
  align-items: center;
  gap: 12px;
  padding: 11px 14px;
  min-height: 52px;
}
.studio-row + .studio-row {
  border-top: 1px solid var(--line);
}
.studio-sec-head {
  display: flex;
  align-items: center;
  justify-content: space-between;
  font-size: 12.5px;
  font-weight: 600;
  color: var(--brand);
  padding: 6px 2px 6px;
}
.studio-sec-head .cnt {
  font-size: 12px;
  font-weight: 500;
  color: var(--sub);
}
.row-text { flex: 1; min-width: 0; }
.row-title { font-size: 13.5px; font-weight: 550; color: var(--ink); line-height: 1.35; }
.row-sub { font-size: 11.5px; color: var(--sub); line-height: 1.4; margin-top: 2px; }

/* Studio Switch */
.sw {
  width: 40px;
  height: 23px;
  border-radius: 999px;
  background: var(--bar);
  border: 1px solid var(--sub);
  position: relative;
  flex: none;
}
.sw::after {
  content: "";
  position: absolute;
  top: 2px;
  left: 2px;
  width: 17px;
  height: 17px;
  border-radius: 50%;
  background: var(--sub);
}
.sw.on {
  background: var(--blue);
  border-color: var(--blue);
}
.sw.on::after {
  left: 19px;
  background: #FFFFFF;
}

/* Studio Segment Control */
.seg {
  display: flex;
  background: var(--bar);
  border-radius: 12px;
  padding: 3px;
  gap: 3px;
}
.seg-item {
  flex: 1;
  text-align: center;
  font-size: 12.5px;
  font-weight: 550;
  color: var(--dim);
  padding: 7px 8px;
  border-radius: 9px;
  white-space: nowrap;
}
.seg-item.on {
  background: var(--soft);
  color: var(--brand);
  font-weight: 600;
}
.seg-item.disabled {
  opacity: 0.42;
}

/* Studio Pill / Badge / Button */
.badge {
  display: inline-flex;
  align-items: center;
  gap: 4px;
  font-size: 11px;
  font-weight: 600;
  padding: 2px 8px;
  min-height: 21px;
  border-radius: 9px;
  background: var(--soft);
  color: var(--brand);
  white-space: nowrap;
}
.badge.neutral { background: var(--bar); color: var(--sub); }
.badge.warn { background: var(--warn-soft); color: var(--warn); }
.badge.red { background: var(--red-soft); color: var(--red); }

.btn {
  display: inline-flex;
  align-items: center;
  justify-content: center;
  gap: 6px;
  height: 34px;
  padding: 0 13px;
  border-radius: 11px;
  font-size: 12.5px;
  font-weight: 600;
  background: var(--bar);
  color: var(--ink);
  white-space: nowrap;
}
.btn.soft { background: var(--soft); color: var(--brand); }
.btn.primary { background: #235BC6; color: #FFFFFF; }
.btn.plain { background: transparent; color: var(--brand); padding: 0 8px; }
.btn.disabled { opacity: 0.42; }

/* Studio Slider */
.slider-row {
  padding: 10px 14px 12px;
}
.slider-row + .slider-row, .slider-row + .studio-row, .studio-row + .slider-row {
  border-top: 1px solid var(--line);
}
.slider-top {
  display: flex;
  justify-content: space-between;
  align-items: center;
  margin-bottom: 8px;
}
.slider-val {
  font-size: 12.5px;
  font-weight: 600;
  color: var(--brand);
  font-variant-numeric: tabular-nums;
}
.slider-track {
  height: 4px;
  border-radius: 4px;
  background: var(--bar);
  position: relative;
}
.slider-fill {
  height: 4px;
  border-radius: 4px;
  background: var(--blue);
  position: relative;
}
.slider-thumb {
  width: 14px;
  height: 14px;
  border-radius: 50%;
  background: var(--blue);
  border: 2px solid #FFFFFF;
  position: absolute;
  right: -7px;
  top: -5px;
}

/* Device Frames */
.device-frame {
  border-radius: 26px;
  overflow: hidden;
  border: 1px solid rgba(140, 158, 190, 0.28);
  box-shadow: 0 16px 38px rgba(8, 13, 24, 0.24);
  background: var(--bg);
  position: relative;
  flex: none;
}
.device-tablet {
  border-radius: 18px;
  overflow: hidden;
  border: 1px solid rgba(140, 158, 190, 0.28);
  box-shadow: 0 16px 40px rgba(8, 13, 24, 0.16);
  background: var(--bg);
  position: relative;
  flex: none;
}
.panel-caption {
  display: flex;
  align-items: center;
  justify-content: space-between;
  margin-bottom: 8px;
  padding: 0 2px;
}
.panel-caption .lbl {
  font-size: 13px;
  font-weight: 700;
  color: inherit;
}
.panel-caption .tag {
  font-size: 11px;
  color: #536179;
  font-variant-numeric: tabular-nums;
}
.board-dark .panel-caption .tag { color: #95A3BC; }

/* LiveCaptionOverlay authentic style */
.cap-overlay {
  background: var(--cap-scrim);
  border-radius: 10px;
  padding: 6px 12px;
  text-align: center;
  max-width: 92%;
  margin: 0 auto;
  border: 1px solid rgba(255, 255, 255, 0.08);
}
.cap-zh {
  font-size: 14.5px;
  font-weight: 600;
  line-height: 1.36;
  color: #FFFFFF;
  text-shadow: 0 1px 2px rgba(0, 0, 0, 0.85);
}
.cap-src {
  font-size: 11.5px;
  font-weight: 450;
  line-height: 1.32;
  color: #D4DFEE;
  margin-top: 2px;
  text-shadow: 0 1px 2px rgba(0, 0, 0, 0.78);
}
.cap-draft-tail {
  color: rgba(212, 223, 238, 0.56);
}
.cap-stab-zh {
  color: rgba(255, 255, 255, 0.90);
}

/* Status bar inside phone/tablet */
.sysbar {
  height: 26px;
  padding: 0 16px;
  display: flex;
  align-items: center;
  justify-content: space-between;
  font-size: 11.5px;
  font-weight: 600;
  font-variant-numeric: tabular-nums;
}
.sysbar-icons {
  display: flex;
  align-items: center;
  gap: 5px;
}

/* Guardrail Banner */
.guard-banner {
  border-radius: 13px;
  padding: 10px 14px;
  display: flex;
  align-items: flex-start;
  gap: 10px;
}
.guard-banner.warn { background: var(--warn-soft); color: var(--warn); }
.guard-banner.soft { background: var(--soft); color: var(--brand); }
.guard-banner.red { background: var(--red-soft); color: var(--red); }

/* Spec annotation callout strip */
.spec-footer {
  display: flex;
  align-items: center;
  justify-content: space-between;
  gap: 16px;
  padding: 10px 14px;
  border-radius: 12px;
  background: rgba(255, 255, 255, 0.72);
  border: 1px solid rgba(140, 158, 190, 0.26);
  font-size: 11.5px;
  color: #3F4859;
}
.board-dark .spec-footer {
  background: rgba(22, 25, 34, 0.88);
  border-color: #2B303D;
  color: #BDC8DB;
}
"""

def sysbar_html(dark: bool = True, time_str: str = "12:28") -> str:
    fg = "#F2F4F8" if dark else "#11141C"
    return f'''<div class="sysbar" style="color:{fg}">
      <span>{time_str}</span>
      <div class="sysbar-icons">
        <svg width="13" height="10" viewBox="0 0 13 10" fill="{fg}"><rect x="0" y="6" width="2" height="4" rx="0.5"/><rect x="3.5" y="4" width="2" height="6" rx="0.5"/><rect x="7" y="2" width="2" height="8" rx="0.5"/><rect x="10.5" y="0" width="2" height="10" rx="0.5"/></svg>
        <svg width="13" height="10" viewBox="0 0 16 12" fill="none" stroke="{fg}" stroke-width="1.6" stroke-linecap="round"><path d="M2 4.5a9 9 0 0 1 12 0M4.8 7.5a5 5 0 0 1 6.4 0"/><circle cx="8" cy="10.5" r="1.1" fill="{fg}" stroke="none"/></svg>
        <svg width="18" height="10" viewBox="0 0 20 11" fill="none" stroke="{fg}" stroke-width="1.4"><rect x="1" y="1" width="15" height="9" rx="2"/><rect x="3" y="3" width="10" height="5" rx="0.8" fill="{fg}" stroke="none"/><path d="M18 3.5v4" stroke-linecap="round"/></svg>
      </div>
    </div>'''


def wrap_sheet(title: str, subtitle: str, code: str, meta_right: str, body_html: str,
               dark_board: bool = False, extra_css: str = "") -> str:
    cls = "board-dark" if dark_board else "board-light"
    return f'''<!doctype html>
<html lang="zh-CN">
<head>
<meta charset="utf-8"/>
<style>
{STUDIO_CSS}
{extra_css}
</style>
</head>
<body class="{cls}">
  <div class="sheet-wrap">
    <div class="sheet-header">
      <div class="sheet-title-group">
        {icon("brand", 28)}
        <div>
          <div style="display:flex;align-items:center;gap:10px">
            <span class="sheet-kicker">{code}</span>
            <span class="sheet-h1">{title}</span>
          </div>
          <div class="sheet-sub">{subtitle}</div>
        </div>
      </div>
      <div class="sheet-meta">{meta_right}</div>
    </div>
    {body_html}
  </div>
</body>
</html>'''


def render_sheet(name: str, html_str: str, out_png: Path, width: int, height: int):
    html_path = GEN_DIR / f"{name}.html"
    html_path.write_text("\n".join(line.rstrip() for line in html_str.split("\n")), encoding="utf-8")
    if not CHROME_EXE:
        return  # Keep the approved reference PNGs unless explicitly rendering.
    url = html_path.as_uri()
    cmd = [
        CHROME_EXE,
        "--headless",
        "--disable-gpu",
        "--hide-scrollbars",
        f"--window-size={width},{height}",
        "--force-device-scale-factor=2",
        f"--screenshot={out_png}",
        url,
    ]
    res = subprocess.run(cmd, capture_output=True, text=True)
    if res.returncode != 0 or not out_png.exists():
        raise RuntimeError(f"Failed rendering {name}: {res.stderr}")
    print(f"Rendered {out_png.name} ({width}x{height} @2x -> {width*2}x{height*2}, {out_png.stat().st_size:,} bytes)")
