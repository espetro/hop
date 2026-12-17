import XCTest
@testable import HopCore

final class CycleEditorTests: XCTestCase {
    private func editor() -> CycleEditor {
        CycleEditor(template: CycleTemplate(work: 25, rest: 5, rounds: 4))
    }

    func testTypedDigitsSlideInFromTheRight() {
        var editor = editor()
        editor.select(.work)
        editor.typeDigit(1)
        editor.typeDigit(2)
        editor.typeDigit(5)
        XCTAssertEqual(editor.value(of: .work), 125)
    }

    func testBackspaceDropsTheLastDigit() {
        var editor = editor()
        editor.select(.rest)
        editor.typeDigit(1)
        editor.typeDigit(7)
        XCTAssertEqual(editor.value(of: .rest), 17)
        editor.backspace()
        XCTAssertEqual(editor.value(of: .rest), 1)
    }

    func testTheTypedBufferKeepsTheZeroTheRangeClampsAway() {
        var editor = editor()
        editor.select(.work)
        editor.typeDigit(0)
        // work starts at one minute, so the zero shows as one
        XCTAssertEqual(editor.value(of: .work), 1)
        editor.typeDigit(2)
        // the zero is still behind the two: the field reads two, not twelve
        XCTAssertEqual(editor.value(of: .work), 2)
    }

    func testTypedValueIsClampedIntoTheRange() {
        var editor = editor()
        editor.select(.rounds)
        editor.typeDigit(9)
        editor.typeDigit(9)
        XCTAssertEqual(editor.value(of: .rounds), 12)
    }

    func testDragStepsInsideTheRange() {
        var editor = editor()
        editor.step(.rest, by: 2)
        XCTAssertEqual(editor.value(of: .rest), 7)
        editor.step(.rest, by: -100)
        XCTAssertEqual(editor.value(of: .rest), 0)
        editor.step(.work, by: 1000)
        XCTAssertEqual(editor.value(of: .work), 180)
    }

    func testDragAfterTypingStartsFromTheTypedValue() {
        var editor = editor()
        editor.select(.rest)
        editor.typeDigit(3)
        editor.step(.rest, by: 1)
        XCTAssertEqual(editor.value(of: .rest), 4)
    }

    func testTheOtherFieldsKeepTheirValues() {
        var editor = editor()
        editor.select(.work)
        editor.typeDigit(3)
        XCTAssertEqual(editor.value(of: .rest), 5)
        XCTAssertEqual(editor.value(of: .rounds), 4)
    }

    func testTheTemplateFollowsTheEdits() {
        var editor = editor()
        editor.select(.rounds)
        editor.typeDigit(2)
        XCTAssertEqual(editor.template.rounds, 2)
        XCTAssertEqual(editor.template.work, 25)
    }

    func testTypingWithoutASelectedFieldDoesNothing() {
        var editor = editor()
        editor.typeDigit(9)
        XCTAssertEqual(editor.template, CycleTemplate(work: 25, rest: 5, rounds: 4))
        XCTAssertFalse(editor.isEditing)
    }

    func testEachFieldKeepsItsOwnValue() {
        var editor = editor()
        editor.select(.rest)
        editor.typeDigit(7)
        editor.select(.work)
        editor.typeDigit(3)
        editor.select(.rest)
        editor.typeDigit(3)
        // selecting a field again starts its digits over
        XCTAssertEqual(editor.value(of: .rest), 3)
        XCTAssertEqual(editor.value(of: .work), 3)
    }
}
