import json, os, shutil, signal, stat, subprocess, sys, tempfile
from pathlib import Path

resources, port, mode = sys.argv[1:]
root = Path.cwd()
folder = root / "horizon-mods"
folder.mkdir(exist_ok=True)
mods = []
for path in sorted(folder.iterdir()):
    if path.name.startswith("."):
        continue
    if path.is_symlink():
        sys.exit(f"[LECM] Refusing symlink {path}")
    if (path.is_file() and path.suffix == ".hmod") or (path.is_dir() and (path/"horizon-mod.toml").is_file()):
        mods.append(str(path))
    else:
        print("[LECM] Ignored", path.name, flush=True)
print(f"[LECM] Horizon 41bdb7d | LECM 0.0.22 | Mod API 11 | {len(mods)} mod candidates", flush=True)
os.environ["LECM_AUTO_MODS"] = "1"

def executable(name, temp):
    src = root / "bin" / name
    if os.access(src, os.X_OK):
        return src
    dst = Path(temp) / name
    shutil.copyfile(src, dst)
    dst.chmod(0o700)
    if not os.access(dst, os.X_OK):
        sys.exit("临时目录无法执行程序，请将 TMPDIR 指向可写且允许执行的目录")
    print("[LECM] Using private executable copy of", name, flush=True)
    return dst

runtime = root / "runtime" / "glibc-x86_64"
loader = runtime / "ld-linux-x86-64.so.2"
# Invoke GNU-linked engine through its own GNU loader on musl hosts; never replace system libraries.
musl = Path("/lib/ld-musl-x86_64.so.1").exists() and not Path("/etc/debian_version").exists()

def native_command(name, tmp):
    binary = executable(name, tmp)
    if not musl:
        return [str(binary)]
    libs = runtime
    ld = loader
    if not os.access(ld, os.X_OK):
        libs = Path(tmp) / "glibc-x86_64"
        if not libs.exists():
            shutil.copytree(runtime, libs)
        ld = libs / loader.name
        ld.chmod(0o700)
    if not os.access(ld, os.X_OK):
        sys.exit("[LECM] GNU compatibility loader cannot execute in temporary directory")
    return [str(ld), "--inhibit-cache", "--library-path", str(libs), str(binary)]

def run_foreground(args):
    # Keep temp executable/lib files available until the game process exits.
    child = subprocess.Popen(args)
    def forward(sig, _frame):
        if child.poll() is None:
            child.send_signal(sig)
    signal.signal(signal.SIGTERM, forward)
    signal.signal(signal.SIGINT, forward)
    return child.wait()

if musl:
    print("[LECM] Alpine/musl detected; private GNU compatibility loader for Horizon", flush=True)

with tempfile.TemporaryDirectory(prefix="lecm-") as tmp:
    if mode == "--check-mods":
        os.environ["LECM_CHECK_ROOT"] = resources
        subprocess.run([*native_command("horizon-client", tmp), "--lecm-check-mods", *mods], check=True)
        sys.exit(0)
    manifest = Path(resources) / "horizon-resources.json"
    if mode == "--check" or not manifest.is_file() or not manifest.stat().st_size:
        import jdk25
        jdk25.activate()
    if mode == "--check":
        for name in ("horizon-prepare", "horizon-client"):
            subprocess.run([*native_command(name, tmp), "--help"], check=True)
        print("[LECM] Executable check passed")
        sys.exit(0)
    manifest = Path(resources) / "horizon-resources.json"
    if not manifest.is_file() or not manifest.stat().st_size:
        prepare = native_command("horizon-prepare", tmp)
        env = dict(os.environ, LECM_PREPARE_CMD=json.dumps(prepare))
        subprocess.run([sys.executable, "prepare.py", resources], env=env, check=True)
    if mode == "--prepare-only":
        sys.exit(0)
    client = native_command("horizon-client", tmp)
    args = [*client, "--resources", resources, *[arg for path in mods for arg in ("--dev-mod", path)], "--dedicated", "--nogui", "--port", port]
    os.environ["HORIZON_NO_AUDIO"] = "1"
    if all(not str(a).startswith(str(tmp) + os.sep) for a in client):
        os.execv(client[0], args)
    sys.exit(run_foreground(args))
