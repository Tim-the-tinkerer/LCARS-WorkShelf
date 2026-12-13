import Foundation
import XCTest
@testable import LCARSChronometry

final class LiveClockTests: XCTestCase {
    @MainActor
    func testReadoutsShareATickAndReleaseTheTimer() async throws {
        let clock = LiveClock()
        XCTAssertNil(clock.timer)

        var firstReadout: [Date] = []
        var secondReadout: [Date] = []
        let first = clock.addObserver { firstReadout.append($0) }
        let timer = try XCTUnwrap(clock.timer)
        let second = clock.addObserver { secondReadout.append($0) }
        defer {
            clock.removeObserver(first)
            clock.removeObserver(second)
        }

        XCTAssertTrue(clock.timer === timer)
        timer.fire()
        XCTAssertEqual(firstReadout.count, 1)
        XCTAssertEqual(firstReadout, secondReadout)

        clock.removeObserver(first)
        XCTAssertTrue(clock.timer === timer)
        timer.fire()
        XCTAssertEqual(firstReadout.count, 1)
        XCTAssertEqual(secondReadout.count, 2)

        clock.removeObserver(second)
        XCTAssertNil(clock.timer)
        XCTAssertFalse(timer.isValid)
    }

    @MainActor
    func testReadoutCanSubscribeAgainAfterTheLastObserverLeaves() async throws {
        let clock = LiveClock()
        let original = clock.addObserver { _ in }
        let originalTimer = try XCTUnwrap(clock.timer)
        clock.removeObserver(original)

        var received = false
        let reopened = clock.addObserver { _ in received = true }
        defer { clock.removeObserver(reopened) }
        let reopenedTimer = try XCTUnwrap(clock.timer)

        XCTAssertFalse(originalTimer === reopenedTimer)
        originalTimer.fire()
        XCTAssertFalse(received)
        reopenedTimer.fire()
        XCTAssertTrue(received)
    }
}
