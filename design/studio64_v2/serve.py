#!/usr/bin/env python3
"""Loopback-only HTTP server for PureLive Studio 6.4 (build/web + live 10,310 /frames/*.png)."""

from __future__ import annotations

import argparse
import functools
import http.server
import json
import mimetypes
import re
import sys
import webbrowser
from pathlib import Path
from urllib.parse import unquote, urlsplit

HOST = "127.0.0.1"
DEFAULT_PORT = 19640
FRAME_RE = re.compile(r"^[\w.\-]+\.png$")

EXTRA_MIME = {
    ".wasm": "application/wasm",
    ".js": "application/javascript; charset=utf-8",
    ".mjs": "application/javascript; charset=utf-8",
    ".json": "application/json; charset=utf-8",
    ".html": "text/html; charset=utf-8",
    ".css": "text/css; charset=utf-8",
    ".svg": "image/svg+xml",
    ".png": "image/png",
    ".jpg": "image/jpeg",
    ".jpeg": "image/jpeg",
    ".webp": "image/webp",
    ".ttf": "font/ttf",
    ".otf": "font/otf",
    ".woff2": "font/woff2",
    ".frag": "text/plain; charset=utf-8",
    ".map": "application/json; charset=utf-8",
}


class ReusableThreadingServer(http.server.ThreadingHTTPServer):
    allow_reuse_address = True
    daemon_threads = True
    frames_dirs: list[Path] = []
    total_boards: int = 10310


class StudioHandler(http.server.SimpleHTTPRequestHandler):
    server: ReusableThreadingServer

    def end_headers(self) -> None:
        self.send_header("Cache-Control", "no-store, no-cache, must-revalidate, max-age=0")
        self.send_header("Pragma", "no-cache")
        self.send_header("Expires", "0")
        self.send_header("X-Content-Type-Options", "nosniff")
        super().end_headers()

    def guess_type(self, path: str) -> str:
        ext = Path(path).suffix.lower()
        if ext in EXTRA_MIME:
            return EXTRA_MIME[ext]
        return super().guess_type(path)

    def send_head(self):
        # Both static GET and HEAD use this hook, including implicit directory indexes.
        try:
            root = Path(self.directory).resolve(strict=True)
            path = Path(self.translate_path(self.path)).resolve(strict=True)
            path.relative_to(root)
            if path.is_dir():
                for name in ("index.html", "index.htm"):
                    index = path / name
                    if index.is_file():
                        index.resolve(strict=True).relative_to(root)
                        break
        except (OSError, RuntimeError, ValueError):
            self.send_error(404, "File not found")
            return None
        return super().send_head()

    def _resolve_frame(self, name: str) -> Path | None:
        if not FRAME_RE.fullmatch(name):
            return None
        for d in self.server.frames_dirs:
            cand = (d / name).resolve()
            if cand.parent == d.resolve() and cand.is_file():
                return cand
        return None

    def _count_frames(self) -> int:
        seen: set[str] = set()
        for d in self.server.frames_dirs:
            if d.is_dir():
                for f in d.iterdir():
                    if f.suffix == ".png":
                        seen.add(f.name)
        return len(seen)

    def _serve_dynamic(self, send_body: bool) -> bool:
        clean = unquote(urlsplit(self.path).path)
        if clean == "/api/frames-status":
            payload = json.dumps({"rendered": self._count_frames(), "total": self.server.total_boards}).encode("utf-8")
            self.send_response(200)
            self.send_header("Content-Type", "application/json; charset=utf-8")
            self.send_header("Content-Length", str(len(payload)))
            self.end_headers()
            if send_body:
                self.wfile.write(payload)
            return True
        if clean.startswith("/frames/"):
            frame_path = self._resolve_frame(clean[8:])
            if frame_path is None:
                self.send_error(404, "Frame not rendered yet")
                return True
            data = frame_path.read_bytes()
            self.send_response(200)
            self.send_header("Content-Type", "image/png")
            self.send_header("Content-Length", str(len(data)))
            self.end_headers()
            if send_body:
                self.wfile.write(data)
            return True
        return False

    def do_GET(self) -> None:
        if not self._serve_dynamic(send_body=True):
            super().do_GET()

    def do_HEAD(self) -> None:
        if not self._serve_dynamic(send_body=False):
            super().do_HEAD()

    def log_message(self, fmt: str, *args: object) -> None:
        pass


