import SwiftUI
import SwiftData
import QistasCore

struct DashboardView: View {
    @Environment(\.modelContext) private var context
    @Query private var settingsList: [PlanSettings]
    @Query(sort: \ObligationItem.createdAt) private var obligations: [ObligationItem]
    @Query(sort: \GoalItem.priority) private var goals: [GoalItem]
    @Query(sort: \TransactionItem.date, order: .reverse) private var transactions: [TransactionItem]
    @State private var showAfford = false

    var body: some View {
        NavigationStack {
            ScrollView {
                if let settings = settingsList.first, settings.salaryHalalas > 0 {
                    content(settings)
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
        }
    }

    @ViewBuilder
    private func content(_ settings: PlanSettings) -> some View {
        let now = Date()
        let cycle = PayCycle.containing(now, payday: settings.payday)
        let plan = Ledger.plan(settings: settings, obligations: obligations)
        let activity = Ledger.activity(transactions: transactions, cycle: cycle)
        let snapshot = BudgetEngine.snapshot(plan: plan, activity: activity, cycle: cycle, today: now)
        let pending = transactions.filter { $0.needsReview && cycle.contains($0.date) }
        let withdrawn = Ledger.savingsWithdrawn(transactions: transactions, cycle: cycle, settings: settings)

        VStack(spacing: 14) {
            headline(snapshot: snapshot)

            ForEach(pending) { item in
                ReviewCard(item: item)
            }

            monthCard(snapshot: snapshot, plan: plan, activity: activity, withdrawn: withdrawn)

            if !goals.isEmpty {
                goalsCard(plan: plan)
            }
        }
        .padding()
        .sheet(isPresented: $showAfford) {
            AffordView(snapshot: snapshot, plan: plan)
        }
    }

    /// One number that matters, and one line under it.
    private func headline(snapshot: BudgetSnapshot) -> some View {
        VStack(spacing: 6) {
            Text("تقدر تصرف على الرغبات")
                .font(.subheadline)
                .foregroundStyle(.secondary)
            Text(snapshot.availableForWishes.wholeText)
                .font(.system(size: 40, weight: .bold, design: .rounded))
                .monospacedDigit()
                .foregroundStyle(snapshot.availableForWishes.isNegative ? .red : .green)
            Text(snapshot.availableForWishes.isNegative
                 ? "صرفت أكثر من خطتك لهالشهر"
                 : "لين الراتب، بعد ما تحسب كل شي ثاني")
                .font(.caption)
                .foregroundStyle(.secondary)
            Button {
                showAfford = true
            } label: {
                Label("أقدر أشتريه؟", systemImage: "questionmark.circle")
                    .frame(maxWidth: .infinity)
            }
            .buttonStyle(.borderedProminent)
            .padding(.top, 6)
        }
        .padding()
        .frame(maxWidth: .infinity)
        .background(.background.secondary, in: RoundedRectangle(cornerRadius: 18))
    }

    /// Where this month stands, every line in the same "X من Y" shape.
    private func monthCard(snapshot: BudgetSnapshot, plan: BudgetPlan, activity: CycleActivity, withdrawn: Money) -> some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                Text("هالشهر")
                    .font(.headline)
                Spacer()
                Text("باقي \(snapshot.daysRemaining) يوم على الراتب")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            BudgetLine(
                title: "المصروف اليومي",
                systemImage: "cart",
                spent: activity.dailySpent,
                budget: plan.dailyBudget,
                note: snapshot.dailyOverspend > .zero
                    ? "تجاوزته بـ \(snapshot.dailyOverspend.wholeText)، وانخصمت من الرغبات."
                    : "تقدر تصرف اليوم \(snapshot.todayAllowance.wholeText).",
                noteIsWarning: snapshot.dailyOverspend > .zero
            )

            if plan.plannedObligations > .zero || snapshot.obligationsPaid > .zero {
                BudgetLine(
                    title: "الالتزامات",
                    systemImage: "lock",
                    spent: snapshot.obligationsPaid,
                    budget: snapshot.committed,
                    verb: "دفعت"
                )
            }

            if plan.savingsTarget > .zero || withdrawn > .zero {
                HStack {
                    Label("الادخار", systemImage: "banknote")
                        .font(.subheadline)
                    Spacer()
                    Text("\(plan.savingsTarget.wholeText) محجوزة")
                        .font(.subheadline)
                        .monospacedDigit()
                        .foregroundStyle(.secondary)
                }
                if withdrawn > .zero {
                    Text("سحبت من الادخار \(withdrawn.wholeText) هالشهر.")
                        .font(.caption)
                        .foregroundStyle(.orange)
                }
            }
        }
        .padding(12)
        .background(.background.secondary, in: RoundedRectangle(cornerRadius: 14))
    }

    private func goalsCard(plan: BudgetPlan) -> some View {
        let savingsGoals = goals.map {
            SavingsGoal(id: $0.stableID, name: $0.name, target: Money(halalas: $0.targetHalalas), saved: Money(halalas: $0.savedHalalas), priority: $0.priority)
        }
        let projections = Dictionary(
            uniqueKeysWithValues: BudgetEngine.project(goals: savingsGoals, monthlySavings: plan.savingsTarget).map { ($0.id, $0.monthsFromNow) }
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
        .padding(12)
        .background(.background.secondary, in: RoundedRectangle(cornerRadius: 14))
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

/// Asks what an incoming or outgoing transfer was, then remembers the answer.
struct ReviewCard: View {
    @Environment(\.modelContext) private var context
    let item: TransactionItem

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(question)
                .font(.subheadline)
            ScrollView(.horizontal, showsIndicators: false) {
                HStack {
                    ForEach(options) { option in
                        Button(option.title) { option.action() }
                            .buttonStyle(.bordered)
                            .font(.caption)
                    }
                }
            }
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color.orange.opacity(0.12), in: RoundedRectangle(cornerRadius: 14))
    }

    private var question: String {
        switch item.kind {
        case .incomingTransfer:
            return item.counterparty.isEmpty
                ? "وصلك \(item.amount.riyalText). وش هي؟"
                : "وصلك \(item.amount.riyalText) من \(item.counterparty). وش هي؟"
        case .outgoingTransfer:
            return item.counterparty.isEmpty
                ? "حوّلت \(item.total.riyalText). وش هي؟"
                : "حوّلت \(item.total.riyalText) لـ\(item.counterparty). وش هي؟"
        default: return "\(item.kind.arabicName): \(item.rawText.prefix(60))"
        }
    }

    struct Option: Identifiable {
        let title: String
        let action: () -> Void
        var id: String { title }
    }

    private var options: [Option] {
        switch item.kind {
        case .incomingTransfer:
            return [
                Option(title: "قسمة فاتورة") { set(.reimbursement, "قسمة فاتورة") },
                Option(title: "أمانة أسدد عنها") { Ledger.markAsTrust(item, context: context) },
                Option(title: "دخل") { set(.income, "دخل إضافي") },
            ]
        case .outgoingTransfer:
            return [
                Option(title: "مصروف") { set(.daily, "حوالات") },
                Option(title: "التزام") { set(.obligation, "حوالات ثابتة") },
                Option(title: "رغبة") { set(.wish, "رغبات") },
                Option(title: "أمانة") { set(.ignored, "أمانة") },
            ]
        default:
            return [Option(title: "تجاهل") { set(.ignored, item.category) }]
        }
    }

    private func set(_ bucket: Bucket, _ category: String) {
        item.bucket = bucket
        item.category = category
        item.needsReview = false
    }
}
