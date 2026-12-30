//! Host-only, read-only check using the exact asset loader used by Horizon.
#![forbid(unsafe_code)]

use horizon_client_render::assets::Assets;
use std::{path::Path, process::ExitCode};

fn main() -> ExitCode {
    let mut args = std::env::args_os().skip(1);
    let Some(root) = args.next() else {
        eprintln!("usage: lecm_read_prepared_resources <26.3 resource directory>");
        return ExitCode::from(2);
    };
    if args.next().is_some() {
        eprintln!("expected exactly one resource directory");
        return ExitCode::from(2);
    }

    // Assets::load intentionally holds the registry for the lifetime of the
    // process. Invoke this probe once and exit; do not call it in a Swift UI.
    match Assets::load(Path::new(&root)) {
        Ok(assets) => {
            println!("Horizon loaded {} block states.", assets.registry.len());
            ExitCode::SUCCESS
        }
        Err(error) => {
            eprintln!("Horizon could not load the prepared block assets: {error}");
            ExitCode::FAILURE
        }
    }
}
