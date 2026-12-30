import Foundation
import XCTest
@testable import LECMCore

final class HorizonTouchSensitivityTests: XCTestCase {
    private func withTouchFile(
        _ verify: (URL, HorizonTouchSensitivityStore) throws -> Void
    ) throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        defer { try? FileManager.default.removeItem(at: root) }
        let game = LaunchDirectories.gameDataDirectory(in: root)
        let url = game.appendingPathComponent("horizon-touch.json")
        try verify(url, HorizonTouchSensitivityStore(gameDirectory: game))
    }

    func testSliderMaximumPersistsForAllAxesWithoutChangingBindings() throws {
        try withTouchFile { url, store in
            typealias Store = HorizonTouchSensitivityStore
            let game = url.deletingLastPathComponent()
            try FileManager.default.createDirectory(at: game, withIntermediateDirectories: true)
            let bindings = #""custom_buttons":[{"key":"key.keyboard.e","label":"背包"}]"#
            try Data("{\(bindings), \"sensitivity\": 1.25}".utf8).write(to: url)

            let maximum = Store.range.lowerBound + 58 * 0.05
            XCTAssertEqual(maximum, Store.range.upperBound.nextUp)
            for axis in Store.Axis.allCases {
                try store.set(axis, to: maximum)
            }
            let reloaded = try Store(gameDirectory: game).load()
            for axis in Store.Axis.allCases {
                XCTAssertEqual(reloaded[axis], 3)
            }
            let saved = try String(contentsOf: url, encoding: .utf8)
            XCTAssertTrue(saved.contains(bindings))
            XCTAssertFalse(saved.contains(String(maximum)))
            XCTAssertThrowsError(try store.set(.overall, to: maximum.nextUp))
            XCTAssertThrowsError(try store.set(.overall, to: .nan))
            XCTAssertEqual(try Data(contentsOf: url), Data(saved.utf8))
        }
    }

    func testMissingFileAndKeysUseUnitDefaults() throws {
        try withTouchFile { url, store in
            let missing = try store.load()
            XCTAssertEqual(missing[.overall], 1)
            XCTAssertEqual(missing[.horizontal], 1)
            XCTAssertEqual(missing[.vertical], 1)
            XCTAssertFalse(FileManager.default.fileExists(atPath: url.path))
            try store.set(.vertical, to: 1.8)
            XCTAssertEqual(try String(contentsOf: url, encoding: .utf8), #"{"sensitivity_vertical": 1.8}"#)
            XCTAssertEqual(try store.load()[.vertical], 1.8)
            XCTAssertEqual(try store.load()[.horizontal], 1)
        }
    }

    func testChangesPreserveUnrelatedLayoutsAndIndependentAxes() throws {
        try withTouchFile { url, store in
            try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
            let source = #"""
            {
              "layouts": [[{"center": [0.9, 0.32], "label": "\"}\",\"sensitivity\":"}]],
              "custom_buttons": [{"key": "key.keyboard.e", "label": "背包"}],
              "sensitivity": 1.25, "sensitivity_horizontal": 0.8,
              "future": {"sensitivity": 2.0}
            }
            """#
            try Data(source.utf8).write(to: url)
            try store.set(.horizontal, to: 1.9)
            let amended = source.replacingOccurrences(of: "\"sensitivity_horizontal\": 0.8", with: "\"sensitivity_horizontal\": 1.9")
            XCTAssertEqual(try Data(contentsOf: url), Data(amended.utf8))
            try store.set(.vertical, to: 0.7)
            let appended = amended.replacingOccurrences(of: "\"layouts\"", with: "\"sensitivity_vertical\": 0.7, \"layouts\"")
            XCTAssertEqual(try Data(contentsOf: url), Data(appended.utf8))
            let settings = try store.load()
            XCTAssertEqual(settings[.overall], 1.25)
            XCTAssertEqual(settings[.horizontal], 1.9)
            XCTAssertEqual(settings[.vertical], 0.7)
        }
    }

    func testInvalidJSONIsNotOverwrittenAndExistingValuesClampLikeHorizon() throws {
        try withTouchFile { url, store in
            try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
            let invalid = Data("{oops".utf8)
            try invalid.write(to: url)
            XCTAssertThrowsError(try store.set(.vertical, to: 2))
            XCTAssertEqual(try Data(contentsOf: url), invalid)

            let original = Data(#"{"sensitivity": 9, "sensitivity_vertical": 0}"#.utf8)
            try original.write(to: url)
            XCTAssertEqual(try store.load()[.overall], 3)
            XCTAssertEqual(try store.load()[.vertical], 0.1)
            XCTAssertThrowsError(try store.set(.vertical, to: .infinity))
            XCTAssertEqual(try Data(contentsOf: url), original)
        }
    }
}
