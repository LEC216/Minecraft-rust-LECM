import Foundation
import XCTest
@testable import LECMCore

final class DownloadAndProfileTests: XCTestCase {
    func testOfficialHostsAndFileIntegrity() throws {
        XCTAssertTrue(OfficialResourceDownloader.isOfficial(
            URL(string: "https://piston-data.mojang.com/a")!
        ))
        for source in ["http://piston-data.mojang.com/a", "https://piston-data.mojang.com.example.org/a",
                       "https://piston-data.mojang.com:444/a", "file:///tmp/a"] {
            XCTAssertFalse(OfficialResourceDownloader.isOfficial(URL(string: source)!))
        }
        XCTAssertFalse(OfficialResourceDownloader.isDigest(String(repeating: "a", count: 39) + "/"))
        let file = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: file) }
        try Data("abc".utf8).write(to: file)
        let checksum = "a9993e364706816aba3e25717850c26c9cd0d89d"
        XCTAssertTrue(try OfficialResourceDownloader.matches(file, sha1: checksum, size: 3, limit: 16))
        XCTAssertFalse(try OfficialResourceDownloader.matches(file, sha1: checksum, size: 4, limit: 16))
        try Data("abd".utf8).write(to: file)
        XCTAssertFalse(try OfficialResourceDownloader.matches(file, sha1: checksum, size: 3, limit: 16))
    }

    func testMirrorRoutesAndRestrictedRedirects() throws {
        let metadata = try XCTUnwrap(URL(string: "https://piston-meta.mojang.com/v1/packages/test/26.3.json"))
        let asset = try XCTUnwrap(URL(string: "https://resources.download.minecraft.net/ab/abcdef"))
        XCTAssertEqual(OfficialResourceDownloader.domesticMirror(for: metadata)?.absoluteString,
                       "https://bmclapi2.bangbang93.com/v1/packages/test/26.3.json")
        XCTAssertEqual(OfficialResourceDownloader.domesticMirror(for: asset)?.absoluteString,
                       "https://bmclapi2.bangbang93.com/assets/ab/abcdef")
        let node = try XCTUnwrap(URL(string: "https://bmclapi18.sakura.sld.tw:443/download/test"))
        XCTAssertTrue(OfficialResourceDownloader.isAllowed(node, mirrored: true))
        XCTAssertFalse(OfficialResourceDownloader.isAllowed(node, mirrored: false))
        let untrusted = try XCTUnwrap(URL(string: "https://bmclapi2.bangbang93.com.example.org/a"))
        XCTAssertNil(OfficialResourceDownloader.domesticMirror(for: untrusted))
        XCTAssertFalse(OfficialResourceDownloader.isAllowed(untrusted, mirrored: true))
    }

    func testProfileValidationAndSelectionSurviveSerialization() throws {
        var store = LocalPlayerProfiles()
        XCTAssertThrowsError(try store.add("xy"))
        XCTAssertThrowsError(try store.add("bad/name"))
        let first = try store.add(" Ember_1 ")
        let second = try store.add("Cinder")
        XCTAssertThrowsError(try store.add("ember_1"))
        XCTAssertEqual(store.selected, second)
        store.select(first.id)
        store.select(UUID())
        let restored = try JSONDecoder().decode(LocalPlayerProfiles.self, from: JSONEncoder().encode(store))
        XCTAssertEqual(restored.profiles, [first, second])
        XCTAssertEqual(restored.selected, first)
    }
}
