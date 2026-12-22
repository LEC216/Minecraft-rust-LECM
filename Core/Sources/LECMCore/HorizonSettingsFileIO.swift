import Foundation
#if canImport(Darwin)
import Darwin
#elseif canImport(Glibc)
import Glibc
#endif

enum HorizonSettingsFileIO {
    private static let maxBytes = 2 * 1024 * 1024

    enum Failure: Error {
        case unreadable, invalidUTF8, tooLarge
    }

    static func read(name: String, in directory: URL) throws -> Data? {
        let url = directory.appendingPathComponent(name)
        let handle: FileHandle
        do {
            let values = try url.resourceValues(forKeys: [.isRegularFileKey, .isSymbolicLinkKey])
            guard values.isRegularFile == true, values.isSymbolicLink != true else {
                throw Failure.unreadable
            }
            handle = try FileHandle(forReadingFrom: url)
        } catch let error as NSError where
            (error.domain == NSCocoaErrorDomain
                && [NSFileNoSuchFileError, NSFileReadNoSuchFileError].contains(error.code))
                || (error.domain == NSPOSIXErrorDomain && error.code == Int(ENOENT)) {
            return nil
        }
        defer { try? handle.close() }
        var data = Data()
        while data.count <= maxBytes {
            let remaining = maxBytes + 1 - data.count
            guard let next = try handle.read(upToCount: min(64 * 1024, remaining)),
                  !next.isEmpty else { break }
            data.append(next)
        }
        guard data.count <= maxBytes else { throw Failure.tooLarge }
        guard String(data: data, encoding: .utf8) != nil else { throw Failure.invalidUTF8 }
        return data
    }

    static func write(_ data: Data, name: String, in directory: URL) throws {
        guard data.count <= maxBytes else { throw Failure.tooLarge }
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        try data.write(to: directory.appendingPathComponent(name), options: .atomic)
    }
}
