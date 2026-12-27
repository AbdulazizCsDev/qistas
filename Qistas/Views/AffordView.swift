import SwiftUI
import QistasCore

struct AffordView: View {
    @Environment(\.dismiss) private var dismiss
    let weeks: WeekPlan
    let plan: BudgetPlan

    @State private var name = ""
    @State private var priceHalalas = 0
    @State private var installments = 1

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    TextField("وش تبي تشتري؟", text: $name)
                    RiyalField(title: "السعر", halalas: $priceHalalas)
                    Picker("طريقة الدفع", selection: $installments) {
                        Text("كاش").tag(1)
                        Text("3 أقساط").tag(3)
                        Text("4 أقساط").tag(4)
                    }
                    .pickerStyle(.segmented)
                }

                if priceHalalas > 0 {
                    let price = Money(halalas: priceHalalas)
                    Section("الجواب") {
                        let result = BudgetEngine.canAfford(
                            price: price,
                            weeks: weeks,
                            plan: plan,
                            installments: installments > 1 ? installments : nil
                        )
                        Text(headline(result))
                            .font(.headline)
                            .foregroundStyle(color(result.verdict))
                        Text(explanation(result, price: price))
                            .font(.subheadline)
                        if let monthly = result.installmentMonthly, let fits = result.installmentFits {
                            Text("بالأقساط: \(monthly.riyalText) كل شهر لمدة \(installments) شهور. "
                                 + (fits ? "تمشي مع مصروفك." : "أكبر من اللي يبقى لك للصرف."))
                                .font(.subheadline)
                                .foregroundStyle(fits ? .green : .orange)
                        }
                    }
                }

                Section {
                    LabeledContent("باقي لك هالأسبوع", value: max(weeks.current?.left ?? .zero, .zero).wholeText)
                    LabeledContent("باقي لك لين الراتب", value: weeks.leftUntilSalary.wholeText)
                }
                .monospacedDigit()
            }
            .navigationTitle("أقدر أشتريه؟")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("إغلاق") { dismiss() }
                }
            }
        }
    }

    private func headline(_ result: AffordabilityResult) -> String {
        let thing = name.isEmpty ? "هذا" : name
        switch result.verdict {
        case .buyNow: return "✅ تقدر تشتري \(thing) الحين"
        case .buyNowTight: return "⚠️ تقدر، بس يضيق عليك هالأسبوع"
        case .buyNowFromLaterWeeks: return "⚠️ تقدر، بس ياخذ من الأسابيع الجاية"
        case .waitNextCycle: return "⏳ أجّله للراتب الجاي"
        case .waitCycles(let n): return "⏳ أجّله \(n) شهور"
        case .makeItAGoal: return "🎯 خلّه هدف ادخار"
        }
    }

    private func explanation(_ result: AffordabilityResult, price: Money) -> String {
        switch result.verdict {
        case .buyNow, .buyNowTight:
            return "بيبقى لك \(result.weekAfter.wholeText) لباقي الأسبوع، وما يمس التزاماتك ولا ادخارك ولا الأسابيع الجاية."
        case .buyNowFromLaterWeeks(let before, let after):
            return "أكبر من اللي باقي لك هالأسبوع. لو شريته ما يبقى لهالأسبوع شي، وكل أسبوع بعده يصير تقريبًا \(after.wholeText) بدل \(before.wholeText) لين الراتب."
        case .waitNextCycle:
            return "ينقصك \((price - max(weeks.leftUntilSalary, .zero)).wholeText). مع الراتب الجاي يتوفر لك."
        case .waitCycles:
            return "سعره أكبر من اللي يبقى لك للصرف في شهر واحد، فتحتاج تجمع له كم شهر."
        case .makeItAGoal:
            return "يحتاج أكثر من 3 شهور من مصروفك. أضفه في الأهداف عشان يتجمع له من الادخار."
        }
    }

    private func color(_ verdict: AffordVerdict) -> Color {
        switch verdict {
        case .buyNow: return .green
        case .buyNowTight, .buyNowFromLaterWeeks, .waitNextCycle, .waitCycles: return .orange
        case .makeItAGoal: return .purple
        }
    }
}
