import SwiftUI
import SwiftData
import QistasCore

/// "من وين نغطيها؟" on its own, from the home screen.
struct CoverSheet: View {
    @Environment(\.dismiss) private var dismiss
    let item: TransactionItem
    let onDone: (Ledger.Answered) -> Void

    var body: some View {
        NavigationStack {
            CoverView(item: item) { result in
                dismiss()
                onDone(result)
            }
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("إغلاق") { dismiss() } }
            }
        }
    }
}

/// Each place a payment can be taken from, as a glass that shows what it takes from it. Every
/// number is there before anything is chosen.
struct CoverView: View {
    @Query private var settingsList: [PlanSettings]
    @Query(sort: \ObligationItem.createdAt) private var obligations: [ObligationItem]
    @Query(sort: \TransactionItem.date, order: .reverse) private var transactions: [TransactionItem]
    @Query(sort: \WeekDecisionItem.decidedAt) private var decisions: [WeekDecisionItem]
    let item: TransactionItem
    let onDone: (Ledger.Answered) -> Void
    @State private var picked: (rest: CoverSource, usesFund: Bool)?
    @State private var openFund = false

    var body: some View {
        ScrollView {
            if let settings = settingsList.first {
                let options = CoverOptions(
                    item: item, transactions: transactions, settings: settings, obligations: obligations, decisions: decisions
                )
                content(options, picked ?? options.first)
            }
        }
        .foregroundStyle(Water.ink)
        .background(Water.air.ignoresSafeArea())
        .navigationTitle("من وين نغطيها؟")
        .navigationBarTitleDisplayMode(.inline)
        .sheet(isPresented: $openFund) { FundSheet() }
        .dynamicTypeSize(...DynamicTypeSize.xxLarge)
    }

