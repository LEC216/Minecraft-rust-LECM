#!/usr/bin/env python3
"""Collect Cargo's resolved registry notices without exporting machine paths."""
import json
import re
import shutil
import sys
from pathlib import Path


def collect(metadata, target):
    target.mkdir(parents=True, exist_ok=False)
    entries = []
    for pkg in sorted(metadata["packages"], key=lambda p: (p["name"], p["version"])):
        if not pkg.get("source"):
            continue
        name, version = pkg["name"], pkg["version"]
        if not re.fullmatch(r"[A-Za-z0-9_.+-]+", f"{name}-{version}"):
            raise ValueError("unexpected dependency name")
        directory = Path(pkg["manifest_path"]).resolve().parent
        dest = target / f"{name}-{version}"
        dest.mkdir()
        names = {p for p in directory.iterdir()
                 if p.name.upper().startswith(("LICENSE", "COPYING", "NOTICE", "COPYRIGHT"))
                 and p.is_file() and p.resolve().parent == directory and p.stat().st_size <= 1024 * 1024}
        if pkg.get("license_file"):
            p = (directory / pkg["license_file"]).resolve()
            if directory in p.parents and p.is_file() and p.stat().st_size <= 1024 * 1024:
                names.add(p)
        if not pkg.get("license") and not names:
            raise ValueError(f"{name} {version} lacks a license declaration or notice")
        for p in sorted(names):
            shutil.copyfile(p, dest / p.name)
        entries.append({
            "name": name, "version": version, "source": pkg["source"],
            "license": pkg.get("license"), "repository": pkg.get("repository"),
            "authors": pkg.get("authors", []), "notice_files": sorted({p.name for p in names}),
        })
    if not entries:
        raise ValueError("no dependencies found in resolved metadata")
    (target / "manifest.json").write_text(json.dumps(entries, indent=2) + "\n", encoding="utf-8")


if __name__ == "__main__":
    document, output = sys.argv[1:]
    collect(json.loads(Path(document).read_text()), Path(output))
