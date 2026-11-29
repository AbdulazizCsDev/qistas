import SwiftUI
import QistasCore

struct AffordView: View {
    @Environment(\.dismiss) private var dismiss
    let snapshot: BudgetSnapshot
    let plan: BudgetPlan

    @State private var name = ""
    @State private var priceText = ""
    @State private var installments = 1

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    TextField("وش تبي تشتري؟", text: $name)
                    TextField("السعر بالريال", text: $priceText)
                        .keyboardType(.decimalPad)
                        .keyboardDoneButton()
                    Picker("طريقة الدفع", selection: $installments) {
                        Text("كاش").tag(1)
                        Text("٣ أقساط").tag(3)
                        Text("٤ أقساط").tag(4)
                    }
                    .pickerStyle(.segmented)
                }

                if let price = Money(userInput: priceText), price > .zero {
                    Section("الجواب") {
                        let result = BudgetEngine.canAfford(
                            price: price,
                            snapshot: snapshot,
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
                                 + (fits ? "تمشي مع ميزانية الرغبات." : "أكبر من اللي يتوفر لك للرغبات كل شهر."))
                                .font(.subheadline)
                                .foregroundStyle(fits ? .green : .orange)
                        }
                    }
                } else if !priceText.isEmpty {
                    Text("اكتب السعر بالأرقام")
                        .foregroundStyle(.red)
                        .font(.footnote)
                }

                Section {
                    LabeledContent("المتاح للرغبات الحين", value: snapshot.availableForWishes.riyalText)
                    LabeledContent("ميزانية الرغبات بالشهر", value: max(plan.plannedWishBudget, .zero).riyalText)
                }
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
        case .buyNowTight: return "⚠️ تقدر، بس بيضيق عليك"
        case .waitNextCycle: return "⏳ أجّله للراتب الجاي"
        case .waitCycles(let n): return "⏳ أجّله \(n) شهور"
        case .makeItAGoal: return "🎯 خلّه هدف ادخار"
        }
    }

    private func explanation(_ result: AffordabilityResult, price: Money) -> String {
        switch result.verdict {
        case .buyNow, .buyNowTight:
            return "بيبقى لك \(result.remainingAfter.riyalText) للرغبات لين الراتب، وما يمس التزاماتك ولا ادخارك ولا مصروفك اليومي."
        case .waitNextCycle:
            return "ينقصك \((price - max(snapshot.availableForWishes, .zero)).riyalText). مع الراتب الجاي يتوفر لك."
        case .waitCycles:
            return "سعره أكبر من اللي يتوفر لك للرغبات في شهر واحد، فتحتاج تجمع له كم شهر."
        case .makeItAGoal:
            return "يحتاج أكثر من ٣ شهور من ميزانية الرغبات. أضفه في الأهداف عشان يتجمع له من الادخار."
        }
    }

    private func color(_ verdict: AffordVerdict) -> Color {
        switch verdict {
        case .buyNow: return .green
        case .buyNowTight, .waitNextCycle, .waitCycles: return .orange
        case .makeItAGoal: return .purple
        }
    }
}
