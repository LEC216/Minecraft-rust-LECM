"""Attach the existing LECM ABI and pinned NCLR crates and the Wasm sandbox to Horizon's one staticlib."""

import shutil
import sys
from pathlib import Path

root, horizon, nclr = (Path(arg).resolve(strict=True) for arg in sys.argv[1:])
if horizon.parent != nclr.parent or nclr.name != "nclr":
    raise SystemExit("Horizon and nclr must be sibling checkouts")

client = horizon / "crates/horizon-client"
entry = client / "src/lecm_startup_entry.rs"
manifest = client / "Cargo.toml"
assembly = client / "src/lecm_device"
source = entry.read_text()
toml = manifest.read_text()
if toml.count("\n[dev-dependencies]\n") != 1 or "hzr-device" in toml:
    raise SystemExit("Unexpected Horizon dev-dependencies section")
if "#![deny(unsafe_code)]" not in source or "mod lecm_device_abi;" in source:
    raise SystemExit("Unexpected Horizon entry layout")

assembly.mkdir()
shutil.copyfile(root / "engine-probe/device_prepare.rs", assembly / "device_prepare.rs")
abi = (root / "engine-probe/device_prepare_abi.rs").read_text()
(assembly / "device_prepare_abi.rs").write_text(abi)
shutil.copyfile(root / "runtime/src/lib.rs", assembly / "launcher_runtime.rs")
shutil.copyfile(root / "engine-probe/LECMWasmABI.rs", assembly / "lecm_wasm_abi.rs")
shutil.copyfile(root / "engine-probe/LECMHmodABI.rs", assembly / "lecm_hmod_abi.rs")

# Keep the crate alongside Horizon/NCLR so the archived path resolves offline.
sandbox = horizon.parent / "wasm-sandbox"
(sandbox / "src").mkdir(parents=True)
for file in ("Cargo.toml", "src/lib.rs"):
    shutil.copyfile(root / "wasm-sandbox" / file, sandbox / file)


entry.write_text(source + """
// Reuse the reviewed C ABI and keep all Rust code in a single static archive.
#[allow(unsafe_code)]
#[path = "lecm_device/device_prepare_abi.rs"]
mod lecm_device_abi;
#[allow(unsafe_code)]
#[path = "lecm_device/launcher_runtime.rs"]
mod lecm_launcher_runtime;
#[allow(unsafe_code)]
#[path = "lecm_device/lecm_wasm_abi.rs"]
mod lecm_wasm_abi;
#[cfg(feature = "mods")]
#[allow(unsafe_code)]
#[path = "lecm_device/lecm_hmod_abi.rs"]
mod lecm_hmod_abi;
""")
manifest.write_text(toml.replace(
    "\n[dev-dependencies]\n",
    '\n[dev-dependencies]\n'
    'hzr-device = { path = "../../../nclr/port/hzr-device" }\n'
    'lecm-wasm-sandbox = { path = "../../../wasm-sandbox" }\n',
    1,
))
