import SwiftUI
import SwiftData
import QistasCore

struct FundSheet: View {
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            FundView { dismiss() }
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) { Button("إغلاق") { dismiss() } }
                }
        }
    }
}

/// "خانة المفاجآت": what is in it, what it paid for, and how much every salary puts in it.
struct FundView: View {
    @Query private var settingsList: [PlanSettings]
    @Query(sort: \ObligationItem.createdAt) private var obligations: [ObligationItem]
    @Query(sort: \TransactionItem.date, order: .reverse) private var transactions: [TransactionItem]
    @Query(sort: \WeekDecisionItem.decidedAt) private var decisions: [WeekDecisionItem]
    var onSaved: () -> Void = {}
    /// Riyals on the slider. nil until it is touched.
    @State private var picked: Double?

    var body: some View {
        ScrollView {
            if let settings = settingsList.first, settings.salaryHalalas > 0 {
                let month = Ledger.month(transactions: transactions, settings: settings, obligations: obligations, decisions: decisions)
                VStack(spacing: 18) {
                    if month.fund.isOpen { inside(month) }
                    setting(month, settings)
                }
                .padding(20)
            } else {
                ContentUnavailableView("اكتب راتبك أول", systemImage: "wallet.pass.fill", description: Text("من «الخطة»، وبعدها تحجز منه للمفاجآت."))
            }
        }
        .foregroundStyle(Water.ink)
        .background(Water.air.ignoresSafeArea())
        .navigationTitle("خانة المفاجآت")
        .navigationBarTitleDisplayMode(.inline)
        .dynamicTypeSize(...DynamicTypeSize.xxLarge)
    }

    // MARK: - What is in it

