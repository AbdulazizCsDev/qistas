import SwiftUI
import SwiftData
import QistasCore

/// A stretch of days whose payments can be opened.
struct SpendingSpan: Hashable, Identifiable {
    var title: String
    var start: Date
    /// Not included.
    var end: Date

    var id: String { "\(start.timeIntervalSince1970)-\(end.timeIntervalSince1970)" }
}

/// Every payment behind an amount. A wrong one is opened and put right.
struct SpendingView: View {
    @Environment(\.dismiss) private var dismiss
    @Query(sort: \TransactionItem.date, order: .reverse) private var transactions: [TransactionItem]
    let span: SpendingSpan
    var isRoot = false
    @State private var opened: TransactionItem?
    @State private var answered: Ledger.Answered?

    var body: some View {
        let items = Ledger.spending(transactions, from: span.start, to: span.end)
        let days = Dictionary(grouping: items) { Calendar.riyadh.startOfDay(for: $0.date) }.sorted { $0.key > $1.key }
        WaterList {
            Section {
                HStack {
                    Text("صرفت").font(.app(.body, .medium)).foregroundStyle(Water.soft)
                    Spacer()
                    MoneyText(items.map(\.spent).sum(), size: 30, weight: .bold)
                        .accessibilityIdentifier("spanTotal")
                }
                .listRowBackground(Color.clear)
                .listRowInsets(EdgeInsets(top: 0, leading: 8, bottom: 0, trailing: 8))
                let covered = items.map(\.offWeek).sum()
                if covered > .zero {
                    Label("غير \(covered.formatted) ر.س غطّيتها من مكان ثاني", systemImage: "arrow.left.arrow.right")
                        .font(.app(.subheadline, .medium))
                        .foregroundStyle(Water.surprise)
                        .listRowBackground(Color.clear)
                        .listRowInsets(EdgeInsets(top: 0, leading: 8, bottom: 0, trailing: 8))
                }
            }
            ForEach(days, id: \.key) { day, items in
                Section {
                    ForEach(items) { item in
                        Button { opened = item } label: { TransactionRow(item: item) }
                            .foregroundStyle(Water.ink)
                            .accessibilityIdentifier("payment-\(item.total.wholeFormatted)")
                    }
                } header: {
                    if days.count > 1 {
                        HStack {
                            Text(Day.name(day))
                            Spacer()
                            Text(items.map(\.spent).sum().formatted)
                        }
                    }
                }
                .listRowBackground(Water.card)
            }
            if items.isEmpty {
                ContentUnavailableView("ما صرفت شي", systemImage: "drop")
                    .listRowBackground(Color.clear)
            } else {
                Section {
                } footer: {
                    Label("إذا وحدة منها غلط، اضغط عليها وصحّحها.", systemImage: "hand.tap.fill")
                        .font(.app(.footnote))
                }
            }
        }
        .onWater()
        .navigationTitle(span.title)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            if isRoot {
                ToolbarItem(placement: .cancellationAction) { Button("إغلاق") { dismiss() } }
            }
        }
        .answeredBar($answered)
        .sheet(item: $opened) { FixPaymentView(item: $0) { answered = $0 } }
    }
}

