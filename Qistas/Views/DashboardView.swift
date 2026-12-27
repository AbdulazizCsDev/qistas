import SwiftUI
import SwiftData
import QistasCore

/// The week first: how much is left of it, and of today. Then which obligations are paid and
/// which are not, by name. The month is last and small.
struct DashboardView: View {
    var openInbox: () -> Void = {}
    @Environment(\.modelContext) private var context
    @Query private var settingsList: [PlanSettings]
    @Query(sort: \ObligationItem.createdAt) private var obligations: [ObligationItem]
    @Query(sort: \GoalItem.priority) private var goals: [GoalItem]
    @Query(sort: \TransactionItem.date, order: .reverse) private var transactions: [TransactionItem]
    @Query(sort: \WeekDecisionItem.decidedAt) private var decisions: [WeekDecisionItem]
    @State private var sheet: Sheet?
    @State private var notice: Notice?

    private enum Sheet: Identifiable {
        case afford
        case weeks
        case obligation(ObligationItem)
        case unmatched

        var id: String {
            switch self {
            case .afford: return "afford"
            case .weeks: return "weeks"
            case .obligation(let item): return "obligation-\(item.stableID)"
            case .unmatched: return "unmatched"
            }
        }
    }

    private struct Notice {
        let id = UUID()
        let text: String
        let undo: @MainActor () -> Void
    }

    private var hasSalary: Bool { (settingsList.first?.salaryHalalas ?? 0) > 0 }

    var body: some View {
        NavigationStack {
            ScrollView {
                if let settings = settingsList.first, hasSalary {
                    content(Ledger.month(transactions: transactions, settings: settings, obligations: obligations, decisions: decisions), settings: settings)
                } else {
                    ContentUnavailableView(
                        "ابدأ بخطتك",
                        systemImage: "slider.horizontal.3",
                        description: Text("من تبويب «الخطة» أدخل راتبك ويوم نزوله والتزاماتك، وبعدها يطلع لك هنا كم تقدر تصرف.")
                    )
                    .padding(.top, 80)
                }
            }
            .navigationTitle("قسطاس")
            .safeAreaInset(edge: .bottom) {
                if let notice {
                    ConfirmationBar(id: notice.id, text: notice.text, undo: notice.undo) { self.notice = nil }
                }
            }
        }
        .onAppear { Ledger.startWeeks(context: context) }
        .onChange(of: hasSalary) { Ledger.startWeeks(context: context) }
    }

    @ViewBuilder
    private func content(_ month: Ledger.Month, settings: PlanSettings) -> some View {
        let questions = Ledger.questions(transactions).count

        VStack(spacing: 14) {
            if let week = month.waiting.first {
                LeftoverCard(week: week, hasOpenMessages: hasOpenMessages(in: week)) { decide(week, $0) }
            }

            WeekCard(month: month, onAfford: { sheet = .afford }, onWeeks: { sheet = .weeks })

            if questions > 0 {
                Button(action: openInbox) {
                    HStack {
                        Label(questions == 1 ? "رسالة تنتظر جوابك" : "رسايل تنتظر جوابك: \(questions)", systemImage: "questionmark.bubble")
                        Spacer()
                        Image(systemName: "chevron.forward").font(.caption)
                    }
                    .font(.subheadline)
                    .padding(12)
                    .frame(minHeight: 44)
                    .background(Color.orange.opacity(0.12), in: RoundedRectangle(cornerRadius: 14))
                }
                .buttonStyle(.plain)
            }

            ObligationsCard(
                month: month,
                obligations: obligations,
                transactions: transactions,
                onOpen: { sheet = .obligation($0) },
                onUnmatched: { sheet = .unmatched }
            )

            monthCard(month, settings: settings)

            if !goals.isEmpty {
                goalsCard(monthlySavings: month.input.plan.savingsTarget)
            }
        }
        .padding()
        .sheet(item: $sheet) { sheet in
            switch sheet {
            case .afford: AffordView(weeks: month.weeks, plan: month.input.plan)
            case .weeks: WeeksView()
            case .obligation(let item): ObligationSheet(obligation: item)
            case .unmatched: UnmatchedPaymentsView()
            }
        }
    }

    private func hasOpenMessages(in week: BudgetWeek) -> Bool {
        transactions.contains { $0.needsReview && $0.date >= week.start && $0.date < week.end }
    }

    private func decide(_ week: BudgetWeek, _ choice: LeftoverChoice) {
        guard let item = Ledger.decide(week, choice, context: context) else { return }
        let amount = Money(halalas: item.amountHalalas).wholeText
        withAnimation {
            notice = Notice(
                text: choice == .savings
                    ? "تمام، حسبت \(amount) من ادخارك. باقي تحوّلها لحساب الادخار من تطبيق البنك."
                    : "تمام، زادت \(amount) على هالأسبوع.",
                undo: { context.delete(item) }
            )
        }
    }

    private func monthCard(_ month: Ledger.Month, settings: PlanSettings) -> some View {
        let saved = month.input.plan.savingsTarget + month.savedFromWeeks
        let withdrawn = Ledger.savingsWithdrawn(transactions: transactions, cycle: month.input.cycle, settings: settings)
        return VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text("لين الراتب").font(.headline)
                Spacer()
                Text("باقي \(counted(month.daysUntilSalary, one: "يوم", two: "يومين", few: "أيام"))")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            }
            amountRow("للصرف، مع هالأسبوع", month.weeks.leftUntilSalary)
            if saved > .zero || withdrawn > .zero {
                amountRow("الادخار", saved)
                if month.savedFromWeeks > .zero {
                    Text("منها \(month.savedFromWeeks.wholeText) من أسابيع زاد فيها معك.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                if withdrawn > .zero {
                    Text("سحبت من الادخار \(withdrawn.wholeText) هالشهر.")
                        .font(.caption)
                        .foregroundStyle(.orange)
                }
            }
        }
        .card()
    }

    private func amountRow(_ title: String, _ amount: Money) -> some View {
        HStack {
            Text(title)
            Spacer()
            Text(amount.wholeText)
                .monospacedDigit()
                .foregroundStyle(amount.isNegative ? .red : .secondary)
        }
        .font(.subheadline)
        .accessibilityElement(children: .combine)
    }

    private func goalsCard(monthlySavings: Money) -> some View {
        let savingsGoals = goals.map {
            SavingsGoal(id: $0.stableID, name: $0.name, target: Money(halalas: $0.targetHalalas), saved: Money(halalas: $0.savedHalalas), priority: $0.priority)
        }
        let projections = Dictionary(
            uniqueKeysWithValues: BudgetEngine.project(goals: savingsGoals, monthlySavings: monthlySavings).map { ($0.id, $0.monthsFromNow) }
        )
        return VStack(alignment: .leading, spacing: 10) {
            Text("الأهداف")
                .font(.headline)
            ForEach(goals) { goal in
                HStack {
                    Text(goal.name)
                    Spacer()
                    Text(goalBadge(projections[goal.stableID] ?? nil))
                        .font(.caption)
                        .padding(.horizontal, 8)
                        .padding(.vertical, 3)
                        .background(.tint.opacity(0.15), in: Capsule())
                }
            }
        }
        .card()
    }

    private func goalBadge(_ months: Int?) -> String {
        guard let months else { return "حدد مبلغ ادخار" }
        switch months {
        case 0: return "جاهز"
        case 1: return "يجهز الشهر الجاي"
        case 2: return "يجهز بعد شهرين"
        default: return "يجهز بعد \(months) شهور"
        }
    }
}
