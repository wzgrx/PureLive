"""Install the archived PureLive Studio edition without modifying a source checkout."""
from argparse import ArgumentParser
from concurrent.futures import ThreadPoolExecutor
from hashlib import sha256
from pathlib import Path
from shutil import copyfileobj
from tempfile import NamedTemporaryFile
from time import sleep
from urllib.request import urlopen
from zipfile import ZipFile
import os

BASE = "https://github.com/wzgrx/PureLive/releases/download/studio-6.3-max-8893/"
MANIFEST = Path(__file__).with_name("studio-8893.sha256")


def digest(path):
    h = sha256()
    with path.open("rb") as source:
        while chunk := source.read(1024 * 1024):
            h.update(chunk)
    return h.hexdigest()


def fetch(folder, name, expected, offline):
    out = folder / name
    if out.exists():
        if digest(out) == expected:
            return out
        raise SystemExit(f"Checksum mismatch. Move the damaged file aside first: {out}")
    if offline:
        raise SystemExit(f"Missing {out}")
    for attempt in range(3):
        try:
            print("Downloading", name, flush=True)
            with NamedTemporaryFile(dir=folder, delete=False) as dst:
                tmp = Path(dst.name)
                try:
                    with urlopen(BASE + name, timeout=120) as response:
                        copyfileobj(response, dst, length=1024 * 1024)
                except BaseException:
                    dst.close()
                    tmp.unlink(missing_ok=True)
                    raise
            if digest(tmp) != expected:
                tmp.unlink()
                raise OSError(f"Checksum mismatch for {name}")
            os.replace(tmp, out)
            return out
        except OSError:
            if attempt == 2:
                raise
            sleep(2 ** attempt)


def main():
    parser = ArgumentParser(description=__doc__)
    parser.add_argument("target", type=Path, help="New folder outside the repository")
    parser.add_argument("--from-dir", type=Path, help="Use existing ZIPs, without network access")
    parser.add_argument("--editor-only", action="store_true", help="Skip Flutter runtime images")
    args = parser.parse_args()
    root = args.target.expanduser().resolve()
    marker = root / ".studio-8893"
    if root.is_relative_to(Path(__file__).resolve().parents[2]):
        parser.error("Keep the standalone edition outside this repository.")
    if root.exists() and any(root.iterdir()) and not marker.is_dir():
        parser.error("Use a new folder to keep existing files intact.")
    marker.mkdir(parents=True, exist_ok=True)
    if marker.resolve(strict=True) != marker:
        parser.error("Invalid install marker")
    files = [(name, expected) for expected, name in (
        line.split("  ", 1) for line in MANIFEST.read_text("ascii").splitlines()
    ) if not args.editor_only or name == "PureLive-Studio.zip"]

    def install(pair):
        name, expected = pair
        if Path(name).name != name or not name.endswith(".zip"):
            raise ValueError(name)
        done = marker / (name + ".done")
        if done.exists() and done.read_text("ascii") == expected:
            print("Installed", name)
            return
        archive = fetch(args.from_dir or marker, name, expected, args.from_dir is not None)
        with ZipFile(archive) as zipped:
            for info in zipped.infolist():
                rel = Path(info.filename)
                if rel.anchor or ".." in rel.parts or rel.parts[0] == marker.name:
                    raise ValueError(info.filename)
                target = root / rel
                target.parent.mkdir(exist_ok=True, parents=True)
                if target.parent.resolve(strict=True) != target.parent or target.is_symlink():
                    raise ValueError(f"Unexpected link in {info.filename}")
                if target.exists():
                    with zipped.open(info) as source:
                        if sha256(source.read()).hexdigest() != digest(target):
                            raise ValueError(f"Existing file differs: {target}")
                    continue
                with zipped.open(info) as source, NamedTemporaryFile(dir=marker, delete=False) as f:
                    tmp = Path(f.name)
                    copyfileobj(source, f, length=1024 * 1024)
                os.replace(tmp, target)
        done.write_text(expected, "ascii")
        if not args.from_dir:
            archive.unlink()
        print("Verified", name, flush=True)

    install(files[0])
    with ThreadPoolExecutor(max_workers=3) as pool:
        list(pool.map(install, files[1:]))
    print("Open", root / "design/PureLive-Studio.html")


if __name__ == "__main__":
    main()
