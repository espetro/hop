import HopCore
import SwiftUI

/// The panel's cycle editor: one number per field, written the way the timer
/// display is written — a dragged figure, typed digits that slide in from the
/// right, the field being written lit yellow.
///
/// The rules live in `CycleEditor` (HopCore); this is only the panel's window
/// onto them.
struct CycleTemplateEditor: View {
    @Binding var editor: CycleEditor
    let workLabel: String
    let restLabel: String
    let roundsLabel: String
    /// Called after every change, so the panel can write the number away.
    let onChange: (CycleTemplate) -> Void
    /// How many steps the drag has already applied, per field.
    @State private var dragSteps: [CycleEditor.Field: Int] = [:]

    var body: some View {
        HStack(spacing: 6) {
            field(.work, workLabel)
            Text("/")
                .font(Theme.font(.callout))
                .foregroundStyle(Theme.textTertiary)
            field(.rest, restLabel)
            Text("×")
                .font(Theme.font(.callout))
                .foregroundStyle(Theme.textTertiary)
            field(.rounds, roundsLabel)
            Spacer(minLength: 0)
        }
    }

    private func field(_ field: CycleEditor.Field, _ label: String) -> some View {
        let selected = editor.field == field
        return VStack(spacing: 1) {
            Text(String(editor.value(of: field)))
                .font(Theme.mono(13, weight: selected ? .bold : .medium))
                .foregroundStyle(selected ? Theme.editing : Theme.textSecondary)
                .lineLimit(1)
                .fixedSize()
            Text(label)
                .font(Theme.font(.micro))
                .foregroundStyle(Theme.textTertiary)
                .lineLimit(1)
        }
        .frame(minWidth: 30)
        .padding(.vertical, 3)
        .padding(.horizontal, 4)
        .background(
            selected ? Theme.editing.opacity(0.16) : .clear,
            in: RoundedRectangle(cornerRadius: 4)
        )
        .overlay(
            RoundedRectangle(cornerRadius: 4)
                .stroke(selected ? Theme.editing : .clear, lineWidth: 1)
        )
        .contentShape(Rectangle())
        .onTapGesture {
            var next = editor
            next.select(field)
            editor = next
        }
        .simultaneousGesture(drag(field))
    }

    /// Dragging a figure changes it, the way a dragged digit on the display
    /// changes the time: six points of travel per step.
    private func drag(_ field: CycleEditor.Field) -> some Gesture {
        DragGesture(minimumDistance: 3)
            .onChanged { value in
                let steps = Int((-value.translation.height / 6).rounded())
                let applied = dragSteps[field] ?? 0
                guard steps != applied else { return }
                dragSteps[field] = steps
                var next = editor
                // a grabbed figure is the figure being written: it lights up
                next.select(field)
                next.step(field, by: steps - applied)
                editor = next
                onChange(next.template)
            }
            .onEnded { _ in
                dragSteps[field] = nil
            }
    }
}
