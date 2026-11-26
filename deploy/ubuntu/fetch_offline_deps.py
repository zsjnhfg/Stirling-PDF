#!/usr/bin/env python3
"""Build an offline .deb bundle for the Stirling-PDF runtime deps (Ubuntu 24.04 amd64).

Runs on any machine with internet; the output directory can be copied to an
air-gapped Ubuntu 24.04 box and installed with `bash install-deps.sh`.

    python fetch_offline_deps.py --out ./offline-deps-noble-amd64
"""
from __future__ import annotations

import argparse
import gzip
import io
import os
import re
import subprocess
import sys
import urllib.request
from collections import deque

MIRROR = "https://mirrors.tuna.tsinghua.edu.cn/ubuntu"
SUITES = ["noble", "noble-updates", "noble-security"]
COMPONENTS = ["main", "universe"]
ARCH = "amd64"

SEEDS = [
    "ghostscript",
    "qpdf",
    "tesseract-ocr",
    "tesseract-ocr-chi-sim",
    "tesseract-ocr-eng",
    "fonts-noto-cjk",
]

VER_RE = re.compile(r"(\d+|[a-zA-Z]+)")


def ver_key(v: str):
    # Uniform (kind, value) tuples so ints and strings never get compared directly.
    return [(0, int(p)) if p.isdigit() else (1, p) for p in VER_RE.findall(v)]


def fetch(url: str) -> bytes:
    req = urllib.request.Request(url, headers={"User-Agent": "offline-deps/1.0"})
    with urllib.request.urlopen(req, timeout=120) as r:
        return r.read()


def load_index():
    """name -> best (version, filename, depends list)"""
    index: dict[str, tuple] = {}
    provides: dict[str, str] = {}
    for suite in SUITES:
        for comp in COMPONENTS:
            url = f"{MIRROR}/dists/{suite}/{comp}/binary-{ARCH}/Packages.gz"
            try:
                raw = gzip.decompress(fetch(url))
            except Exception as e:  # noqa: BLE001
                print(f"  skip {suite}/{comp}: {e}", file=sys.stderr)
                continue
            print(f"  index {suite}/{comp} {len(raw)//1024} KB", file=sys.stderr)
            for block in raw.decode("utf-8", "replace").split("\n\n"):
                if not block.strip():
                    continue
                fields = {}
                cur = None
                for line in block.splitlines():
                    if line.startswith(" ") and cur:
                        fields[cur] += " " + line.strip()
                    elif ":" in line:
                        cur, _, val = line.partition(":")
                        fields[cur] = val.strip()
                name = fields.get("Package")
                if not name:
                    continue
                ver = fields.get("Version", "0")
                filename = fields.get("Filename")
                depends = fields.get("Depends", "")
                if filename:
                    prev = index.get(name)
                    if prev is None or ver_key(ver) > ver_key(prev[0]):
                        index[name] = (ver, filename, depends)
                for prov in fields.get("Provides", "").split(","):
                    pname = prov.strip().split(" ")[0]
                    if pname:
                        provides.setdefault(pname, name)
    return index, provides


def deps_of(depends: str):
    for part in depends.split(","):
        part = part.strip()
        if not part:
            continue
        first = part.split("|")[0].strip()
        name = re.split(r"[\s(:]", first)[0].strip()
        if name:
            yield name


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--out", default="offline-deps-noble-amd64")
    args = ap.parse_args()

    print("building index ...", file=sys.stderr)
    index, provides = load_index()
    print(f"  {len(index)} binary packages indexed", file=sys.stderr)

    seen: set[str] = set()
    queue = deque(SEEDS)
    picked: list[tuple[str, str, str]] = []
    missing: list[str] = []

    while queue:
        name = queue.popleft()
        if name in seen:
            continue
        seen.add(name)
        entry = index.get(name)
        if entry is None:
            real = provides.get(name)
            entry = index.get(real) if real else None
            if entry is None:
                missing.append(name)
                continue
        ver, filename, depends = entry
        picked.append((name, ver, filename))
        for d in deps_of(depends):
            if d not in seen:
                queue.append(d)

    os.makedirs(os.path.join(args.out, "debs"), exist_ok=True)
    total = 0
    for name, ver, filename in sorted(picked):
        dest = os.path.join(args.out, "debs", os.path.basename(filename))
        if os.path.exists(dest) and os.path.getsize(dest) > 0:
            total += os.path.getsize(dest)
            continue
        url = f"{MIRROR}/{filename}"
        try:
            data = fetch(url)
        except Exception as e:  # noqa: BLE001
            print(f"  FAIL {name}: {e}", file=sys.stderr)
            continue
        with open(dest, "wb") as f:
            f.write(data)
        total += len(data)
        print(f"  {name} {ver} {len(data)//1024} KB", file=sys.stderr)

    with open(os.path.join(args.out, "MANIFEST.txt"), "w", encoding="utf-8") as f:
        f.write("# package version file\n")
        for name, ver, filename in sorted(picked):
            f.write(f"{name}\t{ver}\t{os.path.basename(filename)}\n")

    install = os.path.join(args.out, "install-deps.sh")
    with open(install, "w", encoding="utf-8", newline="\n") as f:
        f.write(
            "#!/usr/bin/env bash\n"
            "# Installs the bundled .debs on an air-gapped Ubuntu 24.04 (amd64).\n"
            "set -euo pipefail\n"
            'cd "$(dirname "$0")"\n'
            "sudo dpkg -i debs/*.deb || true\n"
            "# A missing dependency only shows up here; nothing else needs the network.\n"
            "sudo dpkg --configure -a\n"
            'echo "done: $(ls debs/*.deb | wc -l) packages"\n'
            "gs --version; qpdf --version; tesseract --list-langs\n"
        )
    os.chmod(install, 0o755)

    print(f"\n{len(picked)} packages, {total/1024/1024:.1f} MB -> {args.out}")
    if missing:
        print("unresolved names (safe to ignore if already installed):", ", ".join(sorted(set(missing))))


if __name__ == "__main__":
    main()