    private func inside(_ month: Ledger.Month) -> some View {
        let fund = month.fund
        let had = fund.carried + fund.fromThisSalary
        let used = transactions.filter { month.input.cycle.contains($0.date) && $0.cover.fund > .zero }
        return VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 16) {
                Glass(
                    part: had > .zero ? 0.9 * Double(fund.balance.halalas) / Double(had.halalas) : 0, before: 0.9,
                    colors: [Water.fundTop, Water.fundDeep], symbol: "umbrella.fill", radius: 22
                )
                .frame(width: 84, height: 116)
                VStack(alignment: .leading, spacing: 2) {
                    Text("باقي فيها").font(.app(.subheadline, .medium)).foregroundStyle(Water.soft)
                    MoneyText(fund.balance.roundedToRiyal, size: 36, weight: .bold)
                        .foregroundStyle(Water.fund)
                        .accessibilityIdentifier("fundBalance")
                    if fund.carried > .zero {
                        Text("منها \(fund.carried.wholeFormatted) من شهور قبل").font(.app(.footnote)).foregroundStyle(Water.soft)
                    }
                    Text("اللي يبقى يروح للشهر الجاي").font(.app(.footnote)).foregroundStyle(Water.soft)
                }
                Spacer(minLength: 0)
            }
            ForEach(used) { item in
                HStack(spacing: 10) {
                    Image(systemName: Symbols.symbol(for: item)).foregroundStyle(Water.surprise).frame(width: 26)
                    VStack(alignment: .leading, spacing: 0) {
                        Text(item.title).lineLimit(1)
                        Text(Day.name(item.date)).font(.app(.caption)).foregroundStyle(Water.soft)
                    }
                    Spacer(minLength: 4)
                    MoneyText(item.cover.fund, size: 17, weight: .bold)
                }
                .accessibilityElement(children: .combine)
            }
        }
        .padding(18)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Water.card, in: RoundedRectangle(cornerRadius: 26))
    }

    // MARK: - How much

    private func setting(_ month: Ledger.Month, _ settings: PlanSettings) -> some View {
        var without = month.comingPlan
        without.surprises = .zero
        // Up to about a quarter of what the month spends, and always what he set before.
        let spending = max(without.plannedSpending.halalas, 0) / 100 / 50 * 50
        let most = max(50, min(max(500, spending / 4 / 50 * 50), 3000, spending), month.fund.next.halalas / 100)
        // Something to look at before he moves it. Nothing is saved until the button.
        let begin = month.fund.next > .zero ? Double(month.fund.next.halalas) / 100 : Double(max(50, most / 3 / 50 * 50))
        let riyals = min(picked ?? begin, Double(most))
        let amount = Money(riyals: Int(riyals))
        var with = without
        with.surprises = amount
        let was = without.plannedWeek.roundedToRiyal, now = with.plannedWeek.roundedToRiyal
        let isNew = month.fund.next == .zero

        return VStack(spacing: 16) {
            VStack(spacing: 0) {
                Text("كم تحجز لها كل راتب؟").font(.app(size: 17, .semibold))
                MoneyText(amount, size: 54, weight: .bold).foregroundStyle(Water.fund).accessibilityIdentifier("fundAmount")
                Slider(value: Binding(get: { riyals }, set: { picked = $0 }), in: 0...Double(most), step: 50)
                    .tint(Water.fund)
                    .accessibilityLabel("المبلغ كل راتب")
                    .accessibilityIdentifier("fundSlider")
                HStack {
                    Text("0")
                    Spacer()
                    Text(Money(riyals: most).formatted)
                }
                .font(.app(.footnote))
                .foregroundStyle(Water.soft)
                .accessibilityHidden(true)
            }

            VStack(alignment: .leading, spacing: 12) {
                Text("وش يصير لأسبوعك العادي").font(.app(.subheadline, .medium)).foregroundStyle(Water.soft)
                HStack(alignment: .center) {
                    glass("أسبوعك", now, was: was, colors: [Water.top, Water.deep], symbol: "drop.fill", of: was)
                    Spacer()
                    Image(systemName: "arrow.forward").font(.system(size: 20, weight: .bold)).foregroundStyle(Water.fund).accessibilityHidden(true)
                    Spacer()
                    glass("المفاجآت", amount, was: amount, colors: [Water.fundTop, Water.fundDeep], symbol: "umbrella.fill", of: Money(riyals: most))
                }
                .padding(.horizontal, 12)
                Text(amount > .zero ? "أسبوعك أقل بحوالي \((was - now).wholeFormatted)، بس المفاجأة ما تنزّله." : "بدون حجز، المفاجأة تنزل من أسبوعك.")
                    .font(.app(.subheadline, .medium))
            }
            .padding(18)
            .background(Water.card, in: RoundedRectangle(cornerRadius: 26))

            Button(isNew ? "احجزها من الراتب الجاي" : "غيّرها من الراتب الجاي") {
                Ledger.setFund(amount, in: month, settings: settings)
                onSaved()
            }
            .buttonStyle(MainButtonStyle(fill: Water.fundDeep, ink: .white))
            .disabled(amount == month.fund.next || (isNew && amount == .zero))
            .accessibilityIdentifier("fundSave")

            Text(isNew ? "هالشهر ما يتغير فيه شي." : "يبدأ التغيير مع الراتب الجاي، وهالشهر ما يتغير.")
                .font(.app(.footnote)).foregroundStyle(Water.soft)
            if !isNew {
                Button("وقّف الحجز من الراتب الجاي") {
                    Ledger.setFund(.zero, in: month, settings: settings)
                    picked = nil
                }
                .font(.app(.subheadline, .semibold))
                .foregroundStyle(Water.surprise)
                .frame(minHeight: 44)
                .accessibilityIdentifier("fundStop")
            }
        }
    }

    private func glass(_ name: String, _ amount: Money, was: Money, colors: [Color], symbol: String, of most: Money) -> some View {
        func part(_ amount: Money) -> Double { most > .zero ? 0.9 * max(0, min(1, Double(amount.halalas) / Double(most.halalas))) : 0 }
        return VStack(spacing: 4) {
            Glass(part: part(amount), before: was == amount ? nil : part(was), colors: colors, symbol: symbol, radius: 22).frame(width: 96, height: 130)
            Text(name).font(.app(.footnote, .medium)).foregroundStyle(Water.soft)
            HStack(alignment: .lastTextBaseline, spacing: 8) {
                if was != amount { Text(was.formatted).font(.app(size: 14)).strikethrough().foregroundStyle(Water.soft) }
                MoneyText(amount, size: 20, weight: .bold)
            }
        }
        .accessibilityElement(children: .combine)
    }
}
