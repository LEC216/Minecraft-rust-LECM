import Foundation
import XCTest
@testable import LECMCore

final class LaunchDirectoriesTests: XCTestCase {
    func testSeparatesReadOnlyResourcesFromWritableGameData() throws {
        let fm = FileManager.default
        let root = fm.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try fm.createDirectory(at: root, withIntermediateDirectories: false)
        defer { try? fm.removeItem(at: root) }

        let resources = root.appendingPathComponent("resources")
        let appSupport = root.appendingPathComponent("ApplicationSupport")
        try fm.createDirectory(at: resources, withIntermediateDirectories: false)
        let manifest = resources.appendingPathComponent(ResourceProbe.manifestName)
        try Data(#"{"fixture":true}"#.utf8).write(to: manifest)

        let first = try LaunchDirectories.prepare(resources: resources, appSupport: appSupport)
        let marker = first.gameData.appendingPathComponent("test-save")
        try Data([42]).write(to: marker)
        XCTAssertEqual(try LaunchDirectories.prepare(resources: resources, appSupport: appSupport), first)
        XCTAssertEqual(try Data(contentsOf: marker), Data([42]))
        XCTAssertEqual(try fm.contentsOfDirectory(atPath: resources.path), [ResourceProbe.manifestName])

        XCTAssertThrowsError(try LaunchDirectories.prepare(resources: resources, appSupport: resources)) {
            XCTAssertEqual($0 as? LaunchDirectories.SetupError, .overlappingDirectories)
        }
        XCTAssertThrowsError(try LaunchDirectories.prepare(resources: appSupport, appSupport: root)) {
            XCTAssertEqual($0 as? LaunchDirectories.SetupError, .unreadableManifest)
        }
    }
}
