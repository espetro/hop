import XCTest
@testable import HopCore

final class TimerCycleStageTests: XCTestCase {
    private var clock: Date!
    private var engine: TimerEngine!

    override func setUp() {
        super.setUp()
        clock = Date(timeIntervalSinceReferenceDate: 5_000_000)
        engine = TimerEngine(duration: 600, now: { self.clock })
    }

    private func advance(_ s: TimeInterval) { clock = clock.addingTimeInterval(s) }

    func testAnArmedCycleSaysWhatComesAfterTheFirstRound() {
        engine.prepareCycle(work: 1500, rest: 300, rounds: 3)
        XCTAssertEqual(engine.cycle?.isWork, true)
        XCTAssertEqual(engine.cycle?.round, 1)
        XCTAssertEqual(engine.cycle?.rounds, 3)
        XCTAssertEqual(engine.cycle?.next?.isWork, false)
        XCTAssertEqual(engine.cycle?.next?.duration, 300)
    }

    func testARunningPhaseSaysWhatComesNext() {
        engine.startCycle(work: 1500, rest: 300, rounds: 3)
        XCTAssertEqual(engine.cycle?.next?.isWork, false)
        XCTAssertEqual(engine.cycle?.next?.duration, 300)

        advance(1501); engine.tick() // work ends → rest
        XCTAssertEqual(engine.cycle?.isWork, false)
        XCTAssertEqual(engine.cycle?.next?.isWork, true)
        XCTAssertEqual(engine.cycle?.next?.duration, 1500)
    }

    func testTheLastPhaseHasNothingAfterIt() {
        engine.startCycle(work: 1500, rest: 300, rounds: 2)
        advance(1501); engine.tick() // rest
        advance(301); engine.tick() // work 2 — the last phase
        XCTAssertEqual(engine.cycle?.round, 2)
        XCTAssertNil(engine.cycle?.next)
    }

    func testTheStartIsReportedOnce() {
        var starts = 0
        engine.onStart = { starts += 1 }
        engine.start()
        XCTAssertEqual(starts, 1)
        engine.pause()
        engine.resume()
        XCTAssertEqual(starts, 2)
    }

    func testTheStartOfACycleIsReported() {
        var starts = 0
        engine.onStart = { starts += 1 }
        engine.prepareCycle(work: 1500, rest: 300, rounds: 2)
        engine.start()
        XCTAssertEqual(starts, 1)
        advance(1501); engine.tick() // the next phase rolls on by itself
        XCTAssertEqual(starts, 1)
    }

    func testTheBeatIsReportedWhileTheTimerRuns() {
        var beats: [Date] = []
        engine.onBeat = { beats.append($0) }
        engine.start()
        advance(1); engine.tick()
        advance(1); engine.tick()
        XCTAssertEqual(beats.count, 2)
    }

    func testTheBeatIsQuietWhileTheTimerIsIdle() {
        var beats = 0
        engine.onBeat = { _ in beats += 1 }
        engine.tick()
        XCTAssertEqual(beats, 0)
    }
}
