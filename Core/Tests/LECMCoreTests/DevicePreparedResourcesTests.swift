import Foundation
import XCTest
@testable import LECMCore

final class DevicePreparedResourcesTests: XCTestCase {
    func testRecognizesOnlyMatchingCompletePrivateTree() throws {
        let fm = FileManager.default
        let base = fm.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        defer { try? fm.removeItem(at: base) }
        let root = DevicePreparedResources.destination(in: base)
        let assets = root.appendingPathComponent("assets", isDirectory: true)
        try fm.createDirectory(at: assets, withIntermediateDirectories: true)
        XCTAssertFalse(DevicePreparedResources.looksComplete(in: root))

        func write(_ name: String, _ contents: String) throws {
            try Data(contents.utf8).write(to: root.appendingPathComponent(name))
        }

        let sounds = assets.appendingPathComponent("minecraft", isDirectory: true)
        try fm.createDirectory(at: sounds.appendingPathComponent("sounds", isDirectory: true), withIntermediateDirectories: true)
        try Data("{\"sounds\":{}}".utf8).write(to: sounds.appendingPathComponent("sounds.json"))
        try write("horizon-resources.json", #"{"schema":7,"minecraft":"26.3","data_version":5023}"#)
        try write("horizon-prepare.json", #"{"output_version":4}"#)
        for name in ["facts.json", "model-states.json", "gameplay-facts.json"] {
            try write(name, #"{"synthetic":true}"#)
        }
        XCTAssertTrue(DevicePreparedResources.looksComplete(in: root))
        try fm.removeItem(at: sounds.appendingPathComponent("sounds.json"))
        XCTAssertFalse(DevicePreparedResources.looksComplete(in: root))
        try Data("{\"sounds\":{}}".utf8).write(to: sounds.appendingPathComponent("sounds.json"))
        XCTAssertTrue(DevicePreparedResources.looksComplete(in: root))
        try write("horizon-prepare.json", #"{"output_version":5}"#)
        XCTAssertFalse(DevicePreparedResources.looksComplete(in: root))
        try write("horizon-prepare.json", #"{"output_version":4}"#)
        let file = root.appendingPathComponent("facts.json")
        try fm.removeItem(at: file)
        try fm.createSymbolicLink(at: file, withDestinationURL: root.appendingPathComponent("model-states.json"))
        XCTAssertFalse(DevicePreparedResources.looksComplete(in: root))
    }

    func testStashesLeftoverIncompleteTreeSoFreshAssemblyCanPublish() throws {
        let fm = FileManager.default
        let base = fm.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        defer { try? fm.removeItem(at: base) }
        let root = DevicePreparedResources.destination(in: base)

        // Nothing there yet: the assembler gets a free destination.
        XCTAssertNil(try DevicePreparedResources.stashIncomplete(in: base))

        // A tree from an earlier build (no audio resources) is left in place.
        try fm.createDirectory(at: root.appendingPathComponent("assets"), withIntermediateDirectories: true)
        let marker = root.appendingPathComponent("facts.json")
        try Data("old".utf8).write(to: marker)
        XCTAssertFalse(DevicePreparedResources.looksComplete(in: root))

        let fresh = root.deletingLastPathComponent()
        let stash = try DevicePreparedResources.stashIncomplete(in: base)
        let moved = try XCTUnwrap(stash)
        XCTAssertEqual(moved.deletingLastPathComponent().path, fresh.path)
        XCTAssertTrue(moved.lastPathComponent.hasPrefix("26.3.incomplete-"))
        XCTAssertFalse(fm.fileExists(atPath: root.path) || (try? fm.destinationOfSymbolicLink(atPath: root.path)) != nil)
        XCTAssertEqual(try Data(contentsOf: moved.appendingPathComponent("facts.json")), Data("old".utf8))

        // A second stash finds nothing, so the assembler sees a clean destination.
        XCTAssertNil(try DevicePreparedResources.stashIncomplete(in: base))
    }

    func testLaunchUsesExistingPreparedRootAndKeepsGameDataSeparate() throws {
        let fm = FileManager.default
        let base = fm.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        defer { try? fm.removeItem(at: base) }
        let root = DevicePreparedResources.destination(in: base)
        let gameData = base.appendingPathComponent("LECM/Game", isDirectory: true)

        XCTAssertThrowsError(try DevicePreparedResources.launchDirectories(in: base)) {
            XCTAssertEqual($0 as? DevicePreparedResources.LaunchInputError, .incompletePrivateResources)
        }
        XCTAssertFalse(fm.fileExists(atPath: gameData.path))

        try fm.createDirectory(at: root.appendingPathComponent("assets"), withIntermediateDirectories: true)
        let sounds = root.appendingPathComponent("assets/minecraft", isDirectory: true)
        try fm.createDirectory(at: sounds.appendingPathComponent("sounds", isDirectory: true), withIntermediateDirectories: true)
        try Data("{\"sounds\":{}}".utf8).write(to: sounds.appendingPathComponent("sounds.json"))
        let manifest = Data(#"{"schema":7,"minecraft":"26.3","data_version":5023}"#.utf8)
        try manifest.write(to: root.appendingPathComponent("horizon-resources.json"))
        try Data(#"{"output_version":4}"#.utf8)
            .write(to: root.appendingPathComponent("horizon-prepare.json"))
        for name in ["facts.json", "model-states.json", "gameplay-facts.json"] {
            try Data("{}".utf8).write(to: root.appendingPathComponent(name))
        }

        XCTAssertThrowsError(try DevicePreparedResources.launchDirectories(in: base)) {
            XCTAssertEqual($0 as? DevicePreparedResources.LaunchInputError, .missingBlockTags)
        }
        XCTAssertFalse(fm.fileExists(atPath: gameData.path))

        let tags = root.appendingPathComponent("block-tags.json")
        try fm.createSymbolicLink(at: tags, withDestinationURL: root.appendingPathComponent("facts.json"))
        XCTAssertThrowsError(try DevicePreparedResources.launchDirectories(in: base)) {
            XCTAssertEqual($0 as? DevicePreparedResources.LaunchInputError, .missingBlockTags)
        }
        try fm.removeItem(at: tags)

        let placeholderTags = Data("{}".utf8)
        try placeholderTags.write(to: tags)
        let paths = try DevicePreparedResources.launchDirectories(in: base)
        XCTAssertEqual(paths.resources.path, root.resolvingSymlinksInPath().path)
        XCTAssertEqual(paths.gameData.path, gameData.resolvingSymlinksInPath().path)
        XCTAssertEqual(try Data(contentsOf: tags), placeholderTags)
        XCTAssertEqual(try Data(contentsOf: root.appendingPathComponent("horizon-resources.json")), manifest)

        let save = paths.gameData.appendingPathComponent("save-placeholder")
        try Data("keep".utf8).write(to: save)
        XCTAssertEqual(try DevicePreparedResources.launchDirectories(in: base), paths)
        XCTAssertEqual(try Data(contentsOf: save), Data("keep".utf8))
    }
}
