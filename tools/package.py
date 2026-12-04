"""Builds FinalMap-<version>.zip, ready to upload.

Usage: python tools/package.py [output folder]

The version comes from git (tag releases as v1.2.3).

Takes the files git tracks, plus new files not yet committed, less anything
.gitignore or .pkgmeta leaves out. The zip goes to dist/ by default (not committed).
"""
import re
import subprocess
import sys
import zipfile
from fnmatch import fnmatch
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
NAME = "FinalMap"
ALWAYS_IGNORE = ["tools", "release", "dist", ".git", ".gitignore", ".pkgmeta"]


def pkgmeta_ignores():
    ignored, listing = [], False
    for line in (ROOT / ".pkgmeta").read_text(encoding="utf-8").splitlines():
        if re.match(r"^ignore:", line):
            listing = True
        elif listing and re.match(r"^\s+-\s+", line):
            ignored.append(line.split("-", 1)[1].strip())
        elif line and not line.startswith(" "):
            listing = False
    return ignored


def tracked_files():
    out = subprocess.run(
        ["git", "-c", "safe.directory=*", "ls-files", "-z", "--cached", "--others", "--exclude-standard"],
        cwd=ROOT, check=True, capture_output=True).stdout.decode("utf-8")
    return sorted(p for p in out.split("\0") if p and (ROOT / p).is_file())


def project_version():
    """The tag on this commit, else the last tag and how far past it, else the short revision."""
    return subprocess.run(
        ["git", "-c", "safe.directory=*", "describe", "--tags", "--always", "--dirty"],
        cwd=ROOT, check=True, capture_output=True, text=True).stdout.strip()


def main():
    ignored = ALWAYS_IGNORE + pkgmeta_ignores()
    files = [p for p in tracked_files()
             if not any(p == i or p.startswith(i.rstrip("/") + "/") or fnmatch(p, i) for i in ignored)]

    toc = (ROOT / f"{NAME}.toc").read_text(encoding="utf-8-sig")
    version = project_version()

    # every file the game is told to load must be in the zip
    wanted = [re.sub(r"\s*\[.*\]\s*$", "", line).strip().replace("\\", "/")
              for line in toc.splitlines() if line.strip() and not line.startswith("#")]
    missing = [w for w in wanted + ["Bindings.xml"] if w not in files]
    if missing:
        sys.exit(f"listed in the .toc but not packaged: {missing}")

    folder = Path(sys.argv[1]) if len(sys.argv) > 1 else ROOT / "dist"
    folder.mkdir(parents=True, exist_ok=True)
    out = folder / f"{NAME}-{version}.zip"
    with zipfile.ZipFile(out, "w", zipfile.ZIP_DEFLATED, compresslevel=6) as archive:
        for path in files:
            if path == f"{NAME}.toc":
                # filled in as CurseForge's packager does for its own builds
                data = (ROOT / path).read_bytes().replace(b"@project-version@", version.encode())
                archive.writestr(f"{NAME}/{path}", data, zipfile.ZIP_DEFLATED)
            else:
                archive.write(ROOT / path, f"{NAME}/{path}")

    size = sum((ROOT / p).stat().st_size for p in files)
    print(f"{out}\n{len(files)} files, {size / 1048576:.0f} MB unpacked, {out.stat().st_size / 1048576:.0f} MB zipped")


if __name__ == "__main__":
    main()
