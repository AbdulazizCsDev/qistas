import SwiftUI
import SwiftData
import QistasCore

/// The main number of the app: what is left of this week.
struct WeekCard: View {
    let month: Ledger.Month
    let onAfford: () -> Void
    let onWeeks: () -> Void

    private var plan: WeekPlan { month.weeks }

    var body: some View {
        if let week = plan.current {
            VStack(spacing: 6) {
                Text("باقي لك هالأسبوع")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                Text(max(week.left, .zero).wholeText)
                    .font(.system(size: 48, weight: .bold, design: .rounded))
                    .monospacedDigit()
                    .minimumScaleFactor(0.6)
                    .lineLimit(1)
                    .foregroundStyle(week.left.isNegative ? .orange : .primary)
                    .contentTransition(.numericText())
                    .accessibilityIdentifier("weekLeft")
                Text(caption(week))
                    .font(.subheadline)
                    .foregroundStyle(week.left.isNegative ? .primary : .secondary)
                    .multilineTextAlignment(.center)

                if !week.left.isNegative {
                    ProgressView(value: fraction(week))
                        .tint(fraction(week) < 0.2 ? .orange : .green)
                        .padding(.vertical, 6)
                        .accessibilityHidden(true)
                    HStack {
                        Text("اليوم")
                        Spacer()
                        Text(today)
                            .monospacedDigit()
                            .foregroundStyle(.secondary)
                            .accessibilityIdentifier("todayLeft")
                    }
                    .font(.subheadline)
                }

                Button(action: onAfford) {
                    Label("أقدر أشتريه؟", systemImage: "questionmark.circle")
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.borderedProminent)
                .controlSize(.large)
                .padding(.top, 8)

                Button("كل أسابيع الشهر", action: onWeeks)
                    .font(.subheadline)
                    .frame(minHeight: 44)
            }
            .padding(.horizontal)
            .padding(.top)
            .padding(.bottom, 4)
            .frame(maxWidth: .infinity)
            .background(.background.secondary, in: RoundedRectangle(cornerRadius: 18))
        }
    }

    private func caption(_ week: BudgetWeek) -> String {
        if plan.leftUntilSalary.isNegative {
            return "صرفت \(plan.leftUntilSalary.magnitude.wholeText) زيادة على اللي يكفيك لين الراتب."
        }
        if week.left.isNegative {
            return "صرفت \(week.left.magnitude.wholeText) زيادة، وتوزعت على الأسابيع الجاية."
        }
        let total = "من \(week.allowance.wholeText) لين \(Day.weekday(week.end, back: 1))"
        guard week.movedIn > .zero else { return total }
        return total + "، منها \(week.movedIn.wholeText) من أسبوع قبله"
    }

    private var today: String {
        plan.leftToday > .zero ? "تقدر تصرف \(plan.leftToday.wholeText)" : "وصلت حد اليوم"
    }

    private func fraction(_ week: BudgetWeek) -> Double {
        guard week.allowance > .zero else { return 0 }
        return min(1, max(0, Double(week.left.halalas) / Double(week.allowance.halalas)))
    }
}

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
                    .font(.headline)
                    .accessibilityIdentifier("leftoverQuestion")
                Text(Day.range(week.start, week.end))
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            Text("وين تبيها تروح؟")
                .font(.subheadline)
            HStack {
                Button { onPick(.savings) } label: {
                    Text("للادخار").frame(maxWidth: .infinity)
                }
                Button { onPick(.nextWeek) } label: {
                    Text("زيدها على هالأسبوع").frame(maxWidth: .infinity)
                }
            }
            .buttonStyle(.bordered)
            .controlSize(.large)
            .lineLimit(1)
            .minimumScaleFactor(0.8)
            if hasOpenMessages {
                Text("فيه رسايل من ذاك الأسبوع ما جاوبت عليها، وممكن يتغير المبلغ. الأحسن تجاوب عليها أول.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
        .card(tint: .accentColor)
    }
}

/// Where this week's number came from, and what became of every other week.
struct WeeksView: View {
    @Environment(\.dismiss) private var dismiss
    @Query private var settingsList: [PlanSettings]
    @Query(sort: \ObligationItem.createdAt) private var obligations: [ObligationItem]
    @Query(sort: \TransactionItem.date, order: .reverse) private var transactions: [TransactionItem]
    @Query(sort: \WeekDecisionItem.decidedAt) private var decisions: [WeekDecisionItem]

    var body: some View {
        NavigationStack {
            List {
                if let settings = settingsList.first {
                    let month = Ledger.month(transactions: transactions, settings: settings, obligations: obligations, decisions: decisions)
                    Section {
                        ForEach(month.weeks.weeks) { row($0) }
                    } footer: {
                        Text("الأسبوع من الأحد للسبت. لو صرفت زيادة في أسبوع، الزيادة تتوزع على الأسابيع اللي بعده.")
                    }
                    Section("من وين جا المبلغ؟") {
                        let extra = month.input.extraIncome.map(\.amount).sum()
                        LabeledContent("الراتب", value: month.input.plan.salary.wholeText)
                        if extra > .zero { LabeledContent("فلوس زيادة وصلتك", value: "+ " + extra.wholeText) }
                        LabeledContent("الالتزامات", value: "− " + month.board.committed.wholeText)
                        LabeledContent("الادخار", value: "− " + month.input.plan.savingsTarget.wholeText)
                        LabeledContent("للصرف لين الراتب الجاي", value: (month.input.plan.salary + extra - month.board.committed - month.input.plan.savingsTarget).wholeText)
                            .fontWeight(.semibold)
                    }
                    .monospacedDigit()
                }
            }
            .navigationTitle("أسابيع الشهر")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("إغلاق") { dismiss() } }
            }
        }
    }

    private func row(_ week: BudgetWeek) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack {
                Text(Day.range(week.start, week.end))
                    .fontWeight(week.state == .current ? .semibold : .regular)
                Spacer()
                Text(week.state == .upcoming ? week.allowance.wholeText : "صرفت \(week.spent.wholeFormatted) من \(week.allowance.wholeText)")
                    .font(.subheadline)
                    .monospacedDigit()
                    .foregroundStyle(.secondary)
            }
            note(week)
        }
        .foregroundStyle(week.state == .upcoming ? .secondary : .primary)
    }

    @ViewBuilder
    private func note(_ week: BudgetWeek) -> some View {
        switch week.state {
        case .upcoming:
            EmptyView()
        case .current:
            Text("هالأسبوع").font(.caption).foregroundStyle(.tint)
        case .waiting(let amount):
            Text("باقي \(amount.wholeText)، تنتظر جوابك في الرئيسية").font(.caption).foregroundStyle(.orange)
        case .spread(let amount):
            if amount.magnitude >= Money(riyals: 1) {
                Text(amount.isNegative ? "زاد صرفك \(amount.magnitude.wholeText)، وتوزعت على اللي بعده" : "باقي \(amount.wholeText)، وتوزعت على اللي بعده")
                    .font(.caption)
                    .foregroundStyle(.secondary)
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
                .font(.caption)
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
