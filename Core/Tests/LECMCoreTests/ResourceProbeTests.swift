import Foundation
import XCTest
@testable import LECMCore

final class ResourceProbeTests: XCTestCase {
    func testMissingMalformedAndPresentManifest() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: false)
        defer { try? FileManager.default.removeItem(at: root) }
        let manifest = root.appendingPathComponent(ResourceProbe.manifestName)
        XCTAssertEqual(ResourceProbe.inspect(root), .missing)
        for invalid in ["not JSON", "[]", "{}"] {
            try Data(invalid.utf8).write(to: manifest)
            XCTAssertEqual(ResourceProbe.inspect(root), .invalid)
        }
        try Data(#"{"example":"synthetic"}"#.utf8).write(to: manifest)
        XCTAssertEqual(ResourceProbe.inspect(root), .manifestFound)
        try FileManager.default.removeItem(at: manifest)
        try FileManager.default.createSymbolicLink(at: manifest, withDestinationURL: root)
        XCTAssertEqual(ResourceProbe.inspect(root), .invalid)
    }
}
