//! LECM-only diagnostic. It does not start Horizon or touch game data.
#![deny(unsafe_code)]

#[allow(unsafe_code)] // Export this symbol under a stable C name.
#[unsafe(no_mangle)]
pub extern "C" fn lecm_horizon_reference_is_26_3() -> u8 {
    u8::from(horizon_core::VANILLA_VERSION == "26.3")
}

#[allow(unsafe_code)]
#[unsafe(no_mangle)]
pub extern "C" fn lecm_horizon_reference_elapsed_ticks(start_ms: i64, end_ms: i64) -> f32 {
    let mut clock = horizon_client::clock::Timer::new(20.0, start_ms);
    clock.advance_real_time(end_ms);
    clock.realtime_delta_ticks()
}
