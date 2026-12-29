import SwiftUI
import SwiftData
import QistasCore

/// "من وين جا الباقي؟" The salary runs down like water, and every branch that leaves it is
/// as wide as its money. What reaches the bottom is this week. Any branch opens what is in it.
struct SourceView: View {
    @Environment(\.dismiss) private var dismiss
    @Query private var settingsList: [PlanSettings]
    @Query(sort: \ObligationItem.createdAt) private var obligations: [ObligationItem]
    @Query(sort: \TransactionItem.date, order: .reverse) private var transactions: [TransactionItem]
    @Query(sort: \WeekDecisionItem.decidedAt) private var decisions: [WeekDecisionItem]

    enum Place: String, Hashable {
        case income, obligations, savings, surprises, covered, before, waiting, later, week
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                if let settings = settingsList.first {
                    let month = Ledger.month(transactions: transactions, settings: settings, obligations: obligations, decisions: decisions)
                    if let picture = month.picture {
                        VStack(spacing: 16) {
                            RiverMap(picture: picture)
                            if picture.later.isNegative {
                                Label("صرفت \(picture.later.magnitude.wholeText) زيادة على اللي يكفيك لين الراتب.", systemImage: "exclamationmark.circle.fill")
                                    .font(.app(.subheadline, .medium))
                                    .foregroundStyle(Water.warn)
                            }
                            Label("اضغط أي فرع وتطلع لك دفعاته", systemImage: "hand.tap.fill")
                                .font(.app(.subheadline, .medium))
                                .foregroundStyle(Water.soft)
                        }
                        .padding(.vertical, 12)
                        .navigationDestination(for: Place.self) { destination($0, month) }
                    }
                }
            }
            .background(Water.air.ignoresSafeArea())
            .navigationTitle("من وين جا الباقي؟")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("إغلاق") { dismiss() } }
            }
        }
    }

    @ViewBuilder
    private func destination(_ place: Place, _ month: Ledger.Month) -> some View {
        let cycle = month.input.cycle
        let week = month.weeks.current
        switch place {
        case .income: IncomeView(month: month)
        case .obligations: ObligationsBoard().navigationTitle("التزاماتك").navigationBarTitleDisplayMode(.inline)
        case .savings: SavingsView(month: month)
        case .surprises: FundView()
        case .covered: CoveredView(month: month)
        case .before: SpendingView(span: SpendingSpan(title: "صرفته قبل هالأسبوع", start: cycle.start, end: week?.start ?? cycle.end))
        case .waiting, .later: WeeksView()
        case .week: SpendingView(span: SpendingSpan(title: "هالأسبوع", start: week?.start ?? cycle.start, end: week?.end ?? cycle.end))
        }
    }
}

private struct RiverMap: View {
    let picture: MonthPicture

    private struct Branch: Identifiable {
        var place: SourceView.Place
        var title: String
        var symbol: String
        var amount: Money
        var color: Color
        var toRight: Bool
        // Filled in by the layout.
        var width: CGFloat = 0
        var x: CGFloat = 0
        var y: CGFloat = 0

        var id: SourceView.Place { place }
    }

    private struct Layout {
        var branches: [Branch]
        var trunk: (left: CGFloat, right: CGFloat)
        var stream: (x: CGFloat, width: CGFloat)
        var glassTop: CGFloat
    }

    private static let sourceHeight: CGFloat = 60
    private static let glassHeight: CGFloat = 152

