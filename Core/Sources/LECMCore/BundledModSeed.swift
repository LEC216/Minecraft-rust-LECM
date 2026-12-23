import Foundation

/// Preinstall only the audited components included in this app, without
/// overwriting a user's existing inbox, installed package or settings.
enum BundledModSeed {
    static let packageNames = [
        "AppleSkin-LECM-0.2.1.hmod",
        "lecteleport.hmod", "lecteleport_server.hmod",
        "lecadmin.hmod", "lecadmin_server.hmod",
        "galaxy_physics.hmod", "galaxy_physics_server.hmod"
    ]
    private static let limit = 32 * 1024 * 1024

    struct Result {
        var recorded: Set<String>
        var issues: [String] = []
    }

    static func orderForImport(_ names: [String]) -> [String] {
        let builtin = Set(packageNames)
        // Existing user-selected packages win an ID collision with defaults.
        return names.filter { !builtin.contains($0) }.sorted()
            + names.filter { builtin.contains($0) }.sorted()
    }

    static func seed(bundle: URL, inbox: URL, recorded: Set<String>,
                     fileManager: FileManager = .default) -> Result {
        var result = Result(recorded: recorded)
        for name in packageNames where !result.recorded.contains(name) {
            let source = bundle.appendingPathComponent(name, isDirectory: false)
            let destination = inbox.appendingPathComponent(name, isDirectory: false)
            if let attributes = try? fileManager.attributesOfItem(atPath: destination.path) {
                // A same-name regular user file is intentionally preserved.
                if (attributes[.type] as? FileAttributeType) == .typeRegular {
                    result.recorded.insert(name)
                } else {
                    result.issues.append(name)
                }
                continue
            }
            let stage = inbox.appendingPathComponent(".preinstall-\(UUID().uuidString)")
            do {
                let values = try source.resourceValues(forKeys: [.isRegularFileKey, .isSymbolicLinkKey, .fileSizeKey])
                guard values.isRegularFile == true,
                      values.isSymbolicLink != true,
                      let size = values.fileSize, size > 0, size <= limit else {
                    result.issues.append(name)
                    continue
                }
                // Stage locally, then move without overwriting any existing file.
                defer { try? fileManager.removeItem(at: stage) }
                try fileManager.copyItem(at: source, to: stage)
                try fileManager.moveItem(at: stage, to: destination)
                result.recorded.insert(name)
            } catch {
                // A user file appearing while staging must also win.
                if let attrs = try? fileManager.attributesOfItem(atPath: destination.path),
                   (attrs[.type] as? FileAttributeType) == .typeRegular {
                    result.recorded.insert(name)
                } else {
                    result.issues.append(name)
                }
            }
        }
        return result
    }
}
