import SwiftUI
import SwiftData
import QistasCore

/// "وش هذي؟" for one shop, or one transfer, answered with a tap.
struct QuestionCard: View {
    @Environment(\.modelContext) private var context
    let items: [TransactionItem]
    let lastAnswer: AnswerOption?
    let canSkip: Bool
    let onAnswered: (Ledger.Answered) -> Void
    let onSkip: () -> Void
    @State private var sameEveryTime = false

    private var item: TransactionItem { items[0] }
    private var isPerson: Bool { item.learningKey?.isPerson ?? false }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            VStack(alignment: .leading, spacing: 4) {
                Text(item.date, format: .dateTime.weekday(.wide).day().month(.wide).hour().minute())
                    .font(.app(.caption))
                    .foregroundStyle(.secondary)
                headline
                if items.count > 1 {
                    Text("\(counted(items.count, one: "مرة", two: "مرتين", few: "مرات"))، مجموعها \(items.map(\.total).sum().riyalText)")
                        .font(.app(.subheadline))
                        .foregroundStyle(.secondary)
                }
            }

            if item.kind == .unknown {
                UnreadableFields(item: item)
            }

            Text("وش هذي؟")
                .font(.app(.headline, .semibold))
                .accessibilityIdentifier("question")

            if let lastAnswer {
                Button { answer(lastAnswer) } label: {
                    Text("مثل آخر مرة: \(lastAnswer.title)")
                }
                .buttonStyle(.main)
            }

            AnswerGrid(item: item, onPick: answer)
                .disabled(item.kind == .unknown && item.amountHalalas == 0)

            if isPerson {
                Toggle("نفس الجواب كل مرة مع \(item.counterparty)", isOn: $sameEveryTime)
                    .font(.app(.subheadline))
            }

            HStack {
                if item.kind == .unknown {
                    Button("مو عملية") { onAnswered(Ledger.dropAsNotMoney(item, context: context)) }
                }
                Spacer()
                if canSkip { Button("بعدين", action: onSkip) }
            }
            .buttonStyle(.borderless)
            .font(.app(.subheadline))

            if item.kind != .unknown, !item.rawText.isEmpty {
                DisclosureGroup("نص الرسالة") {
                    Text(item.rawText)
                        .font(.app(.footnote))
                        .foregroundStyle(.secondary)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
                .font(.app(.subheadline))
            }
        }
        .padding(.vertical, 8)
    }

    @ViewBuilder
    private var headline: some View {
        switch item.kind {
        case .unknown:
            Text(item.rawText)
                .font(.app(.callout))
                .textSelection(.enabled)
        case .incomingTransfer:
            Text(item.counterparty.isEmpty ? "وصلك \(item.amount.riyalText)" : "وصلك \(item.amount.riyalText) من \(item.counterparty)")
                .font(.app(.title2, .semibold))
        case .outgoingTransfer:
            Text(item.counterparty.isEmpty ? "حوّلت \(item.total.riyalText)" : "حوّلت \(item.total.riyalText) إلى \(item.counterparty)")
                .font(.app(.title2, .semibold))
        default:
            Text(item.title).font(.app(.title2, .semibold))
            Text(item.total.riyalText).font(.app(.title3)).monospacedDigit()
        }
    }

    private func answer(_ option: AnswerOption) {
        let reach: AnswerReach = isPerson && !sameEveryTime ? .justThis : .everyTime
        withAnimation { onAnswered(Ledger.answer(item, with: option, reach: reach, context: context)) }
    }
}

/// What the app could not read: how much, and which way.
struct UnreadableFields: View {
    @Bindable var item: TransactionItem

    var body: some View {
        RiyalField(title: "المبلغ", halalas: $item.amountHalalas, hint: item.amountHalalas == 0 ? "ما لقيت المبلغ، اكتبه أول." : nil)
    }
}

/// The everyday answers for a message, and "شي ثاني" for anything else.
struct AnswerGrid: View {
    @Query(sort: \ObligationItem.createdAt) private var obligations: [ObligationItem]
    @Query private var rules: [MerchantRuleItem]
    let item: TransactionItem
    var current: AnswerOption? = nil
    let onPick: (AnswerOption) -> Void
    /// Only an unreadable message has to say this; the others know.
    @State private var cameIn: Bool
    @State private var typing = false

