#!/usr/bin/env python3
"""Describe the pinned source inputs; this inventory is not release approval."""
import argparse
import json
import pathlib
import re
import subprocess
import sys
import tomllib

PIN = "45d94ce96040196702624229170080c51f632e64"
SOURCE = "https://github.com/NativeCraftLauncherRust/NCLR"
PACKAGE = re.compile(r"port/(hzr-device|hzr-fetch|hzr-pack|hzr-bytecode|hzr-export(?:-[a-z]+)?)/Cargo.toml\Z")


def inventory(checkout, revision=PIN):
    def git(*args):
        return subprocess.check_output(["git", "-C", str(checkout), *args])

    commit = git("rev-parse", f"{revision}^{{commit}}").decode().strip()
    if commit != revision:
        raise ValueError("expected a full, exact pinned commit")
    paths = git("ls-tree", "-rz", "--name-only", commit, "--", "port", "LICENSE").decode().split("\0")
    declarations = []
    for path in sorted(p for p in paths if PACKAGE.fullmatch(p)):
        pkg = tomllib.loads(git("show", f"{commit}:{path}").decode("utf-8-sig"))["package"]
        declarations.append({
            "manifest": path,
            "name": pkg["name"],
            "version": pkg["version"],
            "declared_license": pkg.get("license"),
            "declared_license_file": pkg.get("license-file"),
        })
    if len(declarations) < 6 or "LICENSE" not in paths:
        raise ValueError("expected source declarations and the repository license")
    lock_name = "port/hzr-device/Cargo.lock"
    lock = tomllib.loads(git("show", f"{commit}:{lock_name}").decode())
    locked = [{
        "name": item["name"], "version": item["version"], "source": item["source"]
    } for item in lock["package"] if "source" in item]
    return {
        "upstream": SOURCE,
        "revision": commit,
        "repository_license": "LICENSE",
        "repository_license_first_line": git("show", f"{commit}:LICENSE").decode().splitlines()[0].strip(),
        "local_source_candidates": declarations,
        "lockfile": lock_name,
        "locked_external_packages": locked,
        "review_status": "inventory-only",
    }


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("checkout", type=pathlib.Path, help="existing NCLR Git checkout")
    args = parser.parse_args()
    try:
        print(json.dumps(inventory(args.checkout), ensure_ascii=False, indent=2))
    except (subprocess.CalledProcessError, ValueError, KeyError) as error:
        print(f"Could not produce pinned source inventory: {error}", file=sys.stderr)
        return 1
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
