"""Turn the pinned, already overlaid native iOS entry into a C-callable library."""

import sys
from pathlib import Path

source = Path(sys.argv[1]) / "crates/horizon-client"
original = (source / "src/main.rs").read_text()
entry = source / "src/lecm_startup_entry.rs"
if entry.exists():
    raise ValueError("LECM static entry already exists")


def once(old: str, new: str) -> None:
    global original
    if original.count(old) != 1:
        raise ValueError(f"native entry changed: {old!r}")
    original = original.replace(old, new, 1)


# Keep all upstream module layout relative to src/, but don't export main.
# The sole allow is for the stable symbol name; the body stays safe Rust.
once("#![forbid(unsafe_code)]", "#![deny(unsafe_code)]")
once("fn main() {", """/// Starts the native game. Invoke only on the initial main thread, before
/// UIKit is started, and never start a different app if this function returns.
#[allow(unsafe_code)]
#[unsafe(no_mangle)]
pub extern "C" fn lecm_horizon_enter_ios() -> i32 {""")
once("        std::process::exit(1);", "        return 1;")
once("""        std::process::exit(if usage {
            game::exit_code::USAGE
        } else {
            game::exit_code::ERROR
        });""", """        return if usage {
            game::exit_code::USAGE
        } else {
            game::exit_code::ERROR
        };""")
once("""    logging::flush();
}

/// Prepare only writable game storage""", """    logging::flush();
    0
}

/// Prepare only writable game storage""")
entry.write_text(original)
with (source / "Cargo.toml").open("a") as manifest:
    manifest.write('''
[[example]]
name = "lecm_horizon_startup_entry"
path = "src/lecm_startup_entry.rs"
crate-type = ["staticlib"]
''')