/// "وش الغلط فيها؟" Three pictures, and what the week becomes before anything changes.
struct FixPaymentView: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.modelContext) private var context
    @Query private var settingsList: [PlanSettings]
    @Query(sort: \ObligationItem.createdAt) private var obligations: [ObligationItem]
    @Query(sort: \TransactionItem.date, order: .reverse) private var transactions: [TransactionItem]
    @Query(sort: \WeekDecisionItem.decidedAt) private var decisions: [WeekDecisionItem]
    let item: TransactionItem
    let onAnswered: (Ledger.Answered) -> Void
    @State private var leaving = false
    @State private var step: Step?

    private enum Step: String, Identifiable, Hashable {
        case category, obligation, cover
        var id: String { rawValue }
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    HStack(spacing: 12) {
                        IconCircle(symbol: Symbols.symbol(for: item), size: 56)
                        VStack(alignment: .leading, spacing: 3) {
                            Text(item.title).font(.app(size: 18, .semibold)).lineLimit(2)
                            Text(item.needsReview ? "ما قلت لي وش هي" : item.category).foregroundStyle(Water.soft)
                            Text(item.date, format: .dateTime.weekday(.wide).day().month(.wide).hour().minute())
                                .font(.app(.footnote))
                                .foregroundStyle(Water.soft)
                        }
                        Spacer(minLength: 4)
                        MoneyText(item.total, size: 24, weight: .bold)
                    }

                    Text(item.needsReview ? "وش هي؟" : "وش الغلط فيها؟").font(.app(.headline, .semibold))
                    HStack(alignment: .top, spacing: 8) {
                        choice(item.needsReview ? "قل لي وش هي" : "مو \(item.category)", "tag.fill", id: "fix-category") { step = .category }
                        if !obligations.isEmpty, item.bucket != .reimbursement {
                            choice("هذي التزام", "house.fill", id: "fix-obligation") { step = .obligation }
                        }
                        choice("مو من صرفي", "nosign", isOn: leaving, id: "fix-leave") { withAnimation { leaving.toggle() } }
                    }

                    if canCover, !leaving {
                        Button { step = .cover } label: {
                            HStack(spacing: 12) {
                                Image(systemName: "arrow.left.arrow.right").font(.system(size: 20, weight: .medium)).foregroundStyle(Water.surprise)
                                VStack(alignment: .leading, spacing: 2) {
                                    Text("من وين تتغطى؟").font(.app(.body, .medium))
                                    Text(item.offWeek > .zero ? item.coverText : "من أسبوعها").font(.app(.footnote)).foregroundStyle(Water.soft)
                                }
                                Spacer(minLength: 4)
                                Image(systemName: "chevron.forward").font(.system(size: 13, weight: .bold)).foregroundStyle(Water.soft)
                            }
                            .padding(16)
                            .background(Water.card, in: RoundedRectangle(cornerRadius: 20))
                        }
                        .buttonStyle(.plain)
                        .accessibilityIdentifier("fix-cover")
                    }

                    if leaving {
                        effect
                        Button("صحّحها") {
                            let result = Ledger.leaveOut(item, context: context)
                            dismiss()
                            onAnswered(result)
                        }
                        .buttonStyle(.main)
                        .accessibilityIdentifier("fix-confirm")
                    }

                    if !item.rawText.isEmpty {
                        VStack(alignment: .leading, spacing: 6) {
                            Text("نص الرسالة").font(.app(.footnote, .medium)).foregroundStyle(Water.soft)
                            Text(item.rawText).font(.app(.footnote)).textSelection(.enabled)
                        }
                        .padding(14)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .background(Water.card, in: RoundedRectangle(cornerRadius: 18))
                    }
                }
                .padding(20)
            }
            .foregroundStyle(Water.ink)
            .background(Water.air.ignoresSafeArea())
            .navigationTitle("الدفعة")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("إغلاق") { dismiss() } }
            }
            .navigationDestination(item: $step) { step in
                switch step {
                case .category: CategoryChoices(item: item, onPick: finish)
                case .cover: CoverView(item: item, onDone: finish)
                case .obligation:
                    WaterForm { ObligationChoices(item: item, onPick: finish) }
                        .onWater()
                        .navigationTitle("لأي التزام هذي؟")
                }
            }
        }
        .presentationDetents([.large])
    }

    private var canCover: Bool {
        guard let settings = settingsList.first, settings.salaryHalalas > 0 else { return false }
        return Ledger.canCover(item, in: Ledger.month(transactions: transactions, settings: settings, obligations: obligations, decisions: decisions))
    }

    private func finish(_ result: Ledger.Answered) {
        dismiss()
        onAnswered(result)
    }

    private func choice(_ title: String, _ symbol: String, isOn: Bool = false, id: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            VStack(spacing: 8) {
                Image(systemName: symbol).font(.system(size: 24, weight: .medium)).frame(height: 28)
                Text(title)
                    .font(.app(.subheadline, .medium))
                    .multilineTextAlignment(.center)
                    .lineLimit(2)
                    .minimumScaleFactor(0.8)
            }
            .foregroundStyle(isOn ? .white : Water.accent)
            .padding(.horizontal, 6)
            .frame(maxWidth: .infinity, minHeight: 92)
            .background(isOn ? Water.top : Water.card, in: RoundedRectangle(cornerRadius: 20))
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(isOn ? .isSelected : [])
        .accessibilityIdentifier(id)
    }

    @ViewBuilder
    private var effect: some View {
        if let now = left(ignoring: nil), let then = left(ignoring: item) {
            HStack(spacing: 10) {
                Text(now == then ? "أسبوعك ما يتغير" : "الباقي لك يصير").foregroundStyle(Water.soft)
                Spacer()
                if now != then {
                    Text(now.formatted).foregroundStyle(Water.soft)
                    Image(systemName: "arrow.forward").font(.system(size: 13, weight: .bold)).foregroundStyle(Water.soft)
                }
                MoneyText(then, size: 24, weight: .bold)
                    .foregroundStyle(Water.accent)
                    .accessibilityIdentifier("fix-effect")
            }
            .font(.app(.body, .medium))
            .padding(16)
            .background(Water.card, in: RoundedRectangle(cornerRadius: 20))
        }
    }

    private func left(ignoring: TransactionItem?) -> Money? {
        guard let settings = settingsList.first else { return nil }
        return Ledger.month(
            transactions: transactions, settings: settings, obligations: obligations, decisions: decisions, ignoring: ignoring
        ).picture?.week.left
    }
}

/// The right word for a payment, for this one or for every one from the same shop.
struct CategoryChoices: View {
    @Environment(\.modelContext) private var context
    let item: TransactionItem
    let onPick: (Ledger.Answered) -> Void
    @State private var everyTime: Bool

    init(item: TransactionItem, onPick: @escaping (Ledger.Answered) -> Void) {
        self.item = item
        self.onPick = onPick
        _everyTime = State(initialValue: !item.isInstalment && item.learningKey.map { !$0.isPerson } ?? false)
    }

    var body: some View {
        WaterForm {
            Section {
                AnswerGrid(item: item, current: item.needsReview ? nil : AnswerOption(item.category, item.bucket)) { option in
                    onPick(Ledger.answer(item, with: option, reach: everyTime ? .everyTime : .justThis, context: context))
                }
                if item.learningKey != nil {
                    Toggle(item.counterparty.isEmpty ? "لكل الرسايل اللي مثلها" : "لكل عمليات «\(item.counterparty)»", isOn: $everyTime)
                }
            } footer: {
                if item.learningKey != nil {
                    Text(everyTime ? "يتغير السابق اللي كان بنفس الجواب، والجاي كله." : "تتغير هذي بس.")
                }
            }
            .listRowBackground(Water.card)
        }
        .onWater()
        .navigationTitle("وش هي؟")
    }
}