    /// Branches leave the river from its two edges in turn, so they never cross.
    private func layout(_ width: CGFloat) -> Layout {
        let parts = [
            Branch(place: .obligations, title: "التزاماتك", symbol: "house.fill", amount: picture.obligations, color: Water.obligation, toRight: true),
            Branch(place: .savings, title: "ادخارك", symbol: "banknote.fill", amount: picture.savings, color: Water.savings, toRight: false),
            Branch(place: .surprises, title: "المفاجآت", symbol: "umbrella.fill", amount: picture.surprises, color: Water.fundTop, toRight: false),
            Branch(place: .covered, title: "غطّيته", symbol: "arrow.left.arrow.right", amount: picture.covered, color: Water.surpriseFill, toRight: true),
            Branch(place: .before, title: "صرفته قبل", symbol: "clock.arrow.circlepath", amount: picture.spentBefore, color: Water.before, toRight: true),
            Branch(place: .later, title: "أسابيع جاية", symbol: "calendar", amount: picture.later, color: Water.later, toRight: false),
            Branch(place: .waiting, title: "تنتظر جوابك", symbol: "questionmark", amount: picture.waiting, color: Water.warn, toRight: true),
        ].filter { $0.amount > .zero }
        let weekAmount = picture.week.spent + max(picture.week.left, .zero)
        let all = max((parts.map(\.amount).sum() + max(weekAmount, .zero)).halalas, 1)
        let full: CGFloat = width * 0.44
        func thick(_ amount: Money) -> CGFloat { max(3, full * CGFloat(max(amount.halalas, 0)) / CGFloat(all)) }

        let stream = thick(weekAmount)
        let total = parts.map { thick($0.amount) }.reduce(stream, +)
        var left = (width - total) / 2, right = (width + total) / 2
        let trunk = (left, right)
        var next: (right: CGFloat, left: CGFloat) = (Self.sourceHeight + 24, Self.sourceHeight + 84)
        var placed: [Branch] = []
        for var branch in parts {
            branch.width = thick(branch.amount)
            let half = max(branch.width / 2, 21)
            if branch.toRight {
                branch.x = right - branch.width / 2
                right -= branch.width
                branch.y = max(next.right + half, Self.sourceHeight + branch.width / 2 + 24)
                next.right = branch.y + half + 66
            } else {
                branch.x = left + branch.width / 2
                left += branch.width
                branch.y = max(next.left + half, Self.sourceHeight + branch.width / 2 + 24)
                next.left = branch.y + half + 66
            }
            placed.append(branch)
        }
        let bottom = placed.map { $0.y + max($0.width / 2, 21) + 52 }.max() ?? Self.sourceHeight
        return Layout(branches: placed, trunk: trunk, stream: ((left + right) / 2, right - left), glassTop: bottom + 26)
    }

    var body: some View {
        // The height does not depend on the width by much, so it is measured on a common one.
        let height = layout(393).glassTop + Self.glassHeight
        GeometryReader { space in
            let width = space.size.width
            let map = layout(width)
            ZStack(alignment: .topLeading) {
                Rectangle().fill(Water.top)
                    .frame(width: map.stream.width, height: map.glassTop - Self.sourceHeight + 40)
                    .offset(x: map.stream.x - map.stream.width / 2, y: Self.sourceHeight - 8)
                ForEach(map.branches.reversed()) { branch in
                    River(x: branch.x, from: Self.sourceHeight - 8, to: branch.y, width: branch.width, toRight: branch.toRight)
                        .stroke(branch.color, lineWidth: branch.width + 0.5)
                }
                source(map, width)
                ForEach(map.branches) { label($0, width) }
                glass(stream: (map.stream.x - 24, map.stream.width)).frame(width: width - 48, height: Self.glassHeight).offset(x: 24, y: map.glassTop)
            }
            .frame(width: width, height: height, alignment: .topLeading)
        }
        .frame(height: height)
        // Places are worked out from the left edge. The words turn back to right to left.
        .environment(\.layoutDirection, .leftToRight)
        .clipped()
    }

    private func source(_ map: Layout, _ width: CGFloat) -> some View {
        NavigationLink(value: SourceView.Place.income) {
            HStack(spacing: 10) {
                Image(systemName: "wallet.pass.fill").font(.system(size: 20))
                Text(picture.extra > .zero || picture.carried != .zero ? "دخلك" : "راتبك").font(.app(.body, .medium))
                MoneyText(picture.income, size: 21, weight: .bold)
            }
            .foregroundStyle(Water.sky)
            .padding(.horizontal, 18)
            .frame(minWidth: map.trunk.right - map.trunk.left + 28, minHeight: Self.sourceHeight)
            .background(Water.ink, in: RoundedRectangle(cornerRadius: 22))
            .environment(\.layoutDirection, .rightToLeft)
        }
        .buttonStyle(.plain)
        .frame(width: width)
        .accessibilityIdentifier("source-income")
    }

