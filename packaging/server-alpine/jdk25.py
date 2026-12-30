import os, re, subprocess, shutil, hashlib, tempfile, tarfile
from pathlib import Path
from urllib.request import urlopen

musl = Path("/lib/ld-musl-x86_64.so.1").exists() and not Path("/etc/debian_version").exists()
name = "amazon-corretto-25.0.5.1.2-" + ("alpine-linux-x64" if musl else "linux-x64")
url = "https://corretto.aws/downloads/resources/25.0.5.1.2/" + name + ".tar.gz"
digest = ("2ce3a0fab37f9c6a2232f8b8a672ddb9a0130170144c6b6c49cda779e987f155" if musl
          else "8d2be3f035dbdb7f7475e2f7009b7dc20683bfc351ad41064218c8de596c9644")

def java_env(home):
    env = dict(os.environ)
    if musl:
        env["LD_LIBRARY_PATH"] = str(home / "lib") + (os.pathsep + env["LD_LIBRARY_PATH"] if env.get("LD_LIBRARY_PATH") else "")
    return env

def valid(home):
    try:
        # Do not accept a GNU JDK that only happens to start through Alpine gcompat.
        if musl and b"/lib/ld-musl-x86_64.so.1\0" not in (home / "bin/java").read_bytes():
            return False
        for cmd in ("java", "javac"):
            out = subprocess.check_output([home/"bin"/cmd, "-version"], stderr=subprocess.STDOUT, timeout=15, env=java_env(home))
            if not re.search(rb'(?:version "|javac )25(?:[."\s-]|$)', out):
                return False
        return True
    except (OSError, subprocess.SubprocessError):
        return False

def select():
    for key in ("LECM_JAVA_HOME", "JAVA_HOME"):
        if os.getenv(key):
            home = Path(os.environ[key]).resolve()
            if valid(home):
                return home
    java = shutil.which("java")
    if java:
        home = Path(java).resolve().parent.parent
        if valid(home):
            return home
    for base in (Path("/opt"), Path("/usr/lib/jvm"), Path.cwd()):
        for home in base.glob("*25*"):
            if valid(home):
                return home
    cache = Path("horizon-data").resolve()
    cache.mkdir(exist_ok=True)
    home = cache/name
    if valid(home):
        return home
    with tempfile.TemporaryDirectory(dir=cache) as tmp:
        archive = Path("jdk25-alpine.tar.gz" if musl else "jdk25.tar.gz")
        if not archive.exists():
            print("[LECM] Downloading compatible Corretto 25", flush=True)
            archive = Path(tmp)/"jdk.tar.gz"
            with urlopen(url, timeout=120) as src, archive.open("wb") as dst:
                shutil.copyfileobj(src, dst)
        h = hashlib.sha256()
        with archive.open("rb") as src:
            for chunk in iter(lambda: src.read(1048576), b""):
                h.update(chunk)
        if h.hexdigest() != digest:
            raise SystemExit("[LECM] JDK SHA-256 mismatch")
        print("[LECM] Installing verified platform-compatible JDK 25", flush=True)
        with tarfile.open(archive) as tar:
            if hasattr(tarfile, "data_filter"):
                tar.extractall(tmp, filter="data")
            else:
                tar.extractall(tmp)
        if not valid(Path(tmp)/name):
            raise SystemExit("[LECM] JDK cannot run in horizon-data. Check mount permissions.")
        if home.exists():
            home.rename(Path(tmp)/"old")
        (Path(tmp)/name).rename(home)
    return home

def activate():
    home = select()
    os.environ.update(java_env(home))
    os.environ["JAVA_HOME"] = str(home)
    os.environ["PATH"] = str(home/"bin") + os.pathsep + os.environ.get("PATH","")
    print("[LECM] JDK 25 selected", home, flush=True)
