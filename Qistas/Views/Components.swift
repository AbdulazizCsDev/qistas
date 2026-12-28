import SwiftUI
import QistasCore

extension Money {
    /// Exact amount with halalas, for single transactions: "249.50 ر.س".
    var riyalText: String { formatted + " ر.س" }
    /// Whole riyals, for totals and plans where halalas are only noise: "1,250 ر.س".
    var wholeText: String { wholeFormatted + " ر.س" }
}

/// Counted nouns the way Arabic says them: "مرة", "مرتين", "3 مرات", "11 مرة".
func counted(_ count: Int, one: String, two: String, few: String) -> String {
    switch count {
    case 1: return one
    case 2: return two
    default: return (3...10).contains(count % 100) ? "\(count) \(few)" : "\(count) \(one)"
    }
}

/// A text field for riyal amounts bound to a halalas Int.
///
/// While you type it shows plain digits ("15000"), and once you leave the field it
/// shows the grouped amount ("15,000"). If what you typed is not a number it says so
/// under the field, and on leaving it goes back to the last valid amount, so what you
/// see is always what gets saved.
struct RiyalField: View {
    let title: String
    @Binding var halalas: Int
    var hint: String? = nil
    @State private var text = ""
    @FocusState private var focused: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack {
                Text(title)
                Spacer()
                TextField("0", text: $text)
                    .keyboardType(.decimalPad)
                    // In a right-to-left field with a number pad, iOS draws nothing while
                    // typing unless the text is aligned to the trailing side.
                    .multilineTextAlignment(.trailing)
                    .monospacedDigit()
                    .frame(maxWidth: 140)
                    .accessibilityIdentifier("amount-\(title)")
                    .focused($focused)
                    .onChange(of: text) { _, newText in
                        let parsed = newText.isEmpty ? 0 : Money(userInput: newText)?.halalas
                        if let parsed, parsed != halalas { halalas = parsed }
                    }
                Text("ر.س").foregroundStyle(.secondary)
            }
            if isInvalid {
                Text("اكتب المبلغ بالأرقام، مثل 1500 أو 249.50")
                    .font(.app(.caption))
                    .foregroundStyle(.red)
            } else if let hint {
                Text(hint)
                    .font(.app(.caption))
                    .foregroundStyle(.secondary)
            }
        }
        .toolbar {
            // Number pads have no return key. Only the focused field adds the
            // button, so a form with many fields never shows two.
            if focused {
                ToolbarItemGroup(placement: .keyboard) {
                    Spacer()
                    Button("تم") { focused = false }
                        .fontWeight(.semibold)
                }
            }
        }
        .onAppear { text = Self.display(halalas) }
        .onChange(of: focused) { _, isFocused in
            text = isFocused ? Self.editable(halalas) : Self.display(halalas)
        }
        .onChange(of: halalas) { _, newValue in
            guard !focused else { return }
            text = Self.display(newValue)
        }
    }

    /// Typed text that is not an amount. A trailing decimal point is still being typed.
    private var isInvalid: Bool {
        guard focused, !text.isEmpty else { return false }
        if text.hasSuffix(".") || text.hasSuffix("\u{066B}") { return false }
        return Money(userInput: text) == nil
    }

    /// 0 → "" (placeholder shows), 1500000 → "15,000", 24950 → "249.50".
    static func display(_ halalas: Int) -> String {
        halalas == 0 ? "" : Money(halalas: halalas).formatted
    }

    /// Plain digits for typing: 1500000 → "15000", 24950 → "249.5".
    static func editable(_ halalas: Int) -> String {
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

/// A row of quick choices. The chosen one is filled so you can see what is picked.
struct ChipPicker: View {
    let options: [String]
    @Binding var selection: String

    var body: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack {
                ForEach(options, id: \.self) { option in
                    let isOn = option == selection
                    Button { selection = option } label: {
                        Label(option, systemImage: Symbols.symbol(option, fallback: "tag.fill"))
                            .foregroundStyle(isOn ? Water.onButton : Water.accent)
                            .padding(.horizontal, 14)
                            .frame(minHeight: 40)
                            .background(isOn ? Water.button : Water.skyLow, in: Capsule())
                    }
                    .buttonStyle(.plain)
                    .accessibilityAddTraits(isOn ? .isSelected : [])
                }
            }
            .font(.app(.caption))
            .padding(.vertical, 2)
        }
    }
}

