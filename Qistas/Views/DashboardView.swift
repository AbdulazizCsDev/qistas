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
        case spending(SpendingSpan)

        var id: String {
            switch self {
            case .afford: return "afford"
            case .source: return "source"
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
        GeometryReader { space in
            let air = airHeight(picture.week, of: space.size.height)
            ScrollView {
                VStack(spacing: 0) {
                    above(month, picture)
                        .frame(minHeight: air, alignment: .top)
                    inside(month, picture.week)
                        .frame(maxWidth: .infinity, minHeight: max(0, space.size.height - air), alignment: .top)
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
            case .afford: AffordView(weeks: month.weeks, week: picture.week, plan: month.input.plan)
            case .source: SourceView()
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

    private func above(_ month: Ledger.Month, _ picture: MonthPicture) -> some View {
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

            if let waiting = month.waiting.first {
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

            Button { sheet = .spending(span) } label: {
                HStack(spacing: 8) {
                    Text("صرفت").foregroundStyle(Water.soft)
                    MoneyText(week.spent, size: 18, weight: .bold)
                    Spacer()
                }
                .font(.app(.subheadline, .medium))
                .foregroundStyle(Water.ink)
                .frame(minHeight: 32)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityElement(children: .combine)
            .accessibilityAddTraits(.isButton)
            .accessibilityIdentifier("weekSpent")

            Spacer(minLength: 10)
            WeekDrops(week: week, icon: icon) { day in
                sheet = .spending(SpendingSpan(title: Day.name(day.start), start: day.start, end: Day.after(day.start)))
            }
            .padding(.horizontal, -8)
            .padding(.bottom, 30)
        }
        .padding(.horizontal, 24)
    }

    private func icon(_ day: WeekPicture.Day) -> String? {
        Ledger.biggest(Ledger.spending(transactions, from: day.start, to: Day.after(day.start))).map(Symbols.symbol(for:))
    }

    private func inside(_ month: Ledger.Month, _ week: WeekPicture) -> some View {
        let isOver = week.left.isNegative
        return VStack(spacing: 0) {
            if week.left > .zero {
                WeekRoom(week: week).padding(.horizontal, 16)
            }
            Spacer(minLength: 4)
            Text(isOver ? "صرفت زيادة على هالأسبوع" : "باقي لك لين \(Day.weekday(month.weeks.current?.end ?? AppClock.now, back: 1))")
                .font(.app(size: 17.5, .medium))
                .padding(.top, 16)
            MoneyText(week.left.magnitude, size: week.left.magnitude >= Money(riyals: 1000) ? 68 : 86, weight: .bold)
                .accessibilityIdentifier(isOver ? "weekOver" : "weekLeft")
                .padding(.top, -6)
            if let note = note(month, isOver: isOver) {
                Label(note, systemImage: "exclamationmark.circle.fill")
                    .font(.app(.subheadline, .medium))
                    .multilineTextAlignment(.center)
                    .padding(.horizontal, 24)
                    .padding(.bottom, 10)
            }
            Spacer(minLength: 4)
            Button { sheet = .afford } label: {
                Label("أقدر أشتريه؟", systemImage: "tag.fill")
            }
            .buttonStyle(MainButtonStyle(fill: Color(light: 0xFFFFFF, dark: 0xD9F1EE), ink: Color(light: 0x0F5963, dark: 0x0C3F49)))
            .padding(.horizontal, 24)
            .padding(.top, 4)
            .padding(.bottom, 20)
        }
        .foregroundStyle(.white)
    }

    private func note(_ month: Ledger.Month, isOver: Bool) -> String? {
        if month.weeks.leftUntilSalary.isNegative {
            return "صرفت \(month.weeks.leftUntilSalary.magnitude.wholeText) زيادة على اللي يكفيك لين الراتب."
        }
        return isOver ? "الزيادة توزعت على الأسابيع الجاية." : nil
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

private struct Line: Shape {
    func path(in rect: CGRect) -> Path {
        Path { path in
            path.move(to: CGPoint(x: rect.minX, y: rect.midY))
            path.addLine(to: CGPoint(x: rect.maxX, y: rect.midY))
        }
    }
}

/// What was spent each day, as drops above the water. A bigger drop is more money.
struct WeekDrops: View {
    let week: WeekPicture
    let icon: (WeekPicture.Day) -> String?
    let onOpen: (WeekPicture.Day) -> Void

    var body: some View {
        // An ordinary day's drop stays the same size however the others look.
        let ordinary = max(week.allowance.halalas / max(week.days.count, 1), 1)
        let most = max(week.days.map { $0.spent.magnitude.halalas }.max() ?? 1, ordinary)
        HStack(alignment: .bottom, spacing: 0) {
            ForEach(week.days) { day in
                Button { onOpen(day) } label: { column(day, share: Double(day.spent.magnitude.halalas) / Double(most)) }
                    .buttonStyle(.plain)
                    .allowsHitTesting(day.spent != .zero || icon(day) != nil)
                    .accessibilityElement(children: .ignore)
                    .accessibilityLabel(label(day))
                    .accessibilityAddTraits(.isButton)
                    .accessibilityIdentifier("day-\(Day.short(day.start))")
            }
        }
        .dynamicTypeSize(...DynamicTypeSize.xLarge)
    }

    private func label(_ day: WeekPicture.Day) -> String {
        var parts = [Day.name(day.start)]
        if day.room == nil || day.spent != .zero { parts.append("صرفت \(day.spent.formatted) ر.س") }
        if let room = day.room { parts.append("باقي له \(room.formatted) ر.س") }
        return parts.joined(separator: "، ")
    }

    private func column(_ day: WeekPicture.Day, share: Double) -> some View {
        let hasDrop = day.spent != .zero
        let width = 20 + 28 * share.squareRoot()
        return VStack(spacing: 6) {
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
                Text((day.spent.isNegative ? "+" : "") + day.spent.magnitude.formatted)
                    .font(.app(size: 15.5, .semibold))
                    .lineLimit(1)
                    .minimumScaleFactor(0.6)
            } else if day.room == nil {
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
