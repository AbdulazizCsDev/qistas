import SwiftUI
import SwiftData
import QistasCore

/// The week as water. Above it: what was spent, a drop for each day. In it: what is left,
/// and how much of that each coming day can take. The water goes down as the week is spent.
struct DashboardView: View {
    @Environment(\.modelContext) private var context
    @Query private var settingsList: [PlanSettings]
    @Query(sort: \ObligationItem.createdAt) private var obligations: [ObligationItem]
    @Query(sort: \TransactionItem.date, order: .reverse) private var transactions: [TransactionItem]
    @Query(sort: \WeekDecisionItem.decidedAt) private var decisions: [WeekDecisionItem]
    @State private var sheet: Sheet?
    @State private var notice: Notice?
    var openPlan: () -> Void = {}

    private enum Sheet: Identifiable {
        case afford
        case source
        case changes
        case cover(TransactionItem)
        case spending(SpendingSpan)

        var id: String {
            switch self {
            case .afford: return "afford"
            case .source: return "source"
            case .changes: return "changes"
            case .cover(let item): return "cover-\(item.persistentModelID.hashValue)"
            case .spending(let span): return "spending-\(span.id)"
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
        Group {
            if let settings = settingsList.first, hasSalary {
                let month = Ledger.month(transactions: transactions, settings: settings, obligations: obligations, decisions: decisions)
                if let picture = month.picture { water(month, picture) }
            } else {
                start
            }
        }
        .safeAreaInset(edge: .bottom) {
            if let notice {
                ConfirmationBar(id: notice.id, text: notice.text, undo: notice.undo) { self.notice = nil }
            }
        }
        .onAppear { Ledger.startWeeks(context: context) }
        .onChange(of: hasSalary) { Ledger.startWeeks(context: context) }
    }

    private var start: some View {
        VStack(spacing: 16) {
            IconCircle(symbol: "drop.fill", size: 84)
            Text("ابدأ براتبك").font(.app(.title2, .semibold))
            Text("اكتب راتبك ويوم نزوله والتزاماتك مرة وحدة، وبعدها يطلع لك هنا كم تقدر تصرف كل أسبوع وكل يوم.")
                .foregroundStyle(Water.soft)
                .multilineTextAlignment(.center)
            Button("افتح الخطة", action: openPlan).buttonStyle(.main)
        }
        .foregroundStyle(Water.ink)
        .padding(32)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Water.air.ignoresSafeArea())
    }

    // MARK: - The water

    private func water(_ month: Ledger.Month, _ picture: MonthPicture) -> some View {
        // One question at a time: what just happened, then what was left of last week.
        let asking = Ledger.toCover(transactions, in: month)
        let waiting = asking.isEmpty ? month.waiting.first : nil
        return GeometryReader { space in
            ScrollView {
                AirOverWater(air: airHeight(picture.week, of: space.size.height), screen: space.size.height) {
                    VStack(spacing: 0) {
                        above(month, picture, asking, waiting)
                        if let item = asking.first { SurpriseBand(item: item, others: asking.count - 1) }
                    }
                    inside(month, picture.week, asking.first, hasQuestion: !asking.isEmpty || waiting != nil)
                        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
                        .background(alignment: .top) {
                            // It goes on under the tab bar, and further when pulled up.
                            WaterFill(isDry: picture.week.left.isNegative).padding(.top, -24).padding(.bottom, -900)
                        }
                }
            }
            .scrollBounceBehavior(.basedOnSize)
            .background(Water.air.ignoresSafeArea())
        }
        .foregroundStyle(Water.ink)
        .sheet(item: $sheet) { sheet in
            switch sheet {
            case .afford: AffordView(weeks: month.weeks, week: picture.week, plan: month.comingPlan)
            case .source: SourceView()
            case .changes: ChangesView()
            case .cover(let item): CoverSheet(item: item, onDone: covered)
            case .spending(let span): NavigationStack { SpendingView(span: span, isRoot: true) }
            }
        }
    }

    /// The more is spent, the lower the water.
    private func airHeight(_ week: WeekPicture, of height: CGFloat) -> CGFloat {
        guard week.spent > .zero else { return height * 0.36 }
        let spent = week.allowance > .zero ? min(1, Double(week.spent.halalas) / Double(week.allowance.halalas)) : 1
        return height * (0.44 + 0.10 * spent)
    }

