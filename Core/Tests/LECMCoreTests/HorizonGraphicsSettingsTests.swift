import Foundation
import XCTest
@testable import LECMCore

final class HorizonGraphicsSettingsTests: XCTestCase {
    private func withGame(_ verify: (URL, HorizonGraphicsSettingsStore) throws -> Void) throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        defer { try? FileManager.default.removeItem(at: root) }
        let game = LaunchDirectories.gameDataDirectory(in: root)
        XCTAssertEqual(Array(game.pathComponents.suffix(2)), ["LECM", "Game"])
        try verify(game, HorizonGraphicsSettingsStore(gameDirectory: game))
    }

    func testBatteryLimitIsIndependentOfFramePickerAndSurvivesRestart() throws {
        try withGame { game, store in
            try store.set(.maxFps, to: "120")
            let options = game.appendingPathComponent("options.txt")
            let original = try Data(contentsOf: options)
            let before = try store.load()
            XCTAssertEqual(before[.maxFps], "120")
            XCTAssertEqual(before.worldFrameCap, 60)

            try store.set(.batteryMode, to: "false")
            let reopened = HorizonGraphicsSettingsStore(gameDirectory: game)
            let after = try reopened.load()
            XCTAssertEqual(after.worldFrameCap, 120)
            XCTAssertEqual(after[.resolutionScale], "75")
            XCTAssertEqual(try Data(contentsOf: options), original)

            try reopened.set(.batteryMode, to: "true")
            XCTAssertEqual(try store.load().worldFrameCap, 60)
            try store.set(.maxFps, to: "40")
            XCTAssertEqual(try store.load().worldFrameCap, 40)
        }
    }

    func testBatteryTogglePreservesOtherGraphicsBytes() throws {
        try withGame { game, store in
            try FileManager.default.createDirectory(at: game, withIntermediateDirectories: true)
            let url = game.appendingPathComponent("horizon-graphics.txt")
            let text = "batteryMode:true\r\nresolutionScale:85\r\npickedShaderPack:night.zip\r\n"
            try Data(text.utf8).write(to: url)
            try store.set(.batteryMode, to: "false")
            XCTAssertEqual(try Data(contentsOf: url), Data(text.replacingOccurrences(of: "true", with: "false").utf8))
            XCTAssertEqual(try store.load()[.batteryMode], "false")
        }
    }

    func testFirstEditPreservesOtherPinnedIOSDefaultsAndDoesNotCreateSiblingFile() throws {
        try withGame { game, store in
            let options = game.appendingPathComponent("options.txt")
            let graphics = game.appendingPathComponent("horizon-graphics.txt")
            let before = try store.load()
            XCTAssertEqual(before[.renderDistance], "6")
            XCTAssertEqual(before[.simulationDistance], "6")
            XCTAssertEqual(before[.maxFps], "60")
            XCTAssertEqual(before[.renderClouds], "false")
            XCTAssertEqual(before[.resolutionScale], "75")
            XCTAssertEqual(before[.batteryMode], "true")
            XCTAssertFalse(FileManager.default.fileExists(atPath: game.path))

            try store.set(.renderDistance, to: "10")
            XCTAssertEqual(try String(contentsOf: options, encoding: .utf8),
                           "version:5023\nrenderDistance:10\nsimulationDistance:6\nmaxFps:60\nrenderClouds:\"false\"\n")
            XCTAssertFalse(FileManager.default.fileExists(atPath: graphics.path))

            try store.set(.resolutionScale, to: "85")
            XCTAssertEqual(try String(contentsOf: graphics, encoding: .utf8), "resolutionScale:85\nbatteryMode:true\n")
            let after = try store.load()
            XCTAssertEqual(after[.renderDistance], "10")
            XCTAssertEqual(after[.resolutionScale], "85")
            XCTAssertEqual(after[.batteryMode], "true")
        }
    }

    func testEditsOnlySelectedKeyPreservingOtherBytesAndOptions() throws {
        try withGame { game, store in
            try FileManager.default.createDirectory(at: game, withIntermediateDirectories: true)
            let options = game.appendingPathComponent("options.txt")
            let graphics = game.appendingPathComponent("horizon-graphics.txt")
            let optionsText = "version:5023\r\nrenderClouds:true\r\nkey_key.jump:key.keyboard.j\nfuture:雪:山\r\nrenderClouds:\"fast\"\r\nlang:zh_cn"
            let graphicsText = "# 持久设置\r resolutionScale :70\r\nunknown:100\nbatteryMode:false\n"
            try Data(optionsText.utf8).write(to: options)
            try Data(graphicsText.utf8).write(to: graphics)
            XCTAssertEqual(try store.load()[.renderClouds], "fast")
            XCTAssertEqual(try store.load()[.resolutionScale], "70")

            try store.set(.renderClouds, to: "false")
            XCTAssertEqual(try Data(contentsOf: options),
                           Data(optionsText.replacingOccurrences(of: "renderClouds:\"fast\"", with: "renderClouds:\"false\"").utf8))
            XCTAssertEqual(try Data(contentsOf: graphics), Data(graphicsText.utf8))

            try store.set(.resolutionScale, to: "100")
            XCTAssertEqual(try Data(contentsOf: graphics),
                           Data(graphicsText.replacingOccurrences(of: "resolutionScale :70", with: "resolutionScale :100").utf8))
            XCTAssertEqual(try store.load()[.batteryMode], "false")
        }
    }

    func testChunkDistancesPersistIndependentlyAcrossReloads() throws {
        try withGame { game, store in
            try store.set(.maxFps, to: "120")
            try store.set(.renderDistance, to: "16")
            try store.set(.simulationDistance, to: "8")

            let reopened = HorizonGraphicsSettingsStore(gameDirectory: game)
            let settings = try reopened.load()
            XCTAssertEqual(settings[.renderDistance], "16")
            XCTAssertEqual(settings[.simulationDistance], "8")
            XCTAssertEqual(settings[.maxFps], "120")
            XCTAssertEqual(try String(contentsOf: game.appendingPathComponent("options.txt"), encoding: .utf8),
                           "version:5023\nrenderDistance:16\nsimulationDistance:8\nmaxFps:120\nrenderClouds:\"false\"\n")
            XCTAssertFalse(FileManager.default.fileExists(atPath: game.appendingPathComponent("horizon-graphics.txt").path))
        }
    }

    func testRejectsInvalidInputAndUnreadableUTF8WithoutRewriting() throws {
        try withGame { game, store in
            XCTAssertThrowsError(try store.set(.renderDistance, to: "129"))
            XCTAssertThrowsError(try store.set(.renderClouds, to: "true\nunknown:1"))
            try FileManager.default.createDirectory(at: game, withIntermediateDirectories: true)
            let url = game.appendingPathComponent("horizon-graphics.txt")
            let malformed = Data([0xff, 10])
            try malformed.write(to: url)
            XCTAssertThrowsError(try store.set(.animatedTextures, to: "false"))
            XCTAssertEqual(try Data(contentsOf: url), malformed)
        }
    }
}
