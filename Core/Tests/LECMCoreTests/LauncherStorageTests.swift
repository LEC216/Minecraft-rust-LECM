import Foundation
import XCTest
@testable import LECMCore

final class LauncherStorageTests: XCTestCase {
    func testFirstLaunchHasEditableEmptyLists() {
        XCTAssertEqual(LauncherStorage.read(Data(), empty: LocalPlayerProfiles())?.profiles, [])
        XCTAssertEqual(LauncherStorage.read(Data(), empty: [String]()), [])
    }

    func testUnreadableListsMustNotBecomeEditableEmptyLists() {
        for bytes in ["{", "null", "{\"future\":1}"] {
            XCTAssertNil(LauncherStorage.read(Data(bytes.utf8), empty: LocalPlayerProfiles()))
            XCTAssertNil(LauncherStorage.read(Data(bytes.utf8), empty: [String]()))
        }
    }

    func testExistingDataRetainsSelectedProfileAndListOrder() throws {
        var profiles = LocalPlayerProfiles()
        let first = try profiles.add("First")
        try profiles.add("Second")
        profiles.select(first.id)
        let saved = try JSONEncoder().encode(profiles)
        XCTAssertEqual(LauncherStorage.read(saved, empty: LocalPlayerProfiles())?.selected, first)
        let entries = ["B", "A"]
        XCTAssertEqual(LauncherStorage.read(try JSONEncoder().encode(entries), empty: [String]()), entries)
    }
}
