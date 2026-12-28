import SwiftUI
import QistasCore

/// "أقدر أشتريه؟" The price takes water out of the week as it is typed.
struct AffordView: View {
    @Environment(\.dismiss) private var dismiss
    let weeks: WeekPlan
    let week: WeekPicture
    let plan: BudgetPlan

    @State private var typing = AmountTyping()
    @State private var installments = 1

    private var price: Money { typing.amount }
    private var left: Money { max(week.left, .zero) }
    private var after: Money { max(left - price, .zero) }

    var body: some View {
        NavigationStack {
            VStack(spacing: 14) {
                glass
                Picker("طريقة الدفع", selection: $installments) {
                    Text("كاش").tag(1)
                    Text("3 أقساط").tag(3)
                    Text("4 أقساط").tag(4)
                }
                .pickerStyle(.segmented)
                keypad
            }
            .padding(.horizontal, 20)
            .padding(.top, 8)
            .padding(.bottom, 12)
            .background(Water.air.ignoresSafeArea())
            .navigationTitle("أقدر أشتريه؟")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("إغلاق") { dismiss() } }
            }
        }
    }

    // MARK: - The glass

    private var glass: some View {
        let part = left > .zero ? Double(after.halalas) / Double(left.halalas) : 0
        return ZStack {
            Water.card
            words.foregroundStyle(Water.ink)
            // The same words again, white where the water covers them.
            ZStack {
                Water.body
                words.foregroundStyle(.white)
            }
            .mask { Level(part: part) }
        }
        // The words are drawn twice, and read once.
        .accessibilityRepresentation { words }
        .clipShape(RoundedRectangle(cornerRadius: 32))
        .frame(maxWidth: .infinity, minHeight: 250, maxHeight: .infinity)
        .shadow(color: .black.opacity(0.08), radius: 10, y: 4)
        .animation(.easeOut(duration: 0.35), value: after)
    }

    private var words: some View {
        let result = price > .zero
            ? BudgetEngine.canAfford(price: price, weeks: weeks, plan: plan, installments: installments > 1 ? installments : nil)
            : nil
        return VStack(spacing: 10) {
            VStack(spacing: 0) {
                Text("سعره").font(.app(.body, .medium)).opacity(0.85)
                HStack(spacing: 9) {
                    RiyalSign().frame(width: 40, height: 45)
                    Text(typing.shown)
                        .font(.custom(AppFont.name(.bold), fixedSize: typing.shown.count > 7 ? 44 : 60))
                        .lineLimit(1)
                        .minimumScaleFactor(0.5)
                }
                .environment(\.layoutDirection, .leftToRight)
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(typing.shown + " ر.س")
                .accessibilityAddTraits(.isStaticText)
                .accessibilityIdentifier("price")
            }
            Spacer(minLength: 0)
            if let result {
                VStack(spacing: 8) {
                    Label(headline(result), systemImage: symbol(result.verdict))
                        .font(.app(size: 21, .bold))
                        .minimumScaleFactor(0.8)
                        .accessibilityIdentifier("verdict")
                    Text(explanation(result))
                        .font(.app(.subheadline, .medium))
                    if let monthly = result.installmentMonthly, let fits = result.installmentFits {
                        Text("بالأقساط \(monthly.riyalText) كل شهر، " + (fits ? "وتمشي مع مصروفك." : "وهي أكبر من اللي يبقى لك."))
                            .font(.app(.subheadline, .medium))
                    }
                }
                .multilineTextAlignment(.center)
            } else {
                VStack(spacing: 2) {
                    Text(week.left > .zero ? "باقي لك هالأسبوع" : "ما بقي شي من هالأسبوع").font(.app(.body, .medium))
                    if week.left > .zero { MoneyText(week.left, size: 34, weight: .bold) }
                }
            }
        }
        .padding(.horizontal, 22)
        .padding(.vertical, 20)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .dynamicTypeSize(...DynamicTypeSize.xLarge)
    }

    private func headline(_ result: AffordabilityResult) -> String {
        switch result.verdict {
        case .buyNow: return "إيه، تقدر"
        case .buyNowTight: return "تقدر، بس يضيق عليك هالأسبوع"
        case .buyNowFromLaterWeeks: return "تقدر، بس ياخذ من الأسابيع الجاية"
        case .waitNextCycle: return "أجّله للراتب الجاي"
        case .waitCycles(let months): return "أجّله \(counted(months, one: "شهر", two: "شهرين", few: "شهور"))"
        case .makeItAGoal: return "خلّه هدف ادخار"
        }
    }

    private func symbol(_ verdict: AffordVerdict) -> String {
        switch verdict {
        case .buyNow: return "checkmark.circle.fill"
        case .buyNowTight, .buyNowFromLaterWeeks: return "exclamationmark.circle.fill"
        case .waitNextCycle, .waitCycles: return "hourglass"
        case .makeItAGoal: return "star.fill"
        }
    }

    private func explanation(_ result: AffordabilityResult) -> String {
        switch result.verdict {
        case .buyNow, .buyNowTight:
            return "يبقى لك \(after.wholeText) لباقي الأسبوع، والتزاماتك وادخارك ما يتأثرون."
        case .buyNowFromLaterWeeks(let before, let after):
            return "ما يبقى شي لهالأسبوع، وكل أسبوع بعده يصير تقريبًا \(after.wholeText) بدل \(before.wholeText)."
        case .waitNextCycle:
            return "ينقصك \((price - max(weeks.leftUntilSalary, .zero)).wholeText)، ومع الراتب الجاي يتوفر لك."
        case .waitCycles:
            return "سعره أكبر من مصروف شهر كامل، فتجمع له كم شهر."
        case .makeItAGoal:
            return "يحتاج أكثر من 3 شهور من مصروفك. أضفه في الأهداف من «الخطة»."
        }
    }

    // MARK: - The keys

    private var keypad: some View {
        // The same order as every phone, whichever way the words run.
        Grid(horizontalSpacing: 6, verticalSpacing: 6) {
            ForEach([[1, 2, 3], [4, 5, 6], [7, 8, 9]], id: \.self) { row in
                GridRow { ForEach(row, id: \.self) { digit($0) } }
            }
            GridRow {
                key(".", id: "point") { typing.point() }
                digit(0)
                Button { typing.delete() } label: {
                    Image(systemName: "delete.left").font(.system(size: 22, weight: .medium))
                        .frame(maxWidth: .infinity, minHeight: 52)
                        .contentShape(Rectangle())
                }
                .accessibilityLabel("امسح")
                .accessibilityIdentifier("key-delete")
            }
        }
        .buttonStyle(.plain)
        .foregroundStyle(Water.ink)
        .environment(\.layoutDirection, .leftToRight)
        .sensoryFeedback(.selection, trigger: typing)
    }

    private func digit(_ value: Int) -> some View {
        key("\(value)", id: "\(value)") { typing.type(value) }
    }

    private func key(_ title: String, id: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title)
                .font(.custom(AppFont.name(.medium), fixedSize: 25))
                .frame(maxWidth: .infinity, minHeight: 52)
                .background(Water.card, in: RoundedRectangle(cornerRadius: 14))
        }
        .accessibilityIdentifier("key-\(id)")
    }
}
