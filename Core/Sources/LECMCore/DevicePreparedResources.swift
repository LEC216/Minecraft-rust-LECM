import Foundation

/// Recognizes only private output produced by the pinned on-device assembler.
/// This is not the manual-import path or an engine compatibility check.
public enum DevicePreparedResources {
    public static func destination(in appSupport: URL) -> URL {
        ["LECM", "Prepared", "nclr-45d94ce9", ResourceProbe.targetVersion].reduce(appSupport) {
            $0.appendingPathComponent($1, isDirectory: true)
        }
    }

    public static func looksComplete(in root: URL) -> Bool {
        let assets = root.appendingPathComponent("assets", isDirectory: true)
        guard directory(root),
              let manifest = metadata("horizon-resources.json", in: root, as: Manifest.self),
              manifest.schema == 7, manifest.minecraft == ResourceProbe.targetVersion,
              manifest.data_version == 5023,
              let receipt = metadata("horizon-prepare.json", in: root, as: Receipt.self),
              receipt.output_version == 4,
              directory(assets),
              regularSize(assets.appendingPathComponent("minecraft/sounds.json")) != nil,
              directory(assets.appendingPathComponent("minecraft/sounds", isDirectory: true))
        else { return false }
        return ["facts.json", "model-states.json", "gameplay-facts.json"].allSatisfy {
            regularSize(root.appendingPathComponent($0)) != nil
        }
    }

    /// Moves a leftover prepared tree out of the way so the device assembler
    /// can publish a fresh one. The assembler never overwrites an existing
    /// destination, so a directory left by an earlier build (incomplete under
    /// the current rules, e.g. without audio resources) would otherwise make
    /// every retry fail with "destination already exists". Returns the moved
    /// location, or nil when nothing was there.
    public static func stashIncomplete(
        in appSupport: URL,
        fileManager: FileManager = .default
    ) throws -> URL? {
        let root = destination(in: appSupport)
        let isSymlink = (try? fileManager.destinationOfSymbolicLink(atPath: root.path)) != nil
        guard fileManager.fileExists(atPath: root.path) || isSymlink else { return nil }
        let stash = root.deletingLastPathComponent().appendingPathComponent(
            "\(root.lastPathComponent).incomplete-\(UUID().uuidString.prefix(8))",
            isDirectory: true
        )
        try fileManager.moveItem(at: root, to: stash)
        return stash
    }

    public enum LaunchInputError: Error, Equatable {
        case incompletePrivateResources
        case missingBlockTags
    }

    /// Resolve the on-device output made by 0.0.8 without copying or downloading
    /// it again. This is only a path/structure check; Horizon still parses
    /// the tables. Call before entering the engine, not during its event loop.
    public static func launchDirectories(in appSupport: URL) throws -> LaunchDirectories {
        guard appSupport.isFileURL else { throw LaunchDirectories.SetupError.nonFileURL }
        let resources = destination(in: appSupport)
        guard looksComplete(in: resources) else {
            throw LaunchInputError.incompletePrivateResources
        }
        guard regularSize(resources.appendingPathComponent("block-tags.json")) != nil else {
            throw LaunchInputError.missingBlockTags
        }
        return try LaunchDirectories.prepare(resources: resources, appSupport: appSupport)
    }

    private struct Manifest: Decodable {
        let schema: Int
        let minecraft: String
        let data_version: Int
    }

    private struct Receipt: Decodable { let output_version: Int }

    private static func metadata<T: Decodable>(_ name: String, in root: URL, as type: T.Type) -> T? {
        let file = root.appendingPathComponent(name)
        guard let size = regularSize(file), size <= 65_536,
              let handle = try? FileHandle(forReadingFrom: file)
        else { return nil }
        defer { try? handle.close() }
        guard let bytes = try? handle.read(upToCount: 65_537), bytes.count <= 65_536 else { return nil }
        return try? JSONDecoder().decode(type, from: bytes)
    }

    private static func regularSize(_ url: URL) -> Int? {
        guard let values = try? url.resourceValues(forKeys: [.isRegularFileKey, .isSymbolicLinkKey, .fileSizeKey]),
              values.isRegularFile == true, values.isSymbolicLink == false,
              let size = values.fileSize, size > 0
        else { return nil }
        return size
    }

    private static func directory(_ url: URL) -> Bool {
        guard let values = try? url.resourceValues(forKeys: [.isDirectoryKey, .isSymbolicLinkKey])
        else { return false }
        return values.isDirectory == true && values.isSymbolicLink == false
    }
}
