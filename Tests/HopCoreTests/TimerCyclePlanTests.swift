import XCTest
@testable import HopCore

final class CyclePlanTests: XCTestCase {
    func testPhasesAlternateWorkAndRest() {
        let phases = CyclePlan.phases(work: 25 * 60, rest: 5 * 60, rounds: 4)
        XCTAssertEqual(phases.map(\.isWork), [true, false, true, false, true, false, true])
        XCTAssertEqual(phases.first?.duration, 25 * 60)
        XCTAssertEqual(phases[1].duration, 5 * 60)
    }

    func testNoRestAfterTheLastRound() {
        let phases = CyclePlan.phases(work: 60, rest: 30, rounds: 1)
        XCTAssertEqual(phases.count, 1)
        XCTAssertTrue(phases[0].isWork)
    }

    func testCycleWithoutRestIsRoundsOfWork() {
        let phases = CyclePlan.phases(work: 60, rest: 0, rounds: 3)
        XCTAssertEqual(phases.map(\.isWork), [true, true, true])
    }

    func testWorkIsNeverShorterThanASecond() {
        let phases = CyclePlan.phases(work: 0, rest: 0, rounds: 1)
        XCTAssertEqual(phases[0].duration, 1)
    }

    func testRoundsBelowOneStillGiveOneRound() {
        XCTAssertEqual(CyclePlan.phases(work: 60, rest: 30, rounds: 0).count, 1)
    }
}