    private func label(_ branch: Branch, _ width: CGFloat) -> some View {
        let half = max(branch.width / 2, 21)
        return NavigationLink(value: branch.place) {
            VStack(alignment: branch.toRight ? .trailing : .leading, spacing: 0) {
                IconCircle(symbol: branch.symbol, tint: branch.color, size: 42)
                    .frame(height: half * 2)
                Text(branch.title).font(.app(size: 14.5, .medium)).foregroundStyle(Water.soft)
                    .padding(.top, 3)
                MoneyText(branch.amount, size: 19, weight: .bold).foregroundStyle(Water.ink)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .dynamicTypeSize(...DynamicTypeSize.large)
        .padding(.horizontal, 16)
        .frame(width: width, alignment: branch.toRight ? .trailing : .leading)
        .offset(y: branch.y - half)
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isButton)
        .accessibilityIdentifier("source-\(branch.place.rawValue)")
    }

    private func glass(stream: (x: CGFloat, width: CGFloat)) -> some View {
        let week = picture.week
        let part = week.allowance > .zero ? min(1, max(0, Double(week.left.halalas) / Double(week.allowance.halalas))) : 0
        // Room for the words above the water and in it, whatever the amounts.
        let water = 66 + (Self.glassHeight - 66 - 62) * part
        return NavigationLink(value: SourceView.Place.week) {
            VStack(spacing: 0) {
                HStack(alignment: .top) {
                    small("هالأسبوع", week.allowance, .leading)
                    Spacer()
                    small("صرفت", week.spent, .trailing)
                }
                .padding(.horizontal, 20)
                .padding(.top, 10)
                Spacer(minLength: 0)
                HStack {
                    Text(week.left.isNegative ? "صرفت زيادة" : "باقي لك").font(.app(size: 17.5, .medium))
                    Spacer()
                    MoneyText(week.left.magnitude, size: 40, weight: .bold)
                }
                .foregroundStyle(.white)
                .padding(.horizontal, 20)
                .frame(height: 62)
            }
            .environment(\.layoutDirection, .rightToLeft)
            .background(alignment: .topLeading) {
                Rectangle().fill(Water.top)
                    .frame(width: stream.width, height: Self.glassHeight - water + 8)
                    .offset(x: stream.x - stream.width / 2)
            }
            .background(alignment: .bottom) {
                Wave(phase: 1, height: 3, count: 1.5).fill(week.left.isNegative ? Water.dry : Water.body).frame(height: water)
            }
            .background(Water.card)
            .clipShape(RoundedRectangle(cornerRadius: 26))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .dynamicTypeSize(...DynamicTypeSize.large)
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isButton)
        .accessibilityIdentifier("source-week")
    }

    private func small(_ title: String, _ amount: Money, _ side: HorizontalAlignment) -> some View {
        VStack(alignment: side, spacing: 0) {
            Text(title).font(.app(size: 14, .medium)).foregroundStyle(Water.soft)
            MoneyText(amount, size: 18, weight: .bold).foregroundStyle(Water.ink)
        }
    }
}

/// Straight down, then round to the side and off the screen.
private struct River: Shape {
    var x: CGFloat
    var from: CGFloat
    var to: CGFloat
    var width: CGFloat
    var toRight: Bool
    var layoutDirectionBehavior: LayoutDirectionBehavior { .fixed }

    func path(in rect: CGRect) -> Path {
        let radius = min(width / 2 + 16, max(to - from, 1))
        let end = toRight ? rect.maxX + 6 : rect.minX - 6
        var path = Path()
        path.move(to: CGPoint(x: x, y: from))
        path.addLine(to: CGPoint(x: x, y: to - radius))
        path.addArc(tangent1End: CGPoint(x: x, y: to), tangent2End: CGPoint(x: end, y: to), radius: radius)
        path.addLine(to: CGPoint(x: end, y: to))
        return path
    }
}

/// The salary, and any other money that came in.
private struct IncomeView: View {
    let month: Ledger.Month
    @Query(sort: \TransactionItem.date, order: .reverse) private var transactions: [TransactionItem]
    @Query private var settingsList: [PlanSettings]
    @State private var opened: TransactionItem?
    @State private var answered: Ledger.Answered?