    private func content(_ options: CoverOptions, _ now: (rest: CoverSource, usesFund: Bool)) -> some View {
        let isAllFund = now.usesFund && options.fundIsEnough
        let choice = options.choice(now.rest, usingFund: now.usesFund)
        let canDo = isAllFund || options.canCarry(now.rest, usingFund: now.usesFund)
        return VStack(alignment: .leading, spacing: 16) {
            HStack(spacing: 12) {
                Image(systemName: Symbols.symbol(for: item))
                    .font(.system(size: 22, weight: .semibold))
                    .foregroundStyle(.white)
                    .frame(width: 52, height: 52)
                    .background(Water.surpriseFill, in: Circle())
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 2) {
                    Text(item.title).font(.app(size: 18, .semibold)).lineLimit(2)
                    Text(Day.name(item.date)).font(.app(.footnote)).foregroundStyle(Water.soft)
                }
                Spacer(minLength: 4)
                MoneyText(item.total, size: 28, weight: .bold)
            }

            if now.usesFund, !options.fundIsEnough, options.fundPart > .zero {
                split(options)
            }

            Grid(horizontalSpacing: 12, verticalSpacing: 12) {
                GridRow {
                    tile(options, now, .week)
                    tile(options, now, .laterWeeks)
                }
                GridRow {
                    tile(options, now, .savings)
                    fundTile(options, now)
                }
            }

            effect(options, choice)

            Button(title(now.rest, isAllFund, options.canCarry(now.rest, usingFund: now.usesFund))) { onDone(Ledger.cover(item, with: choice)) }
                .buttonStyle(.main)
                .disabled(!canDo)
                .accessibilityIdentifier("cover-confirm")
        }
        .padding(20)
    }

    private func title(_ rest: CoverSource, _ isAllFund: Bool, _ canDo: Bool) -> String {
        if isAllFund { return "غطّها من المفاجآت" }
        guard canDo else { return "ما يكفي، اختر مكان ثاني" }
        switch rest {
        case .week: return "خلّها على أسبوعها"
        case .laterWeeks: return "غطّها من الأسابيع الجاية"
        case .savings: return "غطّها من ادخارك"
        }
    }

    /// The fund has a part of it, so the rest is asked about.
    private func split(_ options: CoverOptions) -> some View {
        let part = Double(options.fundPart.halalas) / Double(max(item.total.halalas, 1))
        return VStack(alignment: .leading, spacing: 8) {
            GeometryReader { space in
                HStack(spacing: 0) {
                    HStack(spacing: 6) {
                        Image(systemName: "umbrella.fill")
                        MoneyText(options.fundPart, size: 18, weight: .bold)
                    }
                    .foregroundStyle(.white)
                    .frame(width: max(space.size.width * part, 96))
                    .frame(maxHeight: .infinity)
                    .background(Water.fundDeep)
                    MoneyText(item.total - options.fundPart, size: 18, weight: .bold)
                        .foregroundStyle(Water.surprise)
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                        .background(Water.surpriseSoft)
                }
            }
            .frame(height: 52)
            .clipShape(RoundedRectangle(cornerRadius: 18))
            Text("المفاجآت تشيل \(options.fundPart.wholeFormatted)، والباقي من وين؟").font(.app(.subheadline, .medium))
        }
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("cover-split")
    }

    // MARK: - The places

    private func tile(_ options: CoverOptions, _ now: (rest: CoverSource, usesFund: Bool), _ source: CoverSource) -> some View {
        // With a fund that is enough, another place is instead of it. Otherwise it is for the rest.
        let usesFund = now.usesFund && !options.fundIsEnough
        let isOn = now.rest == source && !(now.usesFund && options.fundIsEnough)
        let canDo = options.canCarry(source, usingFund: usesFund)
        let after = options.month(with: options.choice(source, usingFund: usesFund))
        let was = amount(source, options.base), becomes = amount(source, after)
        return Button { withAnimation(.easeOut(duration: 0.2)) { picked = (source, usesFund) } } label: {
            tileBody(
                name: name(source), symbol: symbol(source), colors: colors(source), was: was, now: canDo ? becomes : was,
                note: canDo ? note(source, after) : missing(source, options), isOn: isOn
            )
        }
        .buttonStyle(.plain)
        .disabled(!canDo)
        .opacity(canDo ? 1 : 0.55)
        .accessibilityLabel("\(name(source))، \(canDo ? "كان \(was.formatted) ويصير \(becomes.formatted) ر.س" : missing(source, options))")
        .accessibilityAddTraits(isOn ? .isSelected : [])
        .accessibilityIdentifier("cover-\(source.rawValue)")
    }

    @ViewBuilder
    private func fundTile(_ options: CoverOptions, _ now: (rest: CoverSource, usesFund: Bool)) -> some View {
        let fund = options.base.fund
        if options.fundPart > .zero {
            Button {
                withAnimation(.easeOut(duration: 0.2)) { picked = (now.rest, !now.usesFund) }
            } label: {
                tileBody(
                    name: "المفاجآت", symbol: "umbrella.fill", colors: [Water.fundTop, Water.fundDeep], was: fund.balance.roundedToRiyal,
                    now: (fund.balance - options.fundPart).roundedToRiyal, note: options.fundIsEnough ? "أسبوعك ما يتغير" : "كل اللي فيها", isOn: now.usesFund
                )
            }
            .buttonStyle(.plain)
            .accessibilityLabel("المفاجآت، فيها \(fund.balance.wholeText)")
            .accessibilityAddTraits(now.usesFund ? .isSelected : [])
            .accessibilityIdentifier("cover-fund")
        } else {
            Button { openFund = true } label: {
                HStack(spacing: 10) {
                    VStack(alignment: .leading, spacing: 4) {
                        Text("المفاجآت").font(.app(size: 15.5, .semibold))
                        Text(fund.isOpen ? "خلص اللي فيها" : fund.next > .zero ? "تبدأ مع الراتب" : "ما عندك خانة للحين")
                            .font(.app(.footnote)).foregroundStyle(Water.soft)
                        Spacer(minLength: 0)
                        Text(fund.isOpen || fund.next > .zero ? "افتحها" : "ابدأها مع الراتب")
                            .font(.app(.footnote, .semibold)).foregroundStyle(Water.fund)
                    }
                    Spacer(minLength: 0)
                    Image(systemName: "umbrella.fill")
                        .font(.system(size: 20))
                        .foregroundStyle(Water.fund)
                        .frame(width: 44)
                        .frame(maxHeight: .infinity)
                        .background(Water.fundSoft, in: RoundedRectangle(cornerRadius: 16))
                        .overlay { RoundedRectangle(cornerRadius: 16).strokeBorder(Water.fund, style: StrokeStyle(lineWidth: 1.4, dash: [3, 4])) }
                }
                .padding(12)
                .frame(maxWidth: .infinity, minHeight: 138, maxHeight: 138)
                .background(Water.card, in: RoundedRectangle(cornerRadius: 24))
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier("cover-start-fund")
        }
    }

    private func tileBody(name: String, symbol: String, colors: [Color], was: Money, now: Money, note: String, isOn: Bool) -> some View {
        // The water before stands at the same height in every glass.
        let part = was > .zero ? 0.86 * max(0, min(1, Double(now.halalas) / Double(was.halalas))) : 0
        return HStack(spacing: 10) {
            VStack(alignment: .leading, spacing: 2) {
                Text(name).font(.app(size: 15.5, .semibold)).lineLimit(1).minimumScaleFactor(0.75)
                MoneyText(now, size: 21, weight: .bold)
                    .foregroundStyle(now.isNegative ? Water.warn : Water.ink)
                    .padding(.top, 4)
                if was != now {
                    Text(was.formatted).font(.app(size: 14, .medium)).strikethrough().foregroundStyle(Water.soft)
                }
                Spacer(minLength: 0)
                Text(note).font(.app(size: 12.5, .medium)).foregroundStyle(Water.soft).lineLimit(2).minimumScaleFactor(0.8)
            }
            Spacer(minLength: 0)
            Glass(part: part, before: was > .zero ? 0.86 : nil, colors: colors, symbol: symbol).frame(width: 44)
        }
        .padding(12)
        .frame(maxWidth: .infinity, minHeight: 138, maxHeight: 138)
        .background(Water.card, in: RoundedRectangle(cornerRadius: 24))
        .overlay { if isOn { RoundedRectangle(cornerRadius: 24).strokeBorder(Water.accent, lineWidth: 3) } }
        .overlay(alignment: .topTrailing) {
            if isOn {
                Image(systemName: "checkmark.circle.fill")
                    .font(.system(size: 24))
                    .foregroundStyle(Water.onButton, Water.button)
                    .offset(x: 6, y: -6)
            }
        }
        .contentShape(Rectangle())
    }

    private func amount(_ source: CoverSource, _ month: Ledger.Month) -> Money {
        guard let picture = month.picture else { return .zero }
        switch source {
        case .week: return picture.week.left
        case .laterWeeks: return picture.later
        case .savings: return picture.savings
        }
    }

    private func name(_ source: CoverSource) -> String {
        switch source {
        case .week: return "هالأسبوع"
        case .laterWeeks: return "أسابيع جاية"
        case .savings: return "ادخار الشهر"
        }
    }

    private func symbol(_ source: CoverSource) -> String {
        switch source {
        case .week: return "drop.fill"
        case .laterWeeks: return "calendar"
        case .savings: return "banknote.fill"
        }
    }

    private func colors(_ source: CoverSource) -> [Color] {
        switch source {
        case .week: return [Water.top, Water.deep]
        case .laterWeeks: return [Color(rgb: 0x5FA9A5), Color(rgb: 0x3F8D89)]
        case .savings: return [Color(rgb: 0xC79633), Color(rgb: 0xA06D15)]
        }
    }

    private func note(_ source: CoverSource, _ after: Ledger.Month) -> String {
        switch source {
        case .week:
            guard let week = after.picture?.week else { return "" }
            if week.left.isNegative { return "والزيادة تروح للجاية" }
            let left = week.days.filter { $0.room != nil && !$0.isToday }.compactMap(\.room).first
            return left.map { "\($0.formatted) لكل يوم" } ?? "لين آخر الأسبوع"
        case .laterWeeks: return "تتوزّع عليها"
        case .savings: return "هالشهر بس"
        }
    }

    private func missing(_ source: CoverSource, _ options: CoverOptions) -> String {
        switch source {
        case .week: return ""
        case .laterWeeks: return options.base.laterWeeks.isEmpty ? "هذا آخر أسبوع" : "ما تكفي"
        case .savings: return options.base.input.plan.savingsTarget > .zero ? "ما يكفي" : "ما حددت ادخار"
        }
    }

    // MARK: - What it does

    /// Every place side by side, as it would be after the choice.
    private func effect(_ options: CoverOptions, _ choice: CoverChoice) -> some View {
        let after = options.month(with: choice)
        var columns: [Column] = []
        if let was = options.base.picture?.week.left, let now = after.picture?.week.left {
            columns.append(Column(name: "هالأسبوع", symbol: "drop.fill", color: Water.accent, was: was, now: now))
        }
        for (index, pair) in zip(options.base.laterWeeks, after.laterWeeks).enumerated() {
            columns.append(Column(
                name: WeekChanges.name(index), symbol: "calendar", color: Water.later,
                was: pair.0.allowance.roundedToRiyal, now: pair.1.allowance.roundedToRiyal
            ))
        }
        if options.base.input.plan.savingsTarget > .zero, let was = options.base.picture?.savings, let now = after.picture?.savings {
            columns.append(Column(name: "ادخارك", symbol: "banknote.fill", color: Water.savings, was: was, now: now))
        }
        if options.base.fund.isOpen {
            columns.append(Column(
                name: "المفاجآت", symbol: "umbrella.fill", color: Water.fund, was: options.base.fund.balance.roundedToRiyal, now: after.fund.balance.roundedToRiyal
            ))
        }
        return VStack(alignment: .leading, spacing: 10) {
            Text("لو اخترتها يصير عندك").font(.app(.subheadline, .medium)).foregroundStyle(Water.soft)
            HStack(alignment: .top, spacing: 4) {
                ForEach(columns) { column in
                    VStack(spacing: 3) {
                        Image(systemName: column.symbol).font(.system(size: 17)).foregroundStyle(column.color).frame(height: 22)
                        Text(column.name).font(.app(size: 12.5, .medium)).foregroundStyle(Water.soft)
                        Text(column.now.formatted)
                            .font(.app(size: 17, .bold))
                            .foregroundStyle(column.was == column.now ? Water.ink : Water.surprise)
                            .contentTransition(.numericText())
                        Text(column.was == column.now ? "ما تغيّر" : column.was.formatted)
                            .font(.app(size: 12.5))
                            .strikethrough(column.was != column.now)
                            .foregroundStyle(Water.soft)
                    }
                    .lineLimit(1)
                    .minimumScaleFactor(0.6)
                    .frame(maxWidth: .infinity)
                    .accessibilityElement(children: .ignore)
                    .accessibilityLabel(column.was == column.now ? "\(column.name) \(column.now.formatted)، ما تغيّر" : "\(column.name) \(column.now.formatted) بدل \(column.was.formatted)")
                    .accessibilityAddTraits(.isStaticText)
                    .accessibilityIdentifier("effect-\(column.name)")
                }
            }
        }
        .padding(14)
        .frame(maxWidth: .infinity)
        .background(Water.card, in: RoundedRectangle(cornerRadius: 24))
    }

    private struct Column: Identifiable {
        var name: String
        var symbol: String
        var color: Color
        var was: Money
        var now: Money
        var id: String { name }
    }
}
