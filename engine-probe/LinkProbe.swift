@main
enum LinkProbe {
    static func main() {
        precondition(lecm_horizon_reference_is_26_3() == 1)
        precondition(lecm_horizon_reference_elapsed_ticks(1_000, 1_050) == 1)
    }
}
