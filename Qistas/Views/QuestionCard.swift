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
                    .font(.caption)
                    .foregroundStyle(.secondary)
                headline
                if items.count > 1 {
                    Text("\(counted(items.count, one: "مرة", two: "مرتين", few: "مرات"))، مجموعها \(items.map(\.total).sum().riyalText)")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                }
            }

            if item.kind == .unknown {
                UnreadableFields(item: item)
            }

            Text("وش هذي؟")
                .font(.headline)
                .accessibilityIdentifier("question")

            if let lastAnswer {
                Button { answer(lastAnswer) } label: {
                    Text("مثل آخر مرة: \(lastAnswer.title)").frame(maxWidth: .infinity)
                }
                .buttonStyle(.borderedProminent)
                .controlSize(.large)
            }

            AnswerGrid(item: item, onPick: answer)
                .disabled(item.kind == .unknown && item.amountHalalas == 0)

            if isPerson {
                Toggle("نفس الجواب كل مرة مع \(item.counterparty)", isOn: $sameEveryTime)
                    .font(.subheadline)
            }

            HStack {
                if item.kind == .unknown {
                    Button("مو عملية") { onAnswered(Ledger.dropAsNotMoney(item, context: context)) }
                }
                Spacer()
                if canSkip { Button("بعدين", action: onSkip) }
            }
            .buttonStyle(.borderless)
            .font(.subheadline)

            if item.kind != .unknown, !item.rawText.isEmpty {
                DisclosureGroup("نص الرسالة") {
                    Text(item.rawText)
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
                .font(.subheadline)
            }
        }
        .padding(.vertical, 8)
    }

    @ViewBuilder
    private var headline: some View {
        switch item.kind {
        case .unknown:
            Text(item.rawText)
                .font(.callout)
                .textSelection(.enabled)
        case .incomingTransfer:
            Text(item.counterparty.isEmpty ? "وصلك \(item.amount.riyalText)" : "وصلك \(item.amount.riyalText) من \(item.counterparty)")
                .font(.title2.bold())
        case .outgoingTransfer:
            Text(item.counterparty.isEmpty ? "حوّلت \(item.total.riyalText)" : "حوّلت \(item.total.riyalText) إلى \(item.counterparty)")
                .font(.title2.bold())
        default:
            Text(item.title).font(.title2.bold())
            Text(item.total.riyalText).font(.title3).monospacedDigit()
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
                    tile(option.title, option.symbol, isCurrent: option.category == current?.category && option.bucket == current?.bucket) {
                        onPick(option)
                    }
                }
                tile("شي ثاني", "pencil", isCurrent: false) { typing = true }
            }
        }
        .sheet(isPresented: $typing) {
            OtherAnswerView(direction: kind.direction, onPick: onPick)
        }
    }

    @ViewBuilder
    private func tile(_ title: String, _ symbol: String, isCurrent: Bool, action: @escaping () -> Void) -> some View {
        let button = Button(action: action) {
            VStack(spacing: 4) {
                Image(systemName: symbol).font(.body).frame(height: 20)
                Text(title)
                    .font(.footnote)
                    .lineLimit(2)
                    .minimumScaleFactor(0.8)
                    .multilineTextAlignment(.center)
            }
            .frame(maxWidth: .infinity, minHeight: 52)
        }
        .accessibilityLabel(title)
        if isCurrent {
            button.buttonStyle(.borderedProminent)
        } else {
            button.buttonStyle(.bordered)
        }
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
            Form {
                Section("وش هي؟") {
                    TextField("مثل: قطوتي، نادي، صيانة السيارة", text: $name)
                }
                Section("أي وحدة أقرب لها؟") {
                    ForEach(meanings) { meaning in
                        Button { bucket = meaning.bucket } label: {
                            HStack {
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(meaning.title)
                                    Text(meaning.detail).font(.caption).foregroundStyle(.secondary)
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
    @Query private var settingsList: [PlanSettings]
    @Query(sort: \ObligationItem.createdAt) private var obligations: [ObligationItem]
    @Query(sort: \TransactionItem.date, order: .reverse) private var transactions: [TransactionItem]
    let item: TransactionItem
    let onAnswered: (Ledger.Answered) -> Void
    @State private var changeAll: Bool

    init(item: TransactionItem, onAnswered: @escaping (Ledger.Answered) -> Void) {
        self.item = item
        self.onAnswered = onAnswered
        _changeAll = State(initialValue: item.learningKey.map { !$0.isPerson } ?? false)
    }

    /// Declined payments are not money, and a salary is a salary.
    private var canChange: Bool { item.kind != .declined && item.kind != .salary }

    var body: some View {
        NavigationStack {
            Form {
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
                    Section("لأي التزام؟") {
                        let current = currentObligation
                        ForEach(obligations) { obligation in
                            Button { link(to: obligation) } label: {
                                HStack {
                                    Text(obligation.name)
                                    Spacer()
                                    if obligation.stableID == current {
                                        Image(systemName: "checkmark").foregroundStyle(.tint)
                                    }
                                    Text(obligation.monthlyShare.wholeText).monospacedDigit().foregroundStyle(.secondary)
                                }
                                .contentShape(Rectangle())
                            }
                            .foregroundStyle(.primary)
                            .accessibilityAddTraits(obligation.stableID == current ? .isSelected : [])
                            .accessibilityIdentifier("link-\(obligation.name)")
                        }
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
                        Text(item.rawText).font(.footnote).textSelection(.enabled)
                    }
                }
            }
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

    /// The obligation this payment counts toward now, in the month it was made.
    private var currentObligation: String? {
        guard let settings = settingsList.first, let index = transactions.firstIndex(of: item) else { return nil }
        let salaries = Ledger.salaries(transactions, settings: settings)
        let board = Ledger.input(
            transactions: transactions, cycle: salaries.cycle(containing: item.date),
            plan: Ledger.plan(settings: settings, obligations: obligations), salaries: salaries
        ).board
        return board.lines.first { $0.parts.contains { $0.payment == index } }?.id
    }

    private func link(to obligation: ObligationItem) {
        let result = Ledger.link(item, to: obligation, reach: changeAll ? .everyTime : .justThis, context: context)
        dismiss()
        onAnswered(result)
    }

    private func change(_ option: AnswerOption) {
        let result = Ledger.answer(item, with: option, reach: changeAll ? .everyTime : .justThis, context: context)
        dismiss()
        onAnswered(result)
    }
}
