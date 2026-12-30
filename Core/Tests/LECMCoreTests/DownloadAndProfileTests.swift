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

extension DownloadAndProfileTests {
    private typealias Downloader = OfficialResourceDownloader

    func testInboxRejectsInvalidResponsesAndRecoversOfficialFallback() async throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let directory = root.appendingPathComponent(".incoming")
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let source = URL(string: "https://piston-data.mojang.com/test")!
        let mirror = try XCTUnwrap(Downloader.domesticMirror(for: source))
        let file = root.appendingPathComponent("temp")
        try Data("abc".utf8).write(to: file)
        func stage(_ end: URL, status: Int = 200, limit: Int64 = 3) throws -> URL {
            let response = HTTPURLResponse(url: end, statusCode: status, httpVersion: nil, headerFields: nil)
            return try Downloader.stage(file, response: response, source: source, directory: directory, limit: limit)
        }
        XCTAssertThrowsError(try stage(mirror))
        XCTAssertThrowsError(try stage(URL(string: "http://piston-data.mojang.com/test")!))
        XCTAssertThrowsError(try stage(URL(string: "https://example.org/")!))
        XCTAssertThrowsError(try stage(source, status: 403))
        XCTAssertThrowsError(try stage(source, limit: 2))
        let saved = try stage(source)
        XCTAssertFalse(FileManager.default.fileExists(atPath: file.path))
        XCTAssertNotEqual(saved, Downloader.inboxFile(for: mirror, in: directory))
        let queue = Downloader.Transfers()
        try await queue.connect(root, configuration: .ephemeral)
        let retryMirror = await queue.preferMirror(for: source, defaultValue: true)
        XCTAssertFalse(retryMirror)
        for _ in 0..<2 {
            let recovered = try await queue.fetch(source, limit: 3)
            XCTAssertEqual(recovered.path, saved.path)
            queue.stop()
        }
    }

    func testPinnedMetadataAndCancelledCacheReuse() async throws {
        let file = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: file) }
        try Data("abc".utf8).write(to: file)
        let checksum = "a9993e364706816aba3e25717850c26c9cd0d89d"
        let pin = "ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad"
        XCTAssertFalse(try Downloader.verifiedInput(file, checksum: checksum, size: nil,
                                                    maximum: 3, sha256: "wrong"))
        let source = URL(string: "https://piston-meta.mojang.com/test")!
        let attempt = Task {
            withUnsafeCurrentTask { $0?.cancel() }
            try await Downloader().save(source, checksum: checksum, size: nil,
                                        maximum: 3, at: file, sha256: pin)
        }
        do {
            try await attempt.value
            XCTFail("Expected cancellation")
        } catch is CancellationError {}
        try await Downloader().save(source, checksum: checksum, size: nil,
                                    maximum: 3, at: file, sha256: pin)
        XCTAssertEqual(try Data(contentsOf: file), Data("abc".utf8))
    }
}
