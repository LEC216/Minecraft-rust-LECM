"""Prepare the pinned Horizon release using verified Mojang downloads."""
import hashlib
import json
import os
from pathlib import Path
import subprocess
import sys
from urllib.request import urlopen

root = Path.cwd()
engine = root / "engine"
cache = root / "horizon-data"
pin = json.loads((engine / "research-lock.json").read_text())["minecraft"]


def fetch(url, target, digest):
    if target.is_file() and hashlib.sha1(target.read_bytes()).hexdigest() == digest:
        return
    target.parent.mkdir(parents=True, exist_ok=True)
    temporary = target.with_suffix(target.suffix + ".part")
    with urlopen(url, timeout=90) as response, temporary.open("wb") as output:
        checksum = hashlib.sha1()
        while chunk := response.read(1024 * 1024):
            checksum.update(chunk)
            output.write(chunk)
    if checksum.hexdigest() != digest:
        temporary.unlink()
        raise RuntimeError(f"校验失败 {target.name}")
    os.replace(temporary, target)


manifest = cache / "26.3.json"
sha = pin["manifest_sha1"]
fetch(f"https://piston-meta.mojang.com/v1/packages/{sha}/26.3.json", manifest, sha)
metadata = json.loads(manifest.read_text())
for name in ("client", "server"):
    info = metadata["downloads"][name]
    fetch(info["url"], cache / f"{name}.jar", pin[f"{name}_sha1"])
libraries = cache / "libraries"
for lib in metadata["libraries"]:
    info = lib.get("downloads", {}).get("artifact")
    if info:
        path = Path(info["path"])
        if path.is_absolute() or ".." in path.parts:
            raise RuntimeError("无效的库路径")
        fetch(info["url"], libraries / path, info["sha1"])
command = json.loads(os.environ["LECM_PREPARE_CMD"]) if "LECM_PREPARE_CMD" in os.environ else [os.environ.get("LECM_PREPARE", str(root / "bin/horizon-prepare"))]
subprocess.run([
    *command, "--prepare", "--root", engine,
    "--output", sys.argv[1], "--version-json", manifest,
    "--client-jar", cache / "client.jar", "--server-jar", cache / "server.jar",
    "--libraries-dir", libraries,
], check=True)
if not (Path(sys.argv[1]) / "horizon-resources.json").is_file():
    raise RuntimeError("资源准备结束，但没有生成资源清单")