    init(item: TransactionItem, current: AnswerOption? = nil, onPick: @escaping (AnswerOption) -> Void) {
        self.item = item
        self.current = current
        self.onPick = onPick
        let isIn = item.kind == .unknown
            ? (item.needsReview ? MessageText.direction(of: item.rawText) : item.direction) == .inflow
            : item.direction == .inflow
        _cameIn = State(initialValue: isIn)
    }

    /// The kind whose answers fit this message.
    private var kind: TransactionKind {
        guard item.kind == .unknown else { return item.kind }
        return cameIn ? .incomingTransfer : .purchase
    }

    private var isShop: Bool { kind != .incomingTransfer && kind != .outgoingTransfer }

    private var options: [AnswerOption] {
        let fromPlan = obligations.map { AnswerOption($0.category, .obligation) }
        let typed = rules.map(\.rule).map { AnswerOption($0.category, $0.bucket) }
        return AnswerOption.options(for: kind, own: fromPlan + typed)
    }

    var body: some View {
        VStack(spacing: 12) {
            if item.kind == .unknown {
                Picker("الاتجاه", selection: $cameIn) {
                    Text("طلعت مني").tag(false)
                    Text("وصلتني").tag(true)
                }
                .pickerStyle(.segmented)
            }
            LazyVGrid(columns: [GridItem(.adaptive(minimum: isShop ? 92 : 136), spacing: 8)], spacing: 8) {
                ForEach(options) { option in
                    tile(option.title, Symbols.symbol(option.title, option.category, fallback: option.symbol), isCurrent: option.category == current?.category && option.bucket == current?.bucket) {
                        onPick(option)
                    }
                }
                tile("شي ثاني", "square.and.pencil", isCurrent: false) { typing = true }
            }
        }
        .sheet(isPresented: $typing) {
            OtherAnswerView(direction: kind.direction, onPick: onPick)
        }
    }

    private func tile(_ title: String, _ symbol: String, isCurrent: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            VStack(spacing: 6) {
                Image(systemName: symbol).font(.system(size: 21, weight: .medium)).frame(height: 26)
                Text(title)
                    .font(.app(.footnote))
                    .lineLimit(2)
                    .minimumScaleFactor(0.8)
                    .multilineTextAlignment(.center)
            }
            .foregroundStyle(isCurrent ? Water.onButton : Water.accent)
            .padding(.horizontal, 4)
            .frame(maxWidth: .infinity, minHeight: 72)
            .background(isCurrent ? Water.button : Water.skyLow, in: RoundedRectangle(cornerRadius: 18))
        }
        // Several buttons share one row of a list, so each has to be its own.
        .buttonStyle(.borderless)
        .accessibilityLabel(title)
        .accessibilityAddTraits(isCurrent ? .isSelected : [])
    }
}

/// The person's own word, plus the one thing the budget needs, asked in plain language.
struct OtherAnswerView: View {
    @Environment(\.dismiss) private var dismiss
    let direction: MoneyDirection
    let onPick: (AnswerOption) -> Void
    @State private var name = ""
    @State private var bucket: Bucket

    init(direction: MoneyDirection, onPick: @escaping (AnswerOption) -> Void) {
        self.direction = direction
        self.onPick = onPick
        _bucket = State(initialValue: direction == .inflow ? .income : .daily)
    }

    private struct Meaning: Identifiable {
        let bucket: Bucket
        let title: String
        let detail: String
        var id: String { title }
    }

    private var meanings: [Meaning] {
        if direction == .inflow {
            return [
                Meaning(bucket: .income, title: "فلوس لي", detail: "تزيد اللي أقدر أصرفه"),
                Meaning(bucket: .reimbursement, title: "رجعت لي", detail: "كنت دافعها عن غيري"),
                Meaning(bucket: .ignored, title: "مو لي", detail: "بتطلع مني لأحد ثاني"),
            ]
        }
        return [
            Meaning(bucket: .daily, title: "مصروف عادي", detail: "أكل ومشاوير وأشياء صغيرة"),
            Meaning(bucket: .obligation, title: "شي ثابت", detail: "أدفعه كل شهر ولازم"),
            Meaning(bucket: .wish, title: "شي كنت أبيه", detail: "مو ضروري، بس حلو"),
            Meaning(bucket: .ignored, title: "ما تنحسب علي", detail: "بترجع لي، أو مو من فلوسي"),
        ]
    }

