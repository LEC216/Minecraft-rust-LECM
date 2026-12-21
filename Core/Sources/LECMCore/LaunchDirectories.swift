import Foundation

/// An engine launch uses a prepared, read-only resource root and a separate
/// app-owned writable root. This object does not hold security-scoped access.
public struct LaunchDirectories: Equatable {
    public let resources: URL
    public let gameData: URL

    public enum SetupError: Error, Equatable {
        case nonFileURL
        case unreadableManifest
        case overlappingDirectories
        case gameDataNotWritable
    }

    /// Shared writable Horizon location, even before resources are prepared.
    public static func gameDataDirectory(in appSupport: URL) -> URL {
        appSupport.appendingPathComponent("LECM/Game", isDirectory: true)
    }

    /// The caller must retain access to resources for as long as the engine
    /// needs them; this method does not copy the files or validate their contents.
    public static func prepare(
        resources: URL,
        appSupport: URL,
        fileManager: FileManager = .default
    ) throws -> LaunchDirectories {
        guard resources.isFileURL, appSupport.isFileURL else { throw SetupError.nonFileURL }
        let resourceRoot = canonical(resources)
        guard ResourceProbe.inspect(resourceRoot) == .manifestFound else {
            throw SetupError.unreadableManifest
        }

        let supportRoot = canonical(appSupport)
        let candidate = gameDataDirectory(in: supportRoot)
        let writeRoot = canonical(candidate)
        guard
            isInside(writeRoot, supportRoot),
            !isInside(writeRoot, resourceRoot), !isInside(resourceRoot, writeRoot)
        else { throw SetupError.overlappingDirectories }

        try fileManager.createDirectory(at: writeRoot, withIntermediateDirectories: true)
        let attributes = try writeRoot.resourceValues(forKeys: [.isDirectoryKey])
        guard attributes.isDirectory == true, fileManager.isWritableFile(atPath: writeRoot.path) else {
            throw SetupError.gameDataNotWritable
        }
        return Self(resources: resourceRoot, gameData: writeRoot)
    }

    private static func canonical(_ url: URL) -> URL {
        let resolved = url.standardizedFileURL.resolvingSymlinksInPath()
        // Keep URL identity stable whether the directory already exists or not.
        return URL(fileURLWithPath: resolved.path, isDirectory: true)
    }

    private static func isInside(_ child: URL, _ parent: URL) -> Bool {
        child.pathComponents.starts(with: parent.pathComponents)
    }
}
