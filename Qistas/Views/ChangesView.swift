import SwiftUI
import SwiftData
import QistasCore

/// What this week's spending did to the money after it.
struct WeekChanges {
    struct Change {
        var was: Money
        var now: Money
    }

    /// One for each week after this one, until the salary.
    var weeks: [Change]
    var savings: Change

    init(_ month: Ledger.Month) {
        weeks = zip(month.atWeekStart.weeks.filter { $0.state == .upcoming }, month.laterWeeks).map {
            Change(was: $0.allowance.roundedToRiyal, now: $1.allowance.roundedToRiyal)
        }
        func savings(before end: Date) -> Money {
            max(month.input.plan.savingsTarget - month.input.covered(by: .savings, to: end), .zero).roundedToRiyal
        }
        self.savings = Change(was: savings(before: month.weeks.current?.start ?? .distantPast), now: savings(before: .distantFuture))
    }

    static func name(_ index: Int) -> String {
        switch index {
        case 0: return "الجاي"
        case 1: return "اللي بعده"
        default: return "رقم \(index + 1)"
        }
    }
}

/// "وش تغيّر؟" The week from its first amount to what is left now, one step for each thing
/// that moved it, and then what that did to everything else.
struct ChangesView: View {
    @Environment(\.dismiss) private var dismiss
    @Query private var settingsList: [PlanSettings]
    @Query(sort: \ObligationItem.createdAt) private var obligations: [ObligationItem]
    @Query(sort: \TransactionItem.date, order: .reverse) private var transactions: [TransactionItem]
    @Query(sort: \WeekDecisionItem.decidedAt) private var decisions: [WeekDecisionItem]
    @State private var opened: TransactionItem?
    @State private var answered: Ledger.Answered?

