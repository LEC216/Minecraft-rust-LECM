#if LECM_DEVICE_PREPARE
import Foundation

enum DeviceResourceAssembly {
    private struct Failure: LocalizedError {
        let errorDescription: String?
        init(_ detail: String) { errorDescription = detail }
    }

    static func prepare(cache: URL, appSupport: URL) async throws {
        try await Task.detached(priority: .userInitiated) {
            let destination = DevicePreparedResources.destination(in: appSupport)
            if DevicePreparedResources.looksComplete(in: destination) { return }

            var parent = destination.deletingLastPathComponent()
            try FileManager.default.createDirectory(at: parent, withIntermediateDirectories: true)
            var noBackup = URLResourceValues()
            noBackup.isExcludedFromBackup = true
            try parent.setResourceValues(noBackup)

            // The C bridge is synchronous and cannot be cancelled yet. It only
            // publishes after verification and never replaces a prior directory.
            var error = [CChar](repeating: 0, count: 768)
            let status = cache.path.withCString { cachePath in
                destination.path.withCString { outputPath in
                    error.withUnsafeMutableBufferPointer { buffer in
                        lecm_prepare_probe_run(cachePath, outputPath, nil, nil, buffer.baseAddress, buffer.count)
                    }
                }
            }
            guard status == 0 else {
                let detail = error.withUnsafeBufferPointer {
                    $0.baseAddress.flatMap { String(validatingUTF8: $0) } ?? ""
                }
                throw Failure(detail.isEmpty ? "组装器返回错误（\(status)）" : detail)
            }
            guard DevicePreparedResources.looksComplete(in: destination) else {
                throw Failure("组装结束，但生成目录没有通过本机检查。")
            }
        }.value
    }
}
#endif