/// Days the way the bank writes them: Gregorian, with Western digits.
enum Day {
    private static let style = Date.FormatStyle(
        locale: Locale(identifier: "ar_SA@numbers=latn;calendar=gregorian"), calendar: .riyadh, timeZone: Calendar.riyadh.timeZone
    )

    /// "السبت". `back` steps back that many days, for an end that is not included.
    static func weekday(_ date: Date, back: Int = 0) -> String {
        Calendar.riyadh.date(byAdding: .day, value: -back, to: date)!.formatted(style.weekday(.wide))
    }

    /// "الأحد 3 يناير".
    static func name(_ date: Date) -> String { date.formatted(style.weekday(.wide).day().month(.wide)) }

    /// "أحد", for narrow places.
    static func short(_ date: Date) -> String {
        ["أحد", "اثنين", "ثلاثاء", "أربعاء", "خميس", "جمعة", "سبت"][Calendar.riyadh.component(.weekday, from: date) - 1]
    }

    static func after(_ date: Date) -> Date { Calendar.riyadh.date(byAdding: .day, value: 1, to: date)! }

    /// "20 إلى 26 ديسمبر" or "27 ديسمبر إلى 2 يناير", with the last day included.
    static func range(_ start: Date, _ end: Date) -> String {
        let last = Calendar.riyadh.date(byAdding: .day, value: -1, to: end)!
        let sameMonth = Calendar.riyadh.isDate(start, equalTo: last, toGranularity: .month)
        return "\(start.formatted(sameMonth ? style.day() : style.day().month(.wide))) إلى \(last.formatted(style.day().month(.wide)))"
    }
}

/// What a tap just did, with a way back. It leaves on its own.
struct ConfirmationBar: View {
    let id: UUID
    let text: String
    let undo: @MainActor () -> Void
    let onGone: () -> Void

    var body: some View {
        HStack {
            Image(systemName: "checkmark.circle.fill").foregroundStyle(Water.good)
            Text(text)
                .font(.app(.subheadline))
                .accessibilityIdentifier("confirmation")
            Spacer()
            Button("تراجع") {
                withAnimation {
                    undo()
                    onGone()
                }
            }
            .fontWeight(.semibold)
        }
        .padding(14)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 16))
        .padding(.horizontal)
        .padding(.bottom, 8)
        .transition(.move(edge: .bottom).combined(with: .opacity))
        .task(id: id) {
            try? await Task.sleep(for: .seconds(8))
            guard !Task.isCancelled else { return }
            withAnimation { onGone() }
        }
    }
}

extension Bucket {
    var tint: Color {
        switch self {
        case .income, .reimbursement: return Water.good
        case .obligation: return Water.obligation
        case .daily, .wish: return Water.accent
        case .savings: return Water.savings
        case .transfer, .ignored: return Water.before
        case .review: return Water.warn
        }
    }

    /// Quick category choices when you record something by hand.
    var suggestedCategories: [String] {
        switch self {
        case .daily: return ["بقالة", "قهوة", "مطاعم", "توصيل أكل", "صيدلية", "أخرى"]
        case .wish: return ["ملابس", "إلكترونيات", "سفر", "هدايا", "أخرى"]
        case .income: return ["دخل إضافي", "مكافأة", "أخرى"]
        case .obligation: return ObligationCategories.common
        default: return []
        }
    }
}

enum ObligationCategories {
    /// Names the bank-message categorizer already uses, so spending matches the plan.
    static let common = ["إيجار", "بنزين", "جوال", "أقساط", "اشتراكات", "نادي", "مطعم", "حلاقة", "غسيل سيارة", "مصروف الأهل"]

    /// The person's own obligation categories first, then the common ones.
    static func merged(with own: [String]) -> [String] {
        var seen = Set<String>()
        return (own + common).filter { !$0.isEmpty && seen.insert($0).inserted }
    }
}
