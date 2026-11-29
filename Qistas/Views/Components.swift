import SwiftUI
import QistasCore

extension Money {
    var riyalText: String { formatted + " ر.س" }
}

/// A text field for riyal amounts bound to a halalas Int.
///
/// It edits plain text, so an empty amount shows the grey placeholder
/// instead of a "0" you would have to delete first.
struct RiyalField: View {
    let title: String
    @Binding var halalas: Int
    @State private var text = ""

    var body: some View {
        HStack {
            Text(title)
            Spacer()
            TextField("0", text: $text)
                .keyboardType(.decimalPad)
                .multilineTextAlignment(.leading)
                .frame(maxWidth: 140)
                .keyboardDoneButton()
                .onChange(of: text) { _, newText in
                    let parsed = newText.isEmpty ? 0 : Money(userInput: newText)?.halalas
                    if let parsed, parsed != halalas { halalas = parsed }
                }
            Text("ر.س").foregroundStyle(.secondary)
        }
        .onAppear { text = Self.display(halalas) }
        .onChange(of: halalas) { _, newValue in
            let shown = text.isEmpty ? 0 : Money(userInput: text)?.halalas
            if shown != newValue { text = Self.display(newValue) }
        }
    }

    /// 0 → "" (placeholder shows), 720000 → "7200", 24950 → "249.5".
    static func display(_ halalas: Int) -> String {
        guard halalas != 0 else { return "" }
        if halalas % 100 == 0 { return String(halalas / 100) }
        let fraction = abs(halalas % 100)
        let fractionText = fraction % 10 == 0 ? String(fraction / 10) : (fraction < 10 ? "0" : "") + String(fraction)
        return String(halalas / 100) + "." + fractionText
    }
}

/// Number pads have no return key, so this adds a "تم" button above the
/// keyboard while the field is focused. Only the focused field adds it,
/// so a form with many fields never shows two buttons.
private struct KeyboardDoneButton: ViewModifier {
    @FocusState private var focused: Bool

    func body(content: Content) -> some View {
        content
            .focused($focused)
            .toolbar {
                if focused {
                    ToolbarItemGroup(placement: .keyboard) {
                        Spacer()
                        Button("تم") { focused = false }
                            .fontWeight(.semibold)
                    }
                }
            }
    }
}

extension View {
    func keyboardDoneButton() -> some View { modifier(KeyboardDoneButton()) }
}

struct StatCard: View {
    let title: String
    let systemImage: String
    let value: String
    let note: String

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Label(title, systemImage: systemImage)
                .font(.caption)
                .foregroundStyle(.secondary)
            Text(value)
                .font(.title3.weight(.semibold))
                .monospacedDigit()
            Text(note)
                .font(.caption2)
                .foregroundStyle(.secondary)
                .lineLimit(2)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(12)
        .background(.background.secondary, in: RoundedRectangle(cornerRadius: 14))
    }
}

struct ProgressRow: View {
    let spent: Money
    let budget: Money

    var body: some View {
        let fraction = budget.halalas > 0 ? min(1, Double(spent.halalas) / Double(budget.halalas)) : 0
        ProgressView(value: fraction)
            .tint(fraction >= 1 ? .red : (fraction > 0.8 ? .orange : .green))
    }
}

extension Bucket {
    var tint: Color {
        switch self {
        case .income, .reimbursement: return .green
        case .obligation: return .blue
        case .daily: return .primary
        case .wish: return .purple
        case .savings: return .teal
        case .transfer, .ignored: return .secondary
        case .review: return .orange
        }
    }
}
