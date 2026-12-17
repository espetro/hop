import AppKit
import HopCore
import SwiftUI
import XCTest
@testable import Hop

/// The panel's cycle editor: the numbers of a cycle are written the way a time
/// is written — a dragged figure, typed digits, the field being written lit
/// yellow. The rules are tested in `CycleEditorTests` (HopCore); these tests
/// check that the panel draws them.
@MainActor
final class TimerCycleEditorUITests: XCTestCase {
    private static var retainedFixtures: [AnyObject] = []

    func testOnlyTheFieldBeingWrittenIsLit() throws {
        // nothing selected: no field wears the editing colour
        var plain = CycleEditor(template: CycleTemplate(work: 25, rest: 5, rounds: 4))
        plain.clearSelection()
        let unlit = try saturatedPixels(in: render(plain))

        for selected in CycleEditor.Field.allCases {
            var editor = CycleEditor(template: CycleTemplate(work: 25, rest: 5, rounds: 4))
            editor.select(selected)
            let lit = try saturatedPixels(in: render(editor))
            XCTAssertGreaterThan(lit, unlit,
                                 "The field being written must be lit (\(selected))")
        }
    }

    func testTheEditorShowsTheNumbersOfTheCycle() throws {
        var editor = CycleEditor(template: CycleTemplate(work: 25, rest: 5, rounds: 4))
        editor.select(.work)
        let renderer = ImageRenderer(content: CycleTemplateEditor(
            editor: .constant(editor),
            workLabel: "work", restLabel: "rest", roundsLabel: "rounds",
            onChange: { _ in }
        ).frame(width: 200, height: 40))
        renderer.scale = 1
        let image = try XCTUnwrap(renderer.nsImage)
        let bitmap = try XCTUnwrap(NSBitmapImageRep(data: XCTUnwrap(image.tiffRepresentation)))
        XCTAssertGreaterThan(bitmap.pixelsWide, 0)

        // the editor shows the numbers it holds: a different cycle draws a
        // different row
        var other = CycleEditor(template: CycleTemplate(work: 25, rest: 5, rounds: 4))
        other.select(.work)
        other.typeDigit(1)
        other.typeDigit(2)
        let changed = try render(other)
        XCTAssertNotEqual(bitmap.tiffRepresentation, changed.tiffRepresentation,
                          "The row must show the numbers the editor holds")
    }

    private func render(_ editor: CycleEditor) throws -> NSBitmapImageRep {
        let renderer = ImageRenderer(content: CycleTemplateEditor(
            editor: .constant(editor),
            workLabel: "work", restLabel: "rest", roundsLabel: "rounds",
            onChange: { _ in }
        ).frame(width: 200, height: 40))
        renderer.scale = 1
        let image = try XCTUnwrap(renderer.nsImage)
        return try XCTUnwrap(NSBitmapImageRep(data: XCTUnwrap(image.tiffRepresentation)))
    }

    /// The pixels that carry a colour: the editing accent is yellow, the rest
    /// of the row is grey.
    private func saturatedPixels(in bitmap: NSBitmapImageRep) throws -> Int {
        var count = 0
        for y in 0..<bitmap.pixelsHigh {
            for x in 0..<bitmap.pixelsWide {
                guard let colour = bitmap.colorAt(x: x, y: y)?.usingColorSpace(.sRGB) else { continue }
                let highest = max(colour.redComponent, colour.greenComponent, colour.blueComponent)
                let lowest = min(colour.redComponent, colour.greenComponent, colour.blueComponent)
                if highest - lowest > 0.25 { count += 1 }
            }
        }
        return count
    }
}