    private var trimmed: String { name.trimmingCharacters(in: .whitespacesAndNewlines) }

    var body: some View {
        NavigationStack {
            WaterForm {
                Section("وش هي؟") {
                    TextField("مثل: قطوتي، نادي، صيانة السيارة", text: $name)
                }
                Section("أي وحدة أقرب لها؟") {
                    ForEach(meanings) { meaning in
                        Button { bucket = meaning.bucket } label: {
                            HStack {
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(meaning.title)
                                    Text(meaning.detail).font(.app(.caption)).foregroundStyle(.secondary)
                                }
                                Spacer()
                                if bucket == meaning.bucket {
                                    Image(systemName: "checkmark").foregroundStyle(.tint)
                                }
                            }
                            .contentShape(Rectangle())
                        }
                        .foregroundStyle(.primary)
                        .accessibilityAddTraits(bucket == meaning.bucket ? .isSelected : [])
                    }
                }
            }
            .onWater()
            .navigationTitle("شي ثاني")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("إلغاء") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("تم") {
                        dismiss()
                        onPick(AnswerOption(trimmed, bucket))
                    }
                    .disabled(trimmed.isEmpty)
                }
            }
        }
        .presentationDetents([.medium, .large])
    }
}

/// One recorded message: what it says, what it was filed as, and changing that.
struct MessageDetailView: View {
    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss
    @Query(sort: \ObligationItem.createdAt) private var obligations: [ObligationItem]
    let item: TransactionItem
    let onAnswered: (Ledger.Answered) -> Void
    @State private var changeAll: Bool

    init(item: TransactionItem, onAnswered: @escaping (Ledger.Answered) -> Void) {
        self.item = item
        self.onAnswered = onAnswered
        // One provider's instalments are for different things, so each is changed alone.
        _changeAll = State(initialValue: !item.isInstalment && item.learningKey.map { !$0.isPerson } ?? false)
    }

    /// Declined payments are not money, and a salary is a salary.
    private var canChange: Bool { item.kind != .declined && item.kind != .salary }

    var body: some View {
        NavigationStack {
            WaterForm {
                Section {
                    LabeledContent("المبلغ", value: item.total.riyalText)
                    LabeledContent("النوع", value: item.kind.arabicName)
                    LabeledContent("الوقت") {
                        Text(item.date, format: .dateTime.day().month(.wide).year().hour().minute())
                    }
                    if !item.card.isEmpty { LabeledContent("البطاقة", value: item.card) }
                    LabeledContent("مرتّبة كـ", value: item.category)
                }
                if canChange, item.bucket == .obligation, !obligations.isEmpty {
                    ObligationChoices(item: item) { result in
                        dismiss()
                        onAnswered(result)
                    }
                }
                if canChange {
                    Section {
                        AnswerGrid(item: item, current: AnswerOption(item.category, item.bucket), onPick: change)
                        if item.learningKey != nil {
                            Toggle(everyTimeTitle, isOn: $changeAll)
                        }
                    } header: {
                        Text("غيّر الجواب")
                    } footer: {
                        if item.learningKey != nil {
                            Text(changeAll ? "يتغير السابق اللي كان بنفس الجواب، والجاي كله." : "تتغير هذي بس.")
                        }
                    }
                }
                if !item.rawText.isEmpty {
                    Section("نص الرسالة") {
                        Text(item.rawText).font(.app(.footnote)).textSelection(.enabled)
                    }
                }
            }
            .onWater()
            .navigationTitle(item.title)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("إغلاق") { dismiss() } }
            }
        }
    }

    private var everyTimeTitle: String {
        item.counterparty.isEmpty ? "لكل الرسايل اللي مثلها" : "لكل عمليات «\(item.counterparty)»"
    }

    private func change(_ option: AnswerOption) {
        let result = Ledger.answer(item, with: option, reach: changeAll ? .everyTime : .justThis, context: context)
        dismiss()
        onAnswered(result)
    }
}
