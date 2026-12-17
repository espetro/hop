import Foundation

/// The editing rules for a cycle, in the panel: the same numbers the timer
/// display takes — a dragged figure and typed digits that slide in from the
/// right — so a cycle is written the way a time is written. The rules are here
/// and not in the view, so they can be tested. Tests: `CycleEditorTests`.
public struct CycleEditor: Equatable, Sendable {
    /// The three numbers a cycle is made of.
    public enum Field: String, CaseIterable, Sendable {
        case work
        case rest
        case rounds

        /// What the field may hold.
        public var range: ClosedRange<Int> {
            switch self {
            case .work: return CycleTemplate.workRange
            case .rest: return CycleTemplate.restRange
            case .rounds: return CycleTemplate.roundsRange
            }
        }

        /// How many digits the field shows — the widest number in its range.
        public var maxDigits: Int {
            String(range.upperBound).count
        }
    }

    /// The cycle as it stands.
    public private(set) var template: CycleTemplate
    /// The field the pointer or the keyboard is on. `nil` — nothing selected.
    public private(set) var field: Field?
    /// The digits as they were typed, before the range clamps them. The clamp
    /// belongs to the value, not to the buffer: typing a zero into the work
    /// field shows one (work starts at one) and the next digit still slides
    /// in behind the zero.
    private var typed: Int?

    public init(template: CycleTemplate) {
        self.template = template
    }

    public var isEditing: Bool { field != nil }

    /// Put the pointer or the keyboard on a field. The digits start over: a
    /// number typed into a field is written from scratch.
    public mutating func select(_ field: Field) {
        self.field = field
        typed = nil
    }

    /// Let the field go. The value stays as it was left.
    public mutating func clearSelection() {
        field = nil
        typed = nil
    }

    /// What a field shows.
    public func value(of field: Field) -> Int {
        switch field {
        case .work: return template.work
        case .rest: return template.rest
        case .rounds: return template.rounds
        }
    }

    /// A typed digit slides in from the right: two and five make twenty-five.
    public mutating func typeDigit(_ digit: Int) {
        guard let field, (0...9).contains(digit) else { return }
        let span = Int(pow(10.0, Double(field.maxDigits)))
        let typed = ((typed ?? 0) * 10 + digit) % span
        self.typed = typed
        set(typed, in: field)
    }

    /// Backspace drops the last digit typed. With nothing typed yet it drops
    /// a digit of the number that is already there.
    public mutating func backspace() {
        guard let field else { return }
        let shorter = (typed ?? value(of: field)) / 10
        typed = shorter
        set(shorter, in: field)
    }

    /// A dragged figure: one step per step of the drag, inside the range.
    public mutating func step(_ field: Field, by delta: Int) {
        typed = nil
        set(value(of: field) + delta, in: field)
    }

    private mutating func set(_ value: Int, in field: Field) {
        let clamped = min(field.range.upperBound, max(field.range.lowerBound, value))
        switch field {
        case .work: template = CycleTemplate(work: clamped, rest: template.rest, rounds: template.rounds)
        case .rest: template = CycleTemplate(work: template.work, rest: clamped, rounds: template.rounds)
        case .rounds: template = CycleTemplate(work: template.work, rest: template.rest, rounds: clamped)
        }
    }
}
