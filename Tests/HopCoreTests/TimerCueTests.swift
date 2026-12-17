import XCTest
@testable import HopCore

final class TimerCueTests: XCTestCase {
    func testASilentFinishSilencesTheStart() {
        XCTAssertEqual(TimerCuePolicy.startCue(requested: .soundAndBanner, finish: .silent), .silent)
        XCTAssertEqual(TimerCuePolicy.startCue(requested: .soundOnly, finish: .silent), .silent)
    }

    func testTheStartKeepsItsOwnCueWhenTheFinishIsLoud() {
        XCTAssertEqual(TimerCuePolicy.startCue(requested: .soundOnly, finish: .soundAndBanner), .soundOnly)
        XCTAssertEqual(TimerCuePolicy.startCue(requested: .soundAndBanner, finish: .soundOnly), .soundAndBanner)
    }

    func testASilentStartStaysSilent() {
        XCTAssertEqual(TimerCuePolicy.startCue(requested: .silent, finish: .soundAndBanner), .silent)
    }

    func testTheTickIsOffWhenItIsOff() {
        let moment = Date(timeIntervalSinceReferenceDate: 1_000)
        XCTAssertFalse(TimerTickPolicy.shouldTick(.off, at: moment, lastTick: nil))
    }

    func testTheFirstBeatTicks() {
        let moment = Date(timeIntervalSinceReferenceDate: 1_000)
        XCTAssertTrue(TimerTickPolicy.shouldTick(.minute, at: moment, lastTick: nil))
        XCTAssertTrue(TimerTickPolicy.shouldTick(.second, at: moment, lastTick: nil))
    }

    func testTheMinuteTickWaitsForTheMinute() {
        let last = Date(timeIntervalSinceReferenceDate: 960) // 16:00
        let sameMinute = Date(timeIntervalSinceReferenceDate: 990) // 16:30
        let nextMinute = Date(timeIntervalSinceReferenceDate: 1_020) // 17:00
        XCTAssertFalse(TimerTickPolicy.shouldTick(.minute, at: sameMinute, lastTick: last))
        XCTAssertTrue(TimerTickPolicy.shouldTick(.minute, at: nextMinute, lastTick: last))
    }

    func testTheSecondTickWaitsForTheSecond() {
        let last = Date(timeIntervalSinceReferenceDate: 1_000)
        let sameSecond = Date(timeIntervalSinceReferenceDate: 1_000.4)
        let nextSecond = Date(timeIntervalSinceReferenceDate: 1_001)
        XCTAssertFalse(TimerTickPolicy.shouldTick(.second, at: sameSecond, lastTick: last))
        XCTAssertTrue(TimerTickPolicy.shouldTick(.second, at: nextSecond, lastTick: last))
    }
}
