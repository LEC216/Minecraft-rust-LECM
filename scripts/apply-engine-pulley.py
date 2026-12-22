"""Configure interpreted Horizon components and share runtime checks with import."""

import sys
from pathlib import Path


def replace_once(source: str, anchor: str, replacement: str) -> str:
    if source.count(anchor) != 1:
        raise ValueError(f"Pinned Horizon component anchor changed: {anchor!r}")
    return source.replace(anchor, replacement, 1)


horizon, = map(Path, sys.argv[1:])
manifest = horizon / "crates/horizon-mods/Cargo.toml"
toml = manifest.read_text()
toml = replace_once(
    toml,
    'features = ["runtime", "cranelift", "component-model", "std"]',
    'features = ["runtime", "cranelift", "component-model", "std", "pulley"]',
)
manifest.write_text(toml)

runtime = horizon / "crates/horizon-mods/src/runtime.rs"
source = runtime.read_text()
config = """            let mut config = Config::new();
            config.wasm_component_model(true).consume_fuel(true);
            let engine = Engine::new(&config).map_err(|e| e.to_string())?;
"""
pulley = """            let mut config = Config::new();
            // Translate guest modules only into interpreter bytecode. This patched
            // archive is used for iPhoneOS and the matching host-side checks.
            // Keep Wasmtime's optional threads feature off: Pulley cannot use it.
            config.target("pulley64").map_err(|e| e.to_string())?;
            config
                .wasm_component_model(true)
                .consume_fuel(true)
                .signals_based_traps(false)
                // Mobile address space is bounded; let the existing StoreLimits
                // cap each memory instead of reserving gigabytes of guard regions.
                .memory_reservation(0)
                .memory_reservation_for_growth(0)
                .memory_guard_size(0)
                .guard_before_linear_memory(false);
            let engine = Engine::new(&config).map_err(|e| e.to_string())?;
            if !engine.is_pulley() {
                return Err("LECM only runs Horizon mod components with Pulley".into());
            }
"""
source = replace_once(source, config, pulley)
body = """        let component =
            Component::new(engine, wasm).map_err(|e| format!("not a component: {e}"))?;
        let ty = component.component_type();
        let imports: Vec<String> = ty
            .imports(engine)
            .map(|(name, _)| name.to_string())
            .collect();
        m.check_imports(imports.iter().map(String::as_str))?;
        // A function this Horizon doesn't have: say so, not wasmtime's linking error.
        let functions = crate::api_level::imports(wasm)?;
        let (level, function) = crate::api_level::needed(functions.iter().map(String::as_str));
        if let Some(why) = crate::api_level::too_new(level, function) {
            return Err(why);
        }
"""
source = replace_once(
    source,
    body,
    "        let (component, functions) = lecm_checked_component(engine, m, wasm)?;\n",
)
# Keep the runtime and import checks on the same parsing path. from_binary
# explicitly rejects text and compiled artifacts from outside this process.
body = body.replace("Component::new(", "Component::from_binary(")
fn_body = "\n".join(line[4:] for line in body.rstrip().splitlines())
helper = (
    "fn lecm_checked_component(engine: &Engine, m: &Manifest, wasm: &[u8]) -> Result<(Component, Vec<String>), String> {\n"
    + fn_body
    + """
    Ok((component, functions))
}

/// Match the component against the actual game linker, without instantiation
/// or execution of any guest startup/export function.
pub fn lecm_check_component(package: &Package) -> Result<(), String> {
    let wasm = package.wasm.as_deref().ok_or_else(|| "Missing mod.wasm".to_owned())?;
    let mut mods = Mods::default();
    let (engine, linker) = mods.engine()?;
    let (component, _) = lecm_checked_component(engine, &package.manifest, wasm)?;
    let pre = linker.instantiate_pre(&component).map_err(|e| e.to_string())?;
    if package.manifest.side == Side::Server {
        server_bindings::HorizonServerModPre::new(pre).map_err(|e| e.to_string())?;
    } else {
        bindings::HorizonModPre::new(pre).map_err(|e| e.to_string())?;
    }
    Ok(())
}

"""
)
anchor = "impl Mods {\n"
source = replace_once(source, anchor, helper + anchor)
source = replace_once(
    source,
    """                .memory_size(MEMORY)
                .instances(16)
""",
    """                .memory_size(MEMORY)
                .instances(16)
                // Keep the total number of guest heaps and tables bounded too.
                .memories(4)
                .tables(16)
                .table_elements(65_536)
""",
)
runtime.write_text(source)