    private func above(_ month: Ledger.Month, _ picture: MonthPicture, _ asking: [TransactionItem], _ waiting: BudgetWeek?) -> some View {
        let week = picture.week
        let span = SpendingSpan(title: "هالأسبوع", start: week.days[0].start, end: month.weeks.current?.end ?? AppClock.now)
        return VStack(spacing: 0) {
            HStack(alignment: .firstTextBaseline) {
                Text("هالأسبوع")
                    .font(.app(size: 27, .semibold, relativeTo: .title))
                    .accessibilityAddTraits(.isHeader)
                Spacer()
                Text(Day.range(span.start, span.end))
                    .font(.app(.subheadline))
                    .foregroundStyle(Water.soft)
            }
            .padding(.top, 10)

            if let waiting {
                LeftoverCard(week: waiting, hasOpenMessages: hasOpenMessages(in: waiting)) { decide(waiting, $0) }
                    .padding(.top, 12)
            }

            Line()
                .stroke(Water.soft, style: StrokeStyle(lineWidth: 1.4, lineCap: .round, dash: [2, 5]))
                .frame(height: 2)
                .padding(.top, 12)
                .accessibilityHidden(true)

            Button { sheet = .source } label: {
                HStack(spacing: 8) {
                    Text("نصيب الأسبوع").foregroundStyle(Water.soft)
                    MoneyText(week.allowance)
                    Spacer()
                    Text("من وين جا؟").font(.app(.subheadline, .semibold))
                    Image(systemName: "chevron.forward").font(.system(size: 12, weight: .bold))
                }
                .font(.app(.subheadline, .medium))
                .frame(minHeight: 40)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .foregroundStyle(Water.accent)
            .accessibilityElement(children: .combine)
            .accessibilityAddTraits(.isButton)
            .accessibilityIdentifier("source")

            HStack(spacing: 8) {
                Button { sheet = .spending(span) } label: {
                    HStack(spacing: 8) {
                        Text("صرفت").foregroundStyle(Water.soft)
                        MoneyText(week.spent, size: 18, weight: .bold).foregroundStyle(Water.ink)
                        Spacer(minLength: 0)
                    }
                    .frame(minHeight: 40)
                    .contentShape(Rectangle())
                }
                .accessibilityElement(children: .combine)
                .accessibilityAddTraits(.isButton)
                .accessibilityIdentifier("weekSpent")
                Button { sheet = .changes } label: {
                    HStack(spacing: 8) {
                        Text("وش تغيّر؟").font(.app(.subheadline, .semibold))
                        Image(systemName: "chevron.forward").font(.system(size: 12, weight: .bold))
                    }
                    .frame(minHeight: 40)
                    .contentShape(Rectangle())
                }
                .accessibilityIdentifier("changes")
            }
            .buttonStyle(.plain)
            .font(.app(.subheadline, .medium))
            .foregroundStyle(Water.accent)

            Spacer(minLength: 10)
            WeekDrops(week: week, apart: { apart($0, asking) }, icon: { icon($0, asking) }) { day in
                sheet = .spending(SpendingSpan(title: Day.name(day.start), start: day.start, end: Day.after(day.start)))
            }
            .fixedSize(horizontal: false, vertical: true)
            .padding(.horizontal, -8)
            .padding(.bottom, asking.isEmpty ? 30 : 12)
        }
        .padding(.horizontal, 24)
    }

    private func icon(_ day: WeekPicture.Day, _ asking: [TransactionItem]) -> String? {
        let items = Ledger.spending(transactions, from: day.start, to: Day.after(day.start))
        return Ledger.biggest(items.filter { $0.spent != .zero && !asking.contains($0) }).map(Symbols.symbol(for:))
    }

    /// Drops that stand on their own: payments that wait for an answer, and what something
    /// else carried.
    private func apart(_ day: WeekPicture.Day, _ asking: [TransactionItem]) -> [WeekDrops.Apart] {
        let items = Ledger.spending(transactions, from: day.start, to: Day.after(day.start))
        let open = items.filter(asking.contains), covered = items.filter { $0.offWeek > .zero }
        return [
            (open, open.map(\.total).sum(), false), (covered, covered.map(\.offWeek).sum(), true),
        ].compactMap { items, amount, isCovered in
            Ledger.biggest(items).map { .init(amount: amount.roundedToRiyal, symbol: Symbols.symbol(for: $0), isCovered: isCovered) }
        }
    }

    private func covered(_ result: Ledger.Answered) {
        withAnimation { notice = Notice(text: result.text, undo: result.undo) }
    }

    private func inside(_ month: Ledger.Month, _ week: WeekPicture, _ asking: TransactionItem?, hasQuestion: Bool) -> some View {
        let isOver = week.left.isNegative
        let before = asking.map { week.left + $0.total.roundedToRiyal }
        return VStack(spacing: 0) {
            // With a question here, the days wait for its answer.
            if week.left > .zero, !hasQuestion {
                WeekRoom(week: week).padding(.horizontal, 16)
            }
            Spacer(minLength: 4)
            Text(isOver ? "صرفت زيادة على هالأسبوع" : "باقي لك لين \(Day.weekday(month.weeks.current?.end ?? AppClock.now, back: 1))")
                .font(.app(size: 17.5, .medium))
                .padding(.top, 16)
            HStack(alignment: .lastTextBaseline, spacing: 16) {
                if let before, before > .zero, !isOver {
                    Text(before.formatted)
                        .font(.custom(AppFont.name(.medium), fixedSize: before >= Money(riyals: 1000) ? 32 : 40))
                        .strikethrough()
                        .opacity(0.8)
                        .accessibilityLabel("كان \(before.formatted) ر.س")
                        .accessibilityIdentifier("weekBefore")
                }
                MoneyText(week.left.magnitude, size: week.left.magnitude >= Money(riyals: 1000) ? 68 : before == nil ? 86 : 76, weight: .bold)
                    .accessibilityIdentifier(isOver ? "weekOver" : "weekLeft")
            }
            .lineLimit(1)
            .padding(.top, -6)
            if let note = note(month, isOver: isOver) {
                Label(note, systemImage: "exclamationmark.circle.fill")
                    .font(.app(.subheadline, .medium))
                    .multilineTextAlignment(.center)
                    .padding(.horizontal, 24)
                    .padding(.bottom, 10)
            }
            Spacer(minLength: 4)
            HStack(spacing: 10) {
                if let asking {
                    Button { sheet = .cover(asking) } label: {
                        Label("غطّها من مكان ثاني", systemImage: "arrow.left.arrow.right")
                            .lineLimit(1)
                            .minimumScaleFactor(0.7)
                    }
                    .buttonStyle(MainButtonStyle(fill: Self.buttonFill, ink: Self.buttonInk))
                    .accessibilityIdentifier("cover")
                }
                Button { sheet = .afford } label: {
                    if asking == nil {
                        Label("أقدر أشتريه؟", systemImage: "tag.fill")
                    } else {
                        Text("أقدر أشتريه؟").font(.app(size: 14.5, .semibold)).lineLimit(1).minimumScaleFactor(0.7)
                    }
                }
                .buttonStyle(MainButtonStyle(fill: asking == nil ? Self.buttonFill : .white.opacity(0.17), ink: asking == nil ? Self.buttonInk : .white))
                .frame(maxWidth: asking == nil ? .infinity : 124)
            }
            .dynamicTypeSize(...(asking == nil ? DynamicTypeSize.accessibility5 : .xLarge))
            .padding(.horizontal, 24)
            .padding(.top, 4)
            .padding(.bottom, 20)
        }
        .foregroundStyle(.white)
    }

    private static let buttonFill = Color(light: 0xFFFFFF, dark: 0xD9F1EE)
    private static let buttonInk = Color(light: 0x0F5963, dark: 0x0C3F49)

    private func note(_ month: Ledger.Month, isOver: Bool) -> String? {
        if month.weeks.leftUntilSalary.isNegative {
            return "صرفت \(month.weeks.leftUntilSalary.magnitude.wholeText) زيادة على اللي يكفيك لين الراتب."
        }
        guard isOver else { return nil }
        let changes = WeekChanges(month)
        guard let next = changes.weeks.first, next.was != next.now else { return "الزيادة توزعت على الأسابيع الجاية." }
        return "وعشان كذا الأسبوع الجاي صار \(next.now.wholeFormatted) بدل \(next.was.wholeFormatted)."
    }

    // MARK: - What was left of a week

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
}

/// The air is as high as the week says, or higher when what is in it needs that. The water
/// takes the rest of the screen, so its buttons stay above the tab bar.
private struct AirOverWater: Layout {
    var air: CGFloat
    var screen: CGFloat

