import SwiftUI
import SwiftData
import QistasCore

/// Asked once for each finished week that has money left.
struct LeftoverCard: View {
    let week: BudgetWeek
    let hasOpenMessages: Bool
    let onPick: (LeftoverChoice) -> Void

    private var amount: Money {
        if case .waiting(let amount) = week.state { return amount } else { return .zero }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            VStack(alignment: .leading, spacing: 2) {
                Text("خلص الأسبوع وباقي معك \(amount.wholeText)")
                    .font(.app(.headline, .semibold))
                    .accessibilityIdentifier("leftoverQuestion")
                Text("\(Day.range(week.start, week.end))، وين تبيها تروح؟")
                    .font(.app(.caption))
                    .foregroundStyle(Water.soft)
            }
            HStack(spacing: 8) {
                choice("للادخار", "banknote.fill", .savings)
                choice("زيدها على هالأسبوع", "drop.fill", .nextWeek)
            }
            if hasOpenMessages {
                Text("فيه رسايل من ذاك الأسبوع ما جاوبت عليها، وممكن يتغير المبلغ. الأحسن تجاوب عليها أول.")
                    .font(.app(.caption))
                    .foregroundStyle(Water.soft)
            }
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Water.card.shadow(.drop(color: .black.opacity(0.07), radius: 8, y: 3)), in: RoundedRectangle(cornerRadius: 22))
    }

    private func choice(_ title: String, _ symbol: String, _ choice: LeftoverChoice) -> some View {
        Button { onPick(choice) } label: {
            VStack(spacing: 6) {
                Image(systemName: symbol).font(.system(size: 20, weight: .medium)).frame(height: 24)
                Text(title)
                    .font(.app(.subheadline, .medium))
                    .lineLimit(1)
                    .minimumScaleFactor(0.75)
            }
            .foregroundStyle(Water.accent)
            .padding(.horizontal, 6)
            .frame(maxWidth: .infinity, minHeight: 68)
            .background(Water.skyLow, in: RoundedRectangle(cornerRadius: 16))
        }
        .buttonStyle(.plain)
        .accessibilityLabel(title)
    }
}

/// Every week of the salary month, and what became of it.
struct WeeksView: View {
    @Query private var settingsList: [PlanSettings]
    @Query(sort: \ObligationItem.createdAt) private var obligations: [ObligationItem]
    @Query(sort: \TransactionItem.date, order: .reverse) private var transactions: [TransactionItem]
    @Query(sort: \WeekDecisionItem.decidedAt) private var decisions: [WeekDecisionItem]

    var body: some View {
        WaterList {
            if let settings = settingsList.first {
                let month = Ledger.month(transactions: transactions, settings: settings, obligations: obligations, decisions: decisions)
                Section {
                    ForEach(month.weeks.weeks) { row($0) }
                } footer: {
                    Text("الأسبوع من الأحد للسبت. لو صرفت زيادة في أسبوع، الزيادة تتوزع على الأسابيع اللي بعده.")
                }
                .listRowBackground(Water.card)
            }
        }
        .onWater()
        .navigationTitle("أسابيع الشهر")
        .navigationBarTitleDisplayMode(.inline)
    }

    private func row(_ week: BudgetWeek) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text(Day.range(week.start, week.end))
                    .fontWeight(week.state == .current ? .semibold : .regular)
                Spacer()
                Text(week.state == .upcoming ? week.allowance.wholeText : "صرفت \(week.spent.wholeFormatted) من \(week.allowance.wholeText)")
                    .font(.app(.subheadline))
                    .monospacedDigit()
                    .foregroundStyle(Water.soft)
            }
            if week.state != .upcoming { level(week) }
            if week.passedOn > .zero {
                Text("غير \(week.passedOn.wholeText) غطّيتها من الأسابيع اللي بعده").font(.app(.caption)).foregroundStyle(Water.surprise)
            }
            note(week)
        }
        .padding(.vertical, 4)
        .foregroundStyle(week.state == .upcoming ? Water.soft : Water.ink)
    }

    /// How much of the week was left, as water.
    private func level(_ week: BudgetWeek) -> some View {
        let part = week.allowance > .zero ? min(1, max(0, Double(week.left.halalas) / Double(week.allowance.halalas))) : 0
        return GeometryReader { space in
            Capsule().fill(Water.line)
                .overlay(alignment: .leading) { Capsule().fill(Water.body).frame(width: space.size.width * part) }
        }
        .frame(height: 8)
        .accessibilityHidden(true)
    }

    @ViewBuilder
    private func note(_ week: BudgetWeek) -> some View {
        switch week.state {
        case .upcoming:
            EmptyView()
        case .current:
            Text("هالأسبوع").font(.app(.caption)).foregroundStyle(.tint)
        case .waiting(let amount):
            Text("باقي \(amount.wholeText)، تنتظر جوابك في صفحة هالأسبوع").font(.app(.caption)).foregroundStyle(Water.warn)
        case .spread(let amount):
            if amount.magnitude >= Money(riyals: 1) {
                Text(amount.isNegative ? "زاد صرفك \(amount.magnitude.wholeText)، وتوزعت على اللي بعده" : "باقي \(amount.wholeText)، وتوزعت على اللي بعده")
                    .font(.app(.caption))
                    .foregroundStyle(Water.soft)
            }
        case .decided(let amount, let choice):
            // A wrong tap can be fixed any time.
            Menu {
                Picker("وين راحت؟", selection: picked(week, choice)) {
                    Text("للادخار").tag(LeftoverChoice.savings)
                    Text("للأسبوع اللي بعده").tag(LeftoverChoice.nextWeek)
                }
            } label: {
                HStack(spacing: 4) {
                    Text(choice == .savings ? "\(amount.wholeText) راحت للادخار" : "\(amount.wholeText) زادت على أسبوع بعده")
                    Image(systemName: "chevron.up.chevron.down")
                }
                .font(.app(.caption))
                .frame(minHeight: 32)
            }
        }
    }

    private func picked(_ week: BudgetWeek, _ choice: LeftoverChoice) -> Binding<LeftoverChoice> {
        Binding(get: { choice }, set: { new in
            for item in decisions where item.decision.speaks(for: week) { item.choiceRaw = new.rawValue }
        })
    }
}
