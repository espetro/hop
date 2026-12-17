import XCTest
@testable import HopCore

final class CycleTemplateTests: XCTestCase {
    func testParseReadsWorkRestAndRounds() {
        let cycle = CycleTemplate.parse("25/5x4")
        XCTAssertEqual(cycle, CycleTemplate(work: 25, rest: 5, rounds: 4))
    }

    func testParseRejectsWhatIsNotACycle() {
        XCTAssertNil(CycleTemplate.parse("25x4"))
        XCTAssertNil(CycleTemplate.parse("25/5"))
        XCTAssertNil(CycleTemplate.parse("a/bx2"))
    }

    func testParseListDropsTheBrokenChunkAndKeepsTheRest() {
        let list = CycleTemplate.parseList("25/5x4,broken,52/17x3")
        XCTAssertEqual(list, [CycleTemplate(work: 25, rest: 5, rounds: 4),
                              CycleTemplate(work: 52, rest: 17, rounds: 3)])
    }

    func testStorageTextRoundTrips() {
        let list = [CycleTemplate(work: 25, rest: 5, rounds: 4),
                    CycleTemplate(work: 90, rest: 15, rounds: 2)]
        XCTAssertEqual(CycleTemplate.storageText(list), "25/5x4,90/15x2")
        XCTAssertEqual(CycleTemplate.parseList(CycleTemplate.storageText(list)), list)
    }

    func testInitClampsIntoTheRanges() {
        let cycle = CycleTemplate(work: 0, rest: 900, rounds: 99)
        XCTAssertEqual(cycle.work, 1)
        XCTAssertEqual(cycle.rest, 60)
        XCTAssertEqual(cycle.rounds, 12)
    }

    func testTextIsThePanelForm() {
        XCTAssertEqual(CycleTemplate(work: 25, rest: 5, rounds: 4).text, "25/5×4")
    }

    func testSortedPutsTheShortestWorkFirst() {
        let list = [CycleTemplate(work: 90, rest: 15, rounds: 2),
                    CycleTemplate(work: 25, rest: 5, rounds: 4)]
        XCTAssertEqual(CycleTemplate.sorted(list).map(\.work), [25, 90])
    }
}