    var body: some View {
        let salaries = Ledger.salaries(transactions, settings: settingsList.first)
        let extra = transactions.filter { item in
            guard item.bucket == .income, month.input.cycle.contains(item.date) else { return false }
            return !(item.salaryPayment.map { salaries.isSalary($0) } ?? false)
        }
        WaterList {
            Section {
                AmountRow(symbol: "wallet.pass.fill", title: "الراتب", amount: month.input.plan.salary)
                if let carried = month.picture?.carried, carried != .zero {
                    AmountRow(symbol: "calendar", title: "باقي من الشهر اللي قبله", amount: carried)
                }
            } footer: {
                Text("الراتب يتحدث من رسالته، وتقدر تعدله من «الخطة».")
            }
            .listRowBackground(Water.card)
            if !extra.isEmpty {
                Section("فلوس زيادة وصلتك") {
                    ForEach(extra) { item in
                        Button { opened = item } label: { TransactionRow(item: item) }.foregroundStyle(Water.ink)
                    }
                }
                .listRowBackground(Water.card)
            }
        }
        .onWater()
        .navigationTitle("دخلك")
        .answeredBar($answered)
        .sheet(item: $opened) { MessageDetailView(item: $0) { answered = $0 } }
    }
}

/// What is set aside for saving, and the goals it goes to.
private struct SavingsView: View {
    let month: Ledger.Month
    @Query private var settingsList: [PlanSettings]
    @Query(sort: \GoalItem.priority) private var goals: [GoalItem]
    @Query(sort: \TransactionItem.date, order: .reverse) private var transactions: [TransactionItem]

    var body: some View {
        let target = month.input.plan.savingsTarget
        let paid = month.input.covered(by: .savings)
        let fromWeeks = (month.picture?.savings ?? target) - max(target - paid, .zero).roundedToRiyal
        WaterList {
            Section {
                AmountRow(symbol: "banknote.fill", title: "ادخار الشهر", amount: target.roundedToRiyal)
                if paid > .zero {
                    AmountRow(symbol: "arrow.left.arrow.right", title: "غطّى دفعات هالشهر", amount: .zero - paid.roundedToRiyal)
                }
                if fromWeeks > .zero {
                    AmountRow(symbol: "drop.fill", title: "من أسابيع زاد فيها معك", amount: fromWeeks)
                }
                if let settings = settingsList.first {
                    let withdrawn = Ledger.savingsWithdrawn(transactions: transactions, cycle: month.input.cycle, settings: settings)
                    if withdrawn > .zero {
                        AmountRow(symbol: "arrow.uturn.backward", title: "سحبت منه هالشهر", amount: withdrawn.roundedToRiyal)
                    }
                }
            } footer: {
                Text("هذا حساب بس. تحويل المبلغ لحساب الادخار عليك من تطبيق البنك.")
            }
            .listRowBackground(Water.card)
            if !goals.isEmpty {
                Section("الأهداف") {
                    ForEach(goals) { goal in
                        LabeledContent {
                            Text(ready(goal)).font(.app(.footnote, .medium)).foregroundStyle(Water.accent)
                        } label: {
                            Label(goal.name, systemImage: Symbols.symbol(goal.name, fallback: "star.fill"))
                        }
                    }
                }
                .listRowBackground(Water.card)
            }
        }
        .onWater()
        .navigationTitle("ادخارك")
    }

    private func ready(_ goal: GoalItem) -> String {
        let all = goals.map {
            SavingsGoal(id: $0.stableID, name: $0.name, target: Money(halalas: $0.targetHalalas), saved: Money(halalas: $0.savedHalalas), priority: $0.priority)
        }
        let months = BudgetEngine.project(goals: all, monthlySavings: month.input.plan.savingsTarget).first { $0.id == goal.stableID }?.monthsFromNow
        switch months {
        case nil: return "حدد مبلغ ادخار"
        case 0: return "جاهز"
        case 1: return "يجهز الشهر الجاي"
        case 2: return "يجهز بعد شهرين"
        case let months?: return "يجهز بعد \(counted(months, one: "شهر", two: "شهرين", few: "شهور"))"
        }
    }
}

struct AmountRow: View {
    let symbol: String
    let title: String
    let amount: Money

    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: symbol).foregroundStyle(Water.accent).frame(width: 26).accessibilityHidden(true)
            Text(title)
            Spacer()
            MoneyText(amount, size: 17)
        }
        .foregroundStyle(Water.ink)
        .frame(minHeight: 36)
        .accessibilityElement(children: .combine)
    }
}
