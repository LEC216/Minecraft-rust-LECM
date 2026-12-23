import Foundation
import XCTest
@testable import LECMCore

final class BundledModSeedTests: XCTestCase {
    private func folders() throws -> (URL, URL, URL) {
        let base = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        let bundle = base.appendingPathComponent("bundle")
        let inbox = base.appendingPathComponent("inbox")
        for folder in [bundle, inbox] {
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        }
        for name in BundledModSeed.packageNames {
            try Data(name.utf8).write(to: bundle.appendingPathComponent(name))
        }
        return (base, bundle, inbox)
    }

    func testFreshInstallCopiesFiveComponents() throws {
        let (base, bundle, inbox) = try folders()
        defer { try? FileManager.default.removeItem(at: base) }
        let result = BundledModSeed.seed(bundle: bundle, inbox: inbox, recorded: [])
        XCTAssertEqual(result.recorded, Set(BundledModSeed.packageNames))
        XCTAssertEqual(result.issues, [])
        for name in BundledModSeed.packageNames {
            XCTAssertEqual(try Data(contentsOf: bundle.appendingPathComponent(name)),
                           try Data(contentsOf: inbox.appendingPathComponent(name)))
        }
    }

    func testExistingFileIsUntouchedAndDeletedDefaultStaysDeleted() throws {
        let (base, bundle, inbox) = try folders()
        defer { try? FileManager.default.removeItem(at: base) }
        let name = BundledModSeed.packageNames[0]
        let file = inbox.appendingPathComponent(name)
        let custom = Data("custom".utf8)
        try custom.write(to: file)
        let result = BundledModSeed.seed(bundle: bundle, inbox: inbox, recorded: [])
        XCTAssertEqual(try Data(contentsOf: file), custom)
        try FileManager.default.removeItem(at: file)
        let again = BundledModSeed.seed(bundle: bundle, inbox: inbox, recorded: result.recorded)
        XCTAssertFalse(FileManager.default.fileExists(atPath: file.path))
        XCTAssertEqual(again.recorded, result.recorded)
    }

    func testMissingBundleComponentRetries() throws {
        let (base, bundle, inbox) = try folders()
        defer { try? FileManager.default.removeItem(at: base) }
        let name = BundledModSeed.packageNames[0]
        let source = bundle.appendingPathComponent(name)
        try FileManager.default.removeItem(at: source)
        let first = BundledModSeed.seed(bundle: bundle, inbox: inbox, recorded: [])
        XCTAssertFalse(first.recorded.contains(name))
        XCTAssertEqual(first.issues, [name])
        try Data("valid".utf8).write(to: source)
        let second = BundledModSeed.seed(bundle: bundle, inbox: inbox, recorded: first.recorded)
        XCTAssertTrue(second.recorded.contains(name))
        XCTAssertTrue(second.issues.isEmpty)
    }

    func testUpgradeSeedsOnlyNewGalaxyComponents() throws {
        let (base, bundle, inbox) = try folders()
        defer { try? FileManager.default.removeItem(at: base) }
        let galaxy = Set(["galaxy_physics.hmod", "galaxy_physics_server.hmod"])
        let prior = Set(BundledModSeed.packageNames).subtracting(galaxy)
        let result = BundledModSeed.seed(bundle: bundle, inbox: inbox, recorded: prior)
        XCTAssertEqual(prior.count, 5)
        XCTAssertEqual(result.recorded, Set(BundledModSeed.packageNames))
        XCTAssertTrue(result.issues.isEmpty)
        for name in galaxy {
            XCTAssertTrue(FileManager.default.fileExists(atPath: inbox.appendingPathComponent(name).path))
        }
        for name in prior {
            XCTAssertFalse(FileManager.default.fileExists(atPath: inbox.appendingPathComponent(name).path))
        }
    }

    func testUserPackagesFirst() {
        XCTAssertEqual(BundledModSeed.orderForImport(["lecadmin.hmod", "user.hmod", "a.hmod"]),
                       ["a.hmod", "user.hmod", "lecadmin.hmod"])
    }
}
