//! LECM's opt-in Wasm ABI v1. No application capabilities are exposed.
#![forbid(unsafe_code)]

use std::fmt;
use wasmi::{
    CompilationMode, Config, EnforcedLimits, Engine, Linker, Module, Store, StoreLimits,
    StoreLimitsBuilder, TrapCode,
};

/// A binary Wasm file must fit within 256 KiB.
pub const MAX_MODULE_BYTES: usize = 256 * 1024;
/// At most one linear memory is allowed, with an 8 MiB limit.
pub const MAX_MEMORY_BYTES: usize = 8 * 1024 * 1024;
/// At most one table is allowed, with at most 1,024 elements.
pub const MAX_TABLE_ELEMENTS: usize = 1_024;
/// Wasmi's execution budget for one invocation, not a wall-clock deadline.
pub const FUEL_PER_CALL: u64 = 100_000;

const ENTRY_POINT: &str = "lecm_run";
const CORE_WASM_HEADER: [u8; 8] = *b"\0asm\x01\0\0\0";

#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum SandboxError {
    ModuleTooLarge,
    InvalidModule,
    ImportsDenied,
    InstantiationRejected,
    InvalidEntryPoint,
    FuelExhausted,
    GuestTrapped,
    RuntimeConfiguration,
}

impl fmt::Display for SandboxError {
    fn fmt(&self, f: &mut fmt::Formatter<'_>) -> fmt::Result {
        f.write_str(match self {
            Self::ModuleTooLarge => "Wasm 模块超过大小限制",
            Self::InvalidModule => "Wasm 模块无效或使用了禁用特性",
            Self::ImportsDenied => "Wasm 沙盒不允许导入宿主功能",
            Self::InstantiationRejected => "Wasm 模块无法初始化或超过资源限制",
            Self::InvalidEntryPoint => "Wasm 必须导出 lecm_run(i32) -> i32",
            Self::FuelExhausted => "Wasm 超出本次执行预算",
            Self::GuestTrapped => "Wasm 执行被中止",
            Self::RuntimeConfiguration => "Wasm 沙盒初始化失败",
        })
    }
}

impl std::error::Error for SandboxError {}

/// Validate a binary module and call `lecm_run(i32) -> i32` in a fresh instance.
///
/// Every invocation gets independent memory, globals, and fuel. There is no
/// linker registration API here: even unused imports are rejected. No paths,
/// credentials, filesystem, network, clock or world handles cross the ABI.
/// A future host must also cap queued/concurrent runs and avoid the UI/render thread.
pub fn run_i32(wasm: &[u8], input: i32) -> Result<i32, SandboxError> {
    if wasm.len() > MAX_MODULE_BYTES {
        return Err(SandboxError::ModuleTooLarge);
    }
    if !wasm.starts_with(&CORE_WASM_HEADER) {
        return Err(SandboxError::InvalidModule);
    }

    let mut config = Config::default();
    config
        .compilation_mode(CompilationMode::Eager)
        .enforced_limits(EnforcedLimits::strict())
        .ignore_custom_sections(true)
        .allow_start_fn(false)
        .consume_fuel(true)
        .floats(false)
        .wasm_multi_memory(false)
        .set_min_stack_height(1_024)
        .set_max_stack_height(256 * 1_024)
        .set_max_recursion_depth(64);
    let engine = Engine::new(&config);
    let module = Module::new(&engine, wasm).map_err(|_| SandboxError::InvalidModule)?;
    if module.imports().next().is_some() {
        return Err(SandboxError::ImportsDenied);
    }

    let limits = StoreLimitsBuilder::new()
        .instances(1)
        .memories(1)
        .tables(1)
        .memory_size(MAX_MEMORY_BYTES)
        .table_elements(MAX_TABLE_ELEMENTS)
        .trap_on_grow_failure(true)
        .build();
    let mut store = Store::new(&engine, limits);
    store.limiter(|limits: &mut StoreLimits| limits);
    store
        .set_fuel(FUEL_PER_CALL)
        .map_err(|_| SandboxError::RuntimeConfiguration)?;
    let instance = Linker::new(&engine)
        .instantiate_and_start(&mut store, &module)
        .map_err(|_| SandboxError::InstantiationRejected)?;
    let entry = instance
        .get_typed_func::<i32, i32>(&store, ENTRY_POINT)
        .map_err(|_| SandboxError::InvalidEntryPoint)?;
    entry.call(&mut store, input).map_err(|err| {
        if matches!(err.as_trap_code(), Some(TrapCode::OutOfFuel)) {
            SandboxError::FuelExhausted
        } else {
            SandboxError::GuestTrapped
        }
    })
}

#[cfg(test)]
mod tests {
    use super::*;

    // Tiny core Wasm fixtures, with no additional parser or WAT runtime dependency.
    fn section(module: &mut Vec<u8>, id: u8, bytes: &[u8]) {
        assert!(bytes.len() < 128);
        module.extend([id, bytes.len() as u8]);
        module.extend(bytes);
    }