    private func heights(_ width: CGFloat?, _ subviews: Subviews) -> (air: CGFloat, water: CGFloat) {
        let needed = subviews.map { $0.sizeThatFits(ProposedViewSize(width: width, height: nil)).height }
        let air = max(air, needed[0])
        return (air, max(screen - air, needed[1]))
    }

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let heights = heights(proposal.width, subviews)
        return CGSize(width: proposal.width ?? 0, height: heights.air + heights.water)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        let heights = heights(bounds.width, subviews)
        subviews[0].place(at: bounds.origin, proposal: ProposedViewSize(width: bounds.width, height: heights.air))
        subviews[1].place(at: CGPoint(x: bounds.minX, y: bounds.minY + heights.air), proposal: ProposedViewSize(width: bounds.width, height: heights.water))
    }
}

/// What was spent each day, as drops above the water. A bigger drop is more money.
struct WeekDrops: View {
    /// A drop above the day's own, for a payment that is not like the others.
    struct Apart {
        var amount: Money
        var symbol: String
        /// Something else carries it, so it is only an outline.
        var isCovered: Bool
    }

    let week: WeekPicture
    let apart: (WeekPicture.Day) -> [Apart]
    let icon: (WeekPicture.Day) -> String?
    let onOpen: (WeekPicture.Day) -> Void

