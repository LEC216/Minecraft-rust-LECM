import XCTest
@testable import LECMCore

final class DisplayLinkSampleTests: XCTestCase {
    func testTargetDoesNotMaskSkippedCallbacks() {
        for (hz, delivered) in [(120, 60), (120, 120), (60, 60), (80, 80)] {
            var sample = DisplayLinkSample()
            for index in 0...delivered {
                let t = Double(index) / Double(delivered)
                sample.record(timestamp: t, targetTimestamp: t + 1 / Double(hz))
            }
            XCTAssertEqual(sample.target, Int32(hz))
            XCTAssertEqual(sample.callbacks, Int32(delivered))
        }
    }

    func testPauseAndInvalidIntervalDoNotShowStaleRates() {
        var sample = DisplayLinkSample()
        sample.record(timestamp: 0, targetTimestamp: 0.01)
        sample.record(timestamp: 1, targetTimestamp: 1.01)
        sample.record(timestamp: 5, targetTimestamp: 5)
        XCTAssertEqual(sample.target, 0)
        XCTAssertEqual(sample.callbacks, 0)
    }
}
