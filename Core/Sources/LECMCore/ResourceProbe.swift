import Foundation

/// A preflight check, not a replacement for the engine's own resource validation.
public enum ResourceProbe {
    public static let targetVersion = "26.3"
    public static let manifestName = "horizon-resources.json"

    public enum State: Equatable {
        case missing
        case invalid
        case manifestFound
    }

    public static func inspect(_ directory: URL) -> State {
        let manifest = directory.appendingPathComponent(manifestName)
        guard let metadata = try? manifest.resourceValues(forKeys: [
            .isRegularFileKey, .isSymbolicLinkKey, .fileSizeKey
        ]) else { return .missing }
        guard metadata.isRegularFile == true, metadata.isSymbolicLink != true,
              let size = metadata.fileSize, (1...4_194_304).contains(size),
              let bytes = try? Data(contentsOf: manifest),
              bytes.count <= 4_194_304,
              let json = try? JSONSerialization.jsonObject(with: bytes),
              let object = json as? [String: Any], !object.isEmpty
        else { return .invalid }
        return .manifestFound
    }
}