    struct Step: Identifiable {
        let id: Int
        var title: String
        var detail: String
        var symbol: String
        var tint: Color
        var was: Money
        var now: Money
        /// A payment whose cover can be changed.
        var item: TransactionItem?
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                if let settings = settingsList.first {
                    let month = Ledger.month(transactions: transactions, settings: settings, obligations: obligations, decisions: decisions)
                    if let picture = month.picture, let week = month.weeks.current {
                        VStack(alignment: .leading, spacing: 24) {
                            timeline(steps(month, picture.week, week), full: picture.week.allowance)
                            rest(month, week)
                            earlier(month, week)
                        }
                        .padding(20)
                    }
                }
            }
            .foregroundStyle(Water.ink)
            .background(Water.air.ignoresSafeArea())
            .navigationTitle("وش تغيّر هالأسبوع؟")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("إغلاق") { dismiss() } }
            }
            .answeredBar($answered)
            .sheet(item: $opened) { CoverSheet(item: $0) { answered = $0 } }
        }
        .dynamicTypeSize(...DynamicTypeSize.xxLarge)
    }

    // MARK: - The week, step by step

    private func steps(_ month: Ledger.Month, _ picture: WeekPicture, _ week: BudgetWeek) -> [Step] {
        var steps: [Step] = []
        var level = Money.zero
        func add(_ title: String, _ detail: String, _ symbol: String, _ tint: Color, by change: Money, item: TransactionItem? = nil) {
            let was = steps.isEmpty ? change : level
            level += change
            steps.append(Step(id: steps.count, title: title, detail: detail, symbol: symbol, tint: tint, was: was, now: level, item: item))
        }

        let moved = week.movedIn.roundedToRiyal
        add("نصيب أسبوعك", start(month, week), "calendar", Water.accent, by: picture.allowance - moved)
        if moved != .zero { add("زادت من أسبوع قبله", "أنت اخترت", "drop.fill", Water.good, by: moved) }

        let items = Ledger.spending(transactions, from: week.start, to: week.end).reversed()
        let apart = items.filter { $0.offWeek > .zero || ($0.bucket != .reimbursement && picture.isBig($0.total)) }
        // Whole riyals, and the ordinary spending takes the difference that rounding makes,
        // so the last step is the number on the home screen.
        let big = apart.map { $0.spent.roundedToRiyal }.sum()
        let ordinary = picture.spent - big
        if ordinary != .zero {
            add(ordinary.isNegative ? "رجع لك" : "مصروفك العادي", apart.isEmpty ? "كل اللي صرفته" : "غير الدفعات الكبيرة", "cart.fill", Water.accent, by: .zero - ordinary)
        }
        for item in apart {
            let total = item.total.roundedToRiyal
            let canChange = Ledger.canCover(item, in: month) ? item : nil
            add(item.title, Day.name(item.date), Symbols.symbol(for: item), Water.surpriseFill, by: .zero - total, item: canChange)
            if item.offWeek > .zero {
                add("غطّيتها أنت", item.coverText, "arrow.left.arrow.right", Water.good, by: total - item.spent.roundedToRiyal)
            }
        }
        return steps
    }

    /// Why this week began where it did, when the one before it went over.
    private func start(_ month: Ledger.Month, _ week: BudgetWeek) -> String {
        let day = Day.name(week.start)
        guard let index = month.weeks.currentIndex, index > 0,
              case .spread(let amount) = month.weeks.weeks[index - 1].state, amount <= Money(riyals: -1) else { return day }
        return "\(day)، بعد ما زاد صرف الأسبوع اللي قبله \(amount.magnitude.wholeFormatted)"
    }

    private func timeline(_ steps: [Step], full: Money) -> some View {
        let most = max(steps.map { max($0.was, $0.now) }.max() ?? full, Money(riyals: 1))
        return VStack(spacing: 0) {
            ForEach(steps) { step in
                HStack(alignment: .top, spacing: 14) {
                    VStack(spacing: 0) {
                        Image(systemName: step.symbol)
                            .font(.system(size: 17, weight: .semibold))
                            .foregroundStyle(step.id == 0 || step.tint == Water.accent ? step.tint : .white)
                            .frame(width: 42, height: 42)
                            .background(step.id == 0 || step.tint == Water.accent ? Water.drop : step.tint, in: Circle())
                            .shadow(color: .black.opacity(0.08), radius: 4, y: 2)
                        if step.id < steps.count - 1 {
                            Rectangle().fill(Water.line).frame(width: 2.5).frame(maxHeight: .infinity)
                        }
                    }
                    .accessibilityHidden(true)
                    VStack(alignment: .leading, spacing: 8) {
                        HStack(alignment: .top) {
                            VStack(alignment: .leading, spacing: 0) {
                                Text(step.title).font(.app(size: 16, .semibold)).lineLimit(1)
                                Text(step.detail).font(.app(.footnote)).foregroundStyle(Water.soft).lineLimit(2)
                            }
                            Spacer(minLength: 6)
                            if step.id > 0 { amount(step.now - step.was, step) }
                        }
                        bar(step, most)
                        if let item = step.item {
                            Button { opened = item } label: {
                                Text(item.offWeek > .zero ? "غيّر من وين تتغطى" : "غطّها من مكان ثاني")
                                    .font(.app(.footnote, .semibold))
                                    .foregroundStyle(Water.accent)
                                    .frame(minHeight: 32)
                                    .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                            .accessibilityIdentifier("change-\(item.total.wholeFormatted)")
                        }
                    }
                    .padding(.bottom, step.id < steps.count - 1 ? (step.item == nil ? 20 : 10) : 0)
                }
                .fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    private func amount(_ change: Money, _ step: Step) -> some View {
        let up = change > .zero
        return HStack(spacing: 2) {
            MoneyText(change.magnitude, size: 18, weight: .bold)
            Text(up ? "+" : "−").font(.app(size: 18, .bold)).accessibilityHidden(true)
        }
        .foregroundStyle(up ? Water.good : step.tint == Water.surpriseFill ? Water.surprise : Water.soft)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(up ? "زاد" : "نقص") \(change.magnitude.formatted) ر.س")
    }

    /// What was there, what left it or came back, and what stands after it.
    private func bar(_ step: Step, _ most: Money) -> some View {
        func part(_ amount: Money) -> Double { max(0, min(1, Double(amount.halalas) / Double(most.halalas))) }
        let wentUp = step.now > step.was
        return GeometryReader { space in
            ZStack(alignment: .leading) {
                Capsule().fill(Water.card.opacity(0.6))
                Capsule().fill(wentUp ? Water.good.opacity(0.4) : Water.surpriseSoft)
                    .frame(width: space.size.width * part(max(step.was, step.now)))
                Capsule().fill(Water.body).frame(width: space.size.width * part(min(step.was, step.now)))
                Group {
                    if step.now.isNegative {
                        Text("زيادة \(step.now.magnitude.formatted)").font(.app(size: 14, .bold)).foregroundStyle(Water.warn)
                    } else {
                        // White on the water when the number fits in it.
                        MoneyText(step.now, size: 14.5, weight: .bold)
                            .foregroundStyle(space.size.width * part(min(step.was, step.now)) > 74 ? .white : Water.ink)
                    }
                }
                .padding(.horizontal, 12)
            }
        }
        .frame(height: 26)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(step.now.isNegative ? "زيادة \(step.now.magnitude.formatted) ر.س" : "صار \(step.now.formatted) ر.س")
        .accessibilityIdentifier("step-\(step.id)")
    }

    // MARK: - Everything else

    private struct Line: Identifiable {
        var name: String
        var symbol: String
        var color: Color
        var was: Money
        var now: Money
        var id: String { name }
    }

    private func rest(_ month: Ledger.Month, _ week: BudgetWeek) -> some View {
        let changes = WeekChanges(month)
        var lines = changes.weeks.enumerated().map { index, change in
            Line(name: index == 0 ? "الأسبوع الجاي" : WeekChanges.name(index), symbol: "calendar", color: Water.later, was: change.was, now: change.now)
        }
        lines.append(Line(name: "ادخار الشهر", symbol: "banknote.fill", color: Water.savings, was: changes.savings.was, now: changes.savings.now))
        let fromFund = transactions.filter { $0.date >= week.start && $0.date < week.end }.map(\.cover.fund).sum()
        lines.append(Line(
            name: "المفاجآت", symbol: "umbrella.fill", color: Water.fund,
            was: (month.fund.balance + fromFund).roundedToRiyal, now: month.fund.balance.roundedToRiyal
        ))
        let changed = lines.filter { $0.was != $0.now }
        return VStack(alignment: .leading, spacing: 12) {
            if changed.isEmpty {
                Label("أسابيعك الجاية وادخارك ما تغيّروا", systemImage: "checkmark.circle.fill")
                    .font(.app(.subheadline, .medium))
                    .foregroundStyle(Water.good)
                    .accessibilityIdentifier("nothingElseChanged")
            } else {
                Text("وعشان كذا تغيّرت").font(.app(.subheadline, .medium)).foregroundStyle(Water.soft)
                ForEach(changed) { line in
                    HStack(spacing: 10) {
                        Image(systemName: line.symbol).font(.system(size: 18)).foregroundStyle(line.color).frame(width: 26)
                        Text(line.name).font(.app(size: 16, .medium))
                        Spacer(minLength: 4)
                        Text(line.was.formatted).font(.app(size: 15)).strikethrough().foregroundStyle(Water.soft)
                        MoneyText(line.now, size: 21, weight: .bold)
                    }
                    .frame(minHeight: 34)
                    .accessibilityElement(children: .ignore)
                    .accessibilityLabel("\(line.name) كان \(line.was.formatted) وصار \(line.now.formatted) ر.س")
                    .accessibilityAddTraits(.isStaticText)
                    .accessibilityIdentifier("changed-\(line.name)")
                }
            }
        }
        .padding(18)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Water.card, in: RoundedRectangle(cornerRadius: 24))
    }

    /// Covered payments of the weeks before, so none of them is forgotten.
    @ViewBuilder
    private func earlier(_ month: Ledger.Month, _ week: BudgetWeek) -> some View {
        let items = Ledger.spending(transactions, from: month.input.cycle.start, to: week.start).filter { $0.offWeek > .zero }
        if !items.isEmpty {
            VStack(alignment: .leading, spacing: 12) {
                Text("وغطّيت قبل هالأسبوع").font(.app(.subheadline, .medium)).foregroundStyle(Water.soft)
                ForEach(items) { item in
                    Button { opened = item } label: { TransactionRow(item: item) }.buttonStyle(.plain)
                }
            }
            .padding(18)
            .background(Water.card, in: RoundedRectangle(cornerRadius: 24))
        }
    }
}

/// Every payment of the month that later weeks or savings carry.
struct CoveredView: View {
    let month: Ledger.Month
    @Query(sort: \TransactionItem.date, order: .reverse) private var transactions: [TransactionItem]
    @State private var opened: TransactionItem?
    @State private var answered: Ledger.Answered?

    var body: some View {
        let cycle = month.input.cycle
        let items = Ledger.spending(transactions, from: cycle.start, to: cycle.end).filter { $0.offWeek > $0.cover.fund }
        WaterList {
            Section {
                ForEach(items) { item in
                    Button { opened = item } label: { TransactionRow(item: item) }.foregroundStyle(Water.ink)
                }
            } footer: {
                Text("دفعات شلتها من أسبوعها، واخترت من وين تتغطى. اضغط وحدة لو تبي تغيّرها.")
            }
            .listRowBackground(Water.card)
        }
        .onWater()
        .navigationTitle("غطّيته")
        .answeredBar($answered)
        .sheet(item: $opened) { CoverSheet(item: $0) { answered = $0 } }
    }
}
