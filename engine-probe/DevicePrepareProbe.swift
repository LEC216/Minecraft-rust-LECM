// A link-only executable. It must not be bundled into LECM or installed.
@main
struct DevicePrepareLinkProbe {
    static func main() {
        var error = [CChar](repeating: 0, count: 128)
        let result = error.withUnsafeMutableBufferPointer {
            lecm_prepare_probe_run(nil, nil, nil, nil, $0.baseAddress, $0.count)
        }
        precondition(result == 2 && error[0] != 0)
    }
}