    var body: some View {
        // An ordinary day's drop stays the same size however the others look.
        let ordinary = max(week.allowance.halalas / max(week.days.count, 1), 1)
        let most = max(week.days.map { own($0).magnitude.halalas }.max() ?? 1, ordinary)
        HStack(alignment: .bottom, spacing: 0) {
            ForEach(week.days) { day in
                Button { onOpen(day) } label: { column(day, share: Double(own(day).magnitude.halalas) / Double(most)) }
                    .buttonStyle(.plain)
                    .allowsHitTesting(day.spent != .zero || icon(day) != nil || !apart(day).isEmpty)
                    .accessibilityElement(children: .ignore)
                    .accessibilityLabel(label(day))
                    .accessibilityAddTraits(.isButton)
                    .accessibilityIdentifier("day-\(Day.short(day.start))")
            }
        }
        .dynamicTypeSize(...DynamicTypeSize.xLarge)
    }

    /// The day's spending without the payments that stand on their own.
    private func own(_ day: WeekPicture.Day) -> Money {
        let own = day.spent - apart(day).filter { !$0.isCovered }.map(\.amount).sum()
        // With nothing else that day, a riyal here is only rounding.
        return icon(day) == nil && own.magnitude <= Money(riyals: 1) ? .zero : own
    }

    private func label(_ day: WeekPicture.Day) -> String {
        var parts = [Day.name(day.start)]
        for drop in apart(day) { parts.append(drop.isCovered ? "تغطّى \(drop.amount.formatted) ر.س" : "دفعة كبيرة \(drop.amount.formatted) ر.س") }
        if day.room == nil || day.spent != .zero { parts.append("صرفت \(day.spent.formatted) ر.س") }
        if let room = day.room { parts.append("باقي له \(room.formatted) ر.س") }
        return parts.joined(separator: "، ")
    }

