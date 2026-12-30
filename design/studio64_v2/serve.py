#!/usr/bin/env python3
"""Loopback-only HTTP server for PureLive Studio 6.4 and its catalog frames."""

from __future__ import annotations

import argparse
from datetime import datetime, timezone
import functools
import http.server
import json
import mimetypes
import re
import sys
import tempfile
import threading
import webbrowser
from pathlib import Path
from urllib.parse import unquote, urlsplit

HOST = "127.0.0.1"
DEFAULT_PORT = 19640
REVIEWS_FILE = Path(__file__).resolve().parent / "review/user_reviews.local.json"
REVIEWS_LOCK = threading.Lock()
MAX_REVIEW_BYTES = 2 * 1024 * 1024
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


def _read_reviews():
    try:
        data = json.loads(REVIEWS_FILE.read_text(encoding="utf-8"))
    except FileNotFoundError:
        data = {}
    if not isinstance(data, dict):
        raise ValueError
    revision = data.setdefault("revision", 0)
    if type(revision) is not int or revision < 0:
        raise ValueError
    data.setdefault("reviews", {})
    data.setdefault("notes", {})
    return data


def _save_reviews(data, base_revision):
    current = _read_reviews()
    revision = current["revision"]
    if base_revision != revision:
        return 409, dict(error="conflict", revision=revision, reviews=current["reviews"], notes=current["notes"])
    data["revision"] = revision + 1
    payload = json.dumps(data, ensure_ascii=False, allow_nan=False).encode("utf-8")
    REVIEWS_FILE.parent.mkdir(parents=True, exist_ok=True)
    path = None
    try:
        with tempfile.NamedTemporaryFile(dir=REVIEWS_FILE.parent, delete=False) as tmp:
            path = Path(tmp.name)
            tmp.write(payload)
        path.replace(REVIEWS_FILE)
    finally:
        if path is not None:
            path.unlink(missing_ok=True)
    return 200, dict(ok=True, revision=revision + 1)


class ReusableThreadingServer(http.server.ThreadingHTTPServer):
    allow_reuse_address = True
    daemon_threads = True
    frames_dirs: list[Path] = []
    board_keys: set[str] = set()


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
                    if f.suffix == ".png" and f.stem in self.server.board_keys and f.is_file():
                        seen.add(f.stem)
        return len(seen)

    def _json(self, value, send_body=True, status=200):
        payload = json.dumps(value, ensure_ascii=False).encode("utf-8")
        self.send_response(status)
        self.send_header("Content-Type", "application/json; charset=utf-8")
        self.send_header("Content-Length", str(len(payload)))
        self.end_headers()
        if send_body:
            self.wfile.write(payload)

    def _local_review_request(self):
        port = self.server.server_port
        hosts = {f"{HOST}:{port}", f"localhost:{port}"}
        host = self.headers.get("Host")
        if (self.client_address[0] != HOST or host not in hosts
                or self.headers.get("Origin", f"http://{host}") != f"http://{host}"):
            self.send_error(403)
            return False
        return True

    def do_POST(self):
        if unquote(urlsplit(self.path).path) != "/api/reviews":
            self.send_error(404)
            return
        if not self._local_review_request():
            return
        try:
            size = int(self.headers.get("Content-Length", "0"))
            if size > MAX_REVIEW_BYTES:
                self.send_error(413)
                return
            if size <= 0 or "Transfer-Encoding" in self.headers:
                raise ValueError
            body = self.rfile.read(size)
            data = json.loads(body.decode("utf-8"))
            if (len(body) != size or not isinstance(data, dict)
                    or data.keys() - {"reviews", "notes", "updated_at", "base_revision"}):
                raise ValueError
            base_revision = data.pop("base_revision", None)
            if type(base_revision) is not int or base_revision < 0:
                raise ValueError
            for name in ("reviews", "notes"):
                if not isinstance(data.get(name), dict) or not all(isinstance(v, str) for v in data[name].values()):
                    raise ValueError
            stamp = data.setdefault("updated_at", datetime.now(timezone.utc).isoformat())
            if type(stamp) not in (str, int, float):
                raise ValueError
            json.dumps(data, ensure_ascii=False, allow_nan=False).encode("utf-8")
        except (ValueError, RecursionError):
            self.send_error(400, "Invalid review JSON")
            return
        try:
            with REVIEWS_LOCK:
                status, response = _save_reviews(data, base_revision)
        except (OSError, ValueError):
            self.send_error(500, "Review save failed")
            return
        self._json(response, status=status)

    def _serve_dynamic(self, send_body: bool) -> bool:
        clean = unquote(urlsplit(self.path).path)
        if clean == "/api/frames-status":
            self._json({"rendered": self._count_frames(), "total": len(self.server.board_keys) or 10650}, send_body)
            return True
        if clean == "/api/reviews":
            if self._local_review_request():
                try:
                    with REVIEWS_LOCK:
                        data = _read_reviews()
                    self._json(data, send_body)
                except (OSError, ValueError):
                    self.send_error(500, "Review read failed")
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


def _served_board_keys(asset_dir: Path) -> set[str]:
    try:
        base = json.loads((asset_dir / "catalog.json").read_text(encoding="utf-8-sig"))
        if not isinstance(base, dict) or not isinstance(base.get("boards"), list):
            return set()
        base_entries = base.get("entries") if isinstance(base.get("entries"), dict) else {}
        base_groups = base.get("groups") if isinstance(base.get("groups"), dict) else {}
        seen = {
            row[0]
            for row in base["boards"]
            if isinstance(row, list) and len(row) == 8 and isinstance(row[0], str) and row[0]
        }
    except (OSError, ValueError, TypeError, AttributeError):
        return set()
    ext_path = asset_dir / "catalog_extensions.json"
    if ext_path.is_file():
        try:
            ext = json.loads(ext_path.read_text(encoding="utf-8-sig"))
            if not isinstance(ext, dict):
                return seen
            raw_groups = ext.get("groups")
            raw_packs = ext.get("packs")
            raw_entries = ext.get("entries")
            raw_boards = ext.get("boards")
            if (raw_groups is not None and not isinstance(raw_groups, dict)) or (
                raw_packs is not None and not isinstance(raw_packs, list)
            ) or (raw_entries is not None and not isinstance(raw_entries, dict)) or (
                raw_boards is not None and not isinstance(raw_boards, list)
            ):
                return seen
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
    return seen


def _count_served_boards(asset_dir: Path) -> int:
    return len(_served_board_keys(asset_dir))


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
    server.board_keys = _served_board_keys(asset_dir)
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
