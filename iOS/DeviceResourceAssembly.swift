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
            // publishes after verification and never replaces a prior directory,
            // so a tree left by an earlier build (incomplete by current rules)
            // is moved aside first and put back if this attempt fails.
            let fm = FileManager.default
            let stale = try DevicePreparedResources.stashIncomplete(in: appSupport)
            do {
                var message = [CChar](repeating: 0, count: 768)
                let status = cache.path.withCString { cachePath in
                    destination.path.withCString { outputPath in
                        message.withUnsafeMutableBufferPointer { buffer in
                            lecm_prepare_probe_run(cachePath, outputPath, nil, nil, buffer.baseAddress, buffer.count)
                        }
                    }
                }
                guard status == 0 else {
                    let detail = message.withUnsafeBufferPointer {
                        $0.baseAddress.flatMap { String(validatingUTF8: $0) } ?? ""
                    }
                    throw Failure(detail.isEmpty ? "组装器返回错误（\(status)）" : detail)
                }
                guard DevicePreparedResources.looksComplete(in: destination) else {
                    throw Failure("组装结束，但生成目录没有通过本机检查。")
                }
            } catch {
                if let stale {
                    if fm.fileExists(atPath: destination.path) {
                        try? fm.removeItem(at: destination)
                    }
                    try? fm.moveItem(at: stale, to: destination)
                }
                throw error
            }
            if let stale { try? fm.removeItem(at: stale) }
        }.value
    }
}
#endif