    private func column(_ day: WeekPicture.Day, share: Double) -> some View {
        let own = own(day), above = apart(day)
        let hasDrop = own != .zero
        let width = 20 + 28 * share.squareRoot()
        return VStack(spacing: 6) {
            ForEach(above.indices, id: \.self) { drop(above[$0]) }
            if hasDrop {
                Droplet()
                    .fill(Water.drop)
                    .shadow(color: .black.opacity(0.09), radius: 6, y: 3)
                    .frame(width: width, height: width * 1.275)
                    .overlay(alignment: .bottom) {
                        Image(systemName: icon(day) ?? "bag.fill")
                            .font(.system(size: width * 0.36, weight: .semibold))
                            .foregroundStyle(Water.accent)
                            .frame(width: width, height: width)
                    }
                Text((own.isNegative ? "+" : "") + own.magnitude.formatted)
                    .font(.app(size: 15.5, .semibold))
                    .lineLimit(1)
                    .minimumScaleFactor(0.6)
            } else if day.room == nil, above.isEmpty {
                Text("0").font(.app(size: 15.5, .medium)).foregroundStyle(Water.soft)
            }
            Text(Day.short(day.start))
                .font(.app(size: 12.5, day.isToday ? .semibold : .medium))
                .lineLimit(1)
                .minimumScaleFactor(0.7)
                .foregroundStyle(day.isToday ? Water.sky : Water.soft)
                .frame(maxWidth: .infinity, minHeight: 25)
                .background { if day.isToday { Capsule().fill(Water.ink) } }
                .padding(.horizontal, 1)
        }
        .frame(maxWidth: .infinity)
        .contentShape(Rectangle())
    }
}

private extension WeekDrops {
    func drop(_ apart: Apart) -> some View {
        VStack(spacing: 3) {
            Group {
                if apart.isCovered {
                    Droplet().stroke(Water.surprise, style: StrokeStyle(lineWidth: 1.6, dash: [3, 3]))
                } else {
                    Droplet().fill(Water.surpriseFill).shadow(color: .black.opacity(0.14), radius: 6, y: 3)
                }
            }
            .frame(width: 34, height: 34 * 1.275)
            .overlay(alignment: .bottom) {
                Image(systemName: apart.symbol)
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(apart.isCovered ? Water.surprise : .white)
                    .frame(width: 34, height: 34)
            }
            Text(apart.amount.formatted)
                .font(.app(size: 14, .semibold))
                .foregroundStyle(Water.surprise)
                .strikethrough(apart.isCovered)
                .lineLimit(1)
                .fixedSize()
        }
    }
}

/// The part of the week that a big payment took, right where the water was.
struct SurpriseBand: View {
    let item: TransactionItem
    /// Other big payments that wait after this one.
    let others: Int

    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: Symbols.symbol(for: item))
                .font(.system(size: 17, weight: .semibold))
                .foregroundStyle(.white)
                .frame(width: 40, height: 40)
                .background(Water.surpriseFill, in: Circle())
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 0) {
                Text(item.title).font(.app(size: 16, .semibold)).lineLimit(1)
                Text(others > 0 ? "نزّلت أسبوعك، وفيه \(counted(others, one: "دفعة", two: "دفعتين", few: "دفعات")) بعدها" : "نزّلت أسبوعك")
                    .font(.app(.footnote, .medium))
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
            }
            Spacer(minLength: 4)
            MoneyText(item.total.roundedToRiyal, size: 22, weight: .bold)
        }
        .foregroundStyle(Water.surprise)
        .padding(.horizontal, 24)
        .padding(.top, 10)
        .padding(.bottom, 32)
        .frame(maxWidth: .infinity)
        .background(Water.surpriseFill.opacity(0.13))
        .overlay(alignment: .top) {
            Line().stroke(Water.surpriseFill, style: StrokeStyle(lineWidth: 1.8, lineCap: .round, dash: [2, 6])).frame(height: 2)
        }
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("surprise")
    }
}

/// What each day that is left can take, in the water. They add up to the big number.
struct WeekRoom: View {
    let week: WeekPicture

    var body: some View {
        let most = max(week.days.compactMap { $0.room?.halalas }.max() ?? 1, 1)
        HStack(alignment: .top, spacing: 0) {
            ForEach(week.days) { day in
                Group {
                    if let room = day.room {
                        Text(room.formatted)
                            .font(.app(size: 16, .bold))
                            .lineLimit(1)
                            .minimumScaleFactor(0.55)
                            .foregroundStyle(day.isToday ? Color(rgb: 0x0F545F) : .white)
                            .padding(.horizontal, 3)
                            .frame(maxWidth: .infinity)
                            .frame(height: 34 + 28 * Double(room.halalas) / Double(most))
                            .background(day.isToday ? Color.white : .white.opacity(0.17), in: RoundedRectangle(cornerRadius: 14))
                            .padding(.horizontal, 3)
                            .accessibilityIdentifier(day.isToday ? "todayLeft" : "room-\(Day.short(day.start))")
                    } else {
                        Color.clear.frame(height: 1).accessibilityHidden(true)
                    }
                }
                .frame(maxWidth: .infinity)
            }
        }
        .padding(.top, 4)
        .dynamicTypeSize(...DynamicTypeSize.xLarge)
    }
}

extension Color {
    init(rgb: UInt32) { self.init(uiColor: UIColor(rgb: rgb)) }
}