    fn fixture(
        body: &[u8],
        imports: Option<&[u8]>,
        table: Option<&[u8]>,
        memory: Option<&[u8]>,
        export: bool,
    ) -> Vec<u8> {
        let mut wasm = CORE_WASM_HEADER.to_vec();
        section(&mut wasm, 1, &[1, 0x60, 1, 0x7f, 1, 0x7f]); // (i32) -> i32
        if let Some(imports) = imports {
            section(&mut wasm, 2, imports);
        }
        section(&mut wasm, 3, &[1, 0]);
        if let Some(table) = table {
            section(&mut wasm, 4, table);
        }
        if let Some(memory) = memory {
            section(&mut wasm, 5, memory);
        }
        if export {
            let mut name = vec![1, ENTRY_POINT.len() as u8];
            name.extend_from_slice(ENTRY_POINT.as_bytes());
            name.extend([0, u8::from(imports.is_some())]);
            section(&mut wasm, 7, &name);
        }
        let mut code = vec![1, body.len() as u8 + 1, 0];
        code.extend(body);
        section(&mut wasm, 10, &code);
        wasm
    }

    const ADD_ONE: &[u8] = &[0x20, 0, 0x41, 1, 0x6a, 0x0b];

    #[test]
    fn runs_a_pure_integer_function() {
        let wasm = fixture(ADD_ONE, None, None, None, true);
        assert_eq!(run_i32(&wasm, 41), Ok(42));
        assert_eq!(run_i32(&wasm, i32::MAX), Ok(i32::MIN));
    }

    #[test]
    fn mutable_globals_are_fresh_for_each_call() {
        let mut wasm = CORE_WASM_HEADER.to_vec();
        section(&mut wasm, 1, &[1, 0x60, 1, 0x7f, 1, 0x7f]);
        section(&mut wasm, 3, &[1, 0]);
        // One mutable i32 global initialized to zero.
        section(&mut wasm, 6, &[1, 0x7f, 1, 0x41, 0, 0x0b]);
        let mut export = vec![1, ENTRY_POINT.len() as u8];
        export.extend_from_slice(ENTRY_POINT.as_bytes());
        export.extend([0, 0]);
        section(&mut wasm, 7, &export);
        // g = g + input; return g
        section(&mut wasm, 10, &[1, 11, 0, 0x23, 0, 0x20, 0, 0x6a, 0x24, 0, 0x23, 0, 0x0b]);
        assert_eq!(run_i32(&wasm, 7), Ok(7));
        assert_eq!(run_i32(&wasm, 3), Ok(3));
    }

    #[test]
    fn rejects_oversized_nonbinary_and_missing_entry() {
        assert_eq!(run_i32(&vec![0; MAX_MODULE_BYTES + 1], 0), Err(SandboxError::ModuleTooLarge));
        assert_eq!(run_i32(b"(module)", 0), Err(SandboxError::InvalidModule));
        let wasm = fixture(ADD_ONE, None, None, None, false);
        assert_eq!(run_i32(&wasm, 0), Err(SandboxError::InvalidEntryPoint));
    }

    #[test]
    fn rejects_imports_even_if_the_entry_does_not_use_them() {
        // One unused function import: host.echo, type index 0.
        let import = [1, 4, b'h', b'o', b's', b't', 4, b'e', b'c', b'h', b'o', 0, 0];
        let wasm = fixture(ADD_ONE, Some(&import), None, None, true);
        assert_eq!(run_i32(&wasm, 0), Err(SandboxError::ImportsDenied));
    }

    #[test]
    fn halts_when_a_loop_spends_its_budget() {
        // loop { br 0 }; unreachable
        let wasm = fixture(&[0x03, 0x40, 0x0c, 0, 0x0b, 0x00, 0x0b], None, None, None, true);
        assert_eq!(run_i32(&wasm, 0), Err(SandboxError::FuelExhausted));
    }

    #[test]
    fn enforces_memory_growth_and_table_allocation_limits() {
        // Initially 1 page. Grow by 128 pages, discard result, return input.
        let grow = &[0x41, 0x80, 0x01, 0x40, 0, 0x1a, 0x20, 0, 0x0b];
        let wasm = fixture(grow, None, None, Some(&[1, 0, 1]), true);
        assert_eq!(run_i32(&wasm, 0), Err(SandboxError::GuestTrapped));

        // One funcref table with 1,025 initial elements.
        let table = [1, 0x70, 0, 0x81, 0x08];
        let wasm = fixture(ADD_ONE, None, Some(&table), None, true);
        assert_eq!(run_i32(&wasm, 0), Err(SandboxError::InstantiationRejected));
    }

    #[test]
    fn disallows_automatic_start_even_with_a_valid_export() {
        let mut wasm = CORE_WASM_HEADER.to_vec();
        // Type 0 is our entry; type 1 is a valid zero-argument start signature.
        section(&mut wasm, 1, &[2, 0x60, 1, 0x7f, 1, 0x7f, 0x60, 0, 0]);
        section(&mut wasm, 3, &[2, 0, 1]);
        let mut export = vec![1, ENTRY_POINT.len() as u8];
        export.extend_from_slice(ENTRY_POINT.as_bytes());
        export.extend([0, 0]);
        section(&mut wasm, 7, &export);
        section(&mut wasm, 8, &[1]);
        section(&mut wasm, 10, &[2, 4, 0, 0x20, 0, 0x0b, 2, 0, 0x0b]);
        assert_eq!(run_i32(&wasm, 0), Err(SandboxError::InvalidModule));
    }
}