def _count_served_boards(asset_dir: Path) -> int:
    try:
        base = json.loads((asset_dir / "catalog.json").read_text(encoding="utf-8-sig"))
        if not isinstance(base, dict) or not isinstance(base.get("boards"), list):
            return 0
        base_entries = base.get("entries") if isinstance(base.get("entries"), dict) else {}
        base_groups = base.get("groups") if isinstance(base.get("groups"), dict) else {}
        seen = {
            row[0]
            for row in base["boards"]
            if isinstance(row, list) and len(row) == 8 and isinstance(row[0], str) and row[0]
        }
    except (OSError, ValueError, TypeError, AttributeError):
        return 0
    ext_path = asset_dir / "catalog_extensions.json"
    if ext_path.is_file():
        try:
            ext = json.loads(ext_path.read_text(encoding="utf-8-sig"))
            if not isinstance(ext, dict):
                return len(seen)
            raw_groups = ext.get("groups")
            raw_packs = ext.get("packs")
            raw_entries = ext.get("entries")
            raw_boards = ext.get("boards")
            if (raw_groups is not None and not isinstance(raw_groups, dict)) or (
                raw_packs is not None and not isinstance(raw_packs, list)
            ) or (raw_entries is not None and not isinstance(raw_entries, dict)) or (
                raw_boards is not None and not isinstance(raw_boards, list)
            ):
                return len(seen)
            all_groups = set(base_groups) | set(raw_groups or {})
            packs: set[str] = set()
            for p in raw_packs or ():
                if isinstance(p, dict):
                    pid, grp = str(p.get("id") or ""), str(p.get("group") or "")
                    if pid and pid not in packs and grp in all_groups:
                        packs.add(pid)
            ext_entries: set[str] = set()
            for eid, rec in (raw_entries or {}).items():
                if (
                    isinstance(eid, str)
                    and eid
                    and eid not in base_entries
                    and isinstance(rec, dict)
                    and str(rec.get("pack") or "") in packs
                    and str(rec.get("group") or "") in all_groups
                ):
                    ext_entries.add(eid)
            for row in raw_boards or ():
                if isinstance(row, list) and len(row) == 8 and isinstance(row[0], str) and row[0]:
                    if row[0].split("--", 1)[0] in ext_entries:
                        seen.add(row[0])
        except (OSError, ValueError, TypeError, AttributeError):
            pass
    return len(seen)


def main() -> int:
    here = Path(__file__).resolve().parent
    web = here / "web" if (here / "web/main.dart.js").is_file() else here / "build/web"
    parser = argparse.ArgumentParser(description="Serve PureLive Studio 6.4 on loopback")
    parser.add_argument("--port", type=int, default=DEFAULT_PORT)
    parser.add_argument("--dir", type=Path, default=web)
    parser.add_argument("--frames", type=Path, action="append", default=[])
    parser.add_argument("--open", action="store_true")
    parser.add_argument("--headless", action="store_true")
    args = parser.parse_args()

    for ext, mime in EXTRA_MIME.items():
        mimetypes.add_type(mime.split(";")[0], ext)

    root = args.dir.resolve()
    if not (root / "index.html").is_file():
        sys.stderr.write(f"[studio64_v2] Missing {root / 'index.html'}. Run flutter build web first.\n")
        return 1

    handler = functools.partial(StudioHandler, directory=str(root))
    server = ReusableThreadingServer((HOST, args.port), handler)
    server.frames_dirs = [p.resolve() for p in [*args.frames, here / "frames"]]
    built_assets = root / "assets" / "assets"
    asset_dir = built_assets if (built_assets / "catalog.json").is_file() else (here / "assets")
    server.total_boards = _count_served_boards(asset_dir) or 10310
    url = f"http://{HOST}:{args.port}/"
    print(f"PureLive Studio 6.4 listening at {url} (root: {root})", flush=True)
    if args.open and not args.headless:
        webbrowser.open(url)
    try:
        server.serve_forever()
    except KeyboardInterrupt:
        print("\n[studio64_v2] Stopped.", flush=True)
    finally:
        server.server_close()
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
