import SwiftUI
import SwiftData
import QistasCore

/// The plan, in the order the salary is split:
/// الراتب ← الالتزامات ← الادخار ← المفاجآت ← الأهداف ← اللي يبقى للصرف، مقسوم على الأسابيع.
struct PlanView: View {
    @Environment(\.modelContext) private var context
    @Query private var settingsList: [PlanSettings]
    @Query(sort: \ObligationItem.createdAt) private var obligations: [ObligationItem]
    @Query(sort: \GoalItem.priority) private var goals: [GoalItem]
    @State private var addingObligation = false
    @State private var addingGoal = false
    @State private var editingObligation: ObligationItem?
    @State private var editingGoal: GoalItem?
    @State private var openFund = false

    var body: some View {
        NavigationStack {
            WaterForm {
                if let settings = settingsList.first {
                    SalarySection(settings: settings)
                }

                obligationsSection

                if let settings = settingsList.first {
                    SavingsSection(settings: settings)
                    surprisesSection(settings)
                }

                goalsSection

                if let settings = settingsList.first {
                    summary(settings)
                    AccountsSection(settings: settings)
                }
            }
            .onWater()
            .navigationTitle("الخطة")
            .sheet(isPresented: $addingObligation) {
                ObligationForm(existing: nil, ownCategories: ownCategories)
            }
            .sheet(item: $editingObligation) { item in
                ObligationForm(existing: item, ownCategories: ownCategories)
            }
            .sheet(isPresented: $openFund) { FundSheet() }
            .sheet(isPresented: $addingGoal) {
                GoalForm(existing: nil, nextPriority: (goals.map(\.priority).max() ?? 0) + 1)
            }
            .sheet(item: $editingGoal) { goal in
                GoalForm(existing: goal, nextPriority: goal.priority)
            }
            .onAppear { _ = Ledger.settings(in: context) }
        }
    }

    private var ownCategories: [String] { obligations.map(\.category) }

    private var obligationsSection: some View {
        Section {
            ForEach(obligations) { item in
                Button { editingObligation = item } label: {
                    HStack(spacing: 12) {
                        Image(systemName: Symbols.symbol(item.name, item.category, fallback: "calendar"))
                            .foregroundStyle(Water.obligation).frame(width: 26).accessibilityHidden(true)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(item.name)
                            Text(item.detail)
                                .font(.app(.caption))
                                .foregroundStyle(.secondary)
                        }
                        Spacer()
                        Text(item.monthlyShare.wholeText)
                            .monospacedDigit()
                    }
                    .contentShape(Rectangle())
                }
                .foregroundStyle(.primary)
            }
            .onDelete { offsets in offsets.forEach { context.delete(obligations[$0]) } }
            Button("إضافة التزام", systemImage: "plus") { addingObligation = true }
        } header: {
            Label("2. الالتزامات", systemImage: "house.fill")
        } footer: {
            if obligations.isEmpty {
                Text("الإيجار والجوال والأقساط والبنزين وأي شي ثابت كل شهر.")
            } else {
                let total = obligations.map(\.monthlyShare).sum()
                Text("المجموع \(total.wholeText) بالشهر. اضغط على أي التزام لتعديله، واسحبه يسار للحذف.")
            }
        }
    }

    /// What the next salary puts aside.
    private func surprises(_ settings: PlanSettings) -> Money { settings.fundSettings.last?.amount ?? .zero }

    private func surprisesSection(_ settings: PlanSettings) -> some View {
        Section {
            Button { openFund = true } label: {
                HStack(spacing: 12) {
                    Image(systemName: "umbrella.fill").foregroundStyle(Water.fund).frame(width: 26).accessibilityHidden(true)
                    Text("خانة المفاجآت")
                    Spacer()
                    Text(surprises(settings) > .zero ? surprises(settings).wholeText : "ما بدأتها").monospacedDigit().foregroundStyle(.secondary)
                    Image(systemName: "chevron.forward").font(.system(size: 12, weight: .bold)).foregroundStyle(.secondary)
                }
                .contentShape(Rectangle())
            }
            .foregroundStyle(.primary)
            .accessibilityIdentifier("openFund")
        } header: {
            Label("4. المفاجآت (اختياري)", systemImage: "umbrella.fill")
        } footer: {
            Text("مبلغ ينحجز من كل راتب للأشياء اللي ما تتوقعها، واللي يبقى منه يروح للشهر الجاي.")
        }
    }

    private var goalsSection: some View {
        Section {
            ForEach(goals) { goal in
                Button { editingGoal = goal } label: {
                    HStack(spacing: 12) {
                        Image(systemName: Symbols.symbol(goal.name, fallback: "star.fill"))
                            .foregroundStyle(Water.savings).frame(width: 26).accessibilityHidden(true)
                        Text(goal.name)
                        Spacer()
                        let saved = Money(halalas: goal.savedHalalas)
                        let target = Money(halalas: goal.targetHalalas)
                        Text(saved > .zero ? "\(saved.wholeFormatted) من \(target.wholeText)" : target.wholeText)
                            .monospacedDigit()
                            .foregroundStyle(.secondary)
                    }
                    .contentShape(Rectangle())
                }
                .foregroundStyle(.primary)
            }
            .onDelete { offsets in offsets.forEach { context.delete(goals[$0]) } }
            Button("إضافة هدف", systemImage: "plus") { addingGoal = true }
        } header: {
            Label("5. الأهداف", systemImage: "star.fill")
        } footer: {
            Text("تتجمع من الادخار بالترتيب: الأول يخلص، بعدين اللي بعده.")
        }
    }

    private func summary(_ settings: PlanSettings) -> some View {
        let plan = Ledger.plan(settings: settings, obligations: obligations, surprises: surprises(settings))
        let left = plan.plannedSpending
        return Section {
            LabeledContent("الراتب", value: plan.salary.wholeText)
            LabeledContent("الالتزامات", value: "− " + plan.plannedObligations.wholeText)
            LabeledContent("الادخار", value: "− " + plan.savingsTarget.wholeText)
            if plan.surprises > .zero { LabeledContent("المفاجآت", value: "− " + plan.surprises.wholeText) }
            LabeledContent("يبقى للصرف", value: left.wholeText)
                .fontWeight(.semibold)
                .foregroundStyle(left.isNegative ? .red : Water.good)
        } header: {
            Label("6. النتيجة كل شهر", systemImage: "drop.fill")
        } footer: {
            if left.isNegative {
                Text("الخطة أكبر من الراتب بـ \(left.magnitude.wholeText). خفّف الادخار أو أحد الالتزامات.")
                    .foregroundStyle(.red)
            } else {
                Text("يعني تقريبًا \(plan.plannedWeek.wholeText) كل أسبوع، على كل شي غير التزاماتك.")
            }
        }
        .monospacedDigit()
    }
}

struct SalarySection: View {
    @Bindable var settings: PlanSettings

    var body: some View {
        Section {
            RiyalField(title: "الراتب", halalas: $settings.salaryHalalas)
            Picker("ينزل عادة يوم", selection: $settings.payday) {
                ForEach(1...31, id: \.self) { Text("\($0)").tag($0) }
            }
        } header: {
            Label("1. الراتب", systemImage: "wallet.pass.fill")
        } footer: {
            Text("إذا وصلت رسالة الراتب، المبلغ وبداية الشهر يتبعونها لحالهم، حتى لو نزل بدري أو تأخر.")
        }
    }
}

struct SavingsSection: View {
    @Bindable var settings: PlanSettings

    var body: some View {
        Section {
            RiyalField(title: "الادخار", halalas: $settings.savingsTargetHalalas)
        } header: {
            Label("3. الادخار (كل شهر)", systemImage: "banknote.fill")
        } footer: {
            Text("ينحجز من أول الشهر قبل الصرف.")
        }
    }
}

struct AccountsSection: View {
    @Bindable var settings: PlanSettings

    var body: some View {
        Section {
            digits("آخر أرقام الحساب الأساسي", $settings.mainAccount)
                .accessibilityIdentifier("mainAccount")
            digits("آخر أرقام حساب الادخار", $settings.savingsAccount)
                .accessibilityIdentifier("savingsAccount")
        } header: {
            Text("الحسابات (اختياري)")
        } footer: {
            Text("آخر 4 أرقام تكفي. عشان يعرف قسطاس التحويلات بين حساباتك، ويحسب كم سحبت من الادخار.")
        }
    }

    /// The title stays beside the field, and the digits are trailing for the same reason as
    /// in `RiyalField`.
    private func digits(_ title: String, _ text: Binding<String>) -> some View {
        HStack {
            Text(title)
            TextField("0000", text: text)
                .keyboardType(.numberPad)
                .multilineTextAlignment(.trailing)
                .monospacedDigit()
                .keyboardDoneButton()
        }
    }
}

struct ObligationForm: View {
    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss
    let existing: ObligationItem?
    let ownCategories: [String]
    @State private var name: String
    @State private var category: String
    @State private var halalas: Int
    @State private var schedule: ObligationSchedule
    @State private var installmentsLeft: Int
    @State private var coversMonths: Int

    init(existing: ObligationItem?, ownCategories: [String]) {
        self.existing = existing
        self.ownCategories = ownCategories
        _name = State(initialValue: existing?.name ?? "")
        _category = State(initialValue: existing?.category ?? "")
        _halalas = State(initialValue: existing?.amountHalalas ?? 0)
        _schedule = State(initialValue: existing?.schedule ?? .monthly)
        _installmentsLeft = State(initialValue: max(existing?.installmentsLeft ?? 4, 1))
        _coversMonths = State(initialValue: max(existing?.coversMonths ?? 3, 2))
    }

    var body: some View {
        NavigationStack {
            WaterForm {
                Section {
                    ChipPicker(
                        options: ObligationCategories.merged(with: ownCategories),
                        selection: Binding(
                            get: { category },
                            set: { picked in
                                // Follow the chip while the name still matches the old one.
                                if name.isEmpty || name == category { name = picked }
                                category = picked
                            }
                        )
                    )
                    TextField("الاسم (مثل: إيجار)", text: $name)
                } header: {
                    Text("وش هو؟")
                } footer: {
                    if !effectiveCategory.isEmpty {
                        Text("مشترياتك المصنفة «\(effectiveCategory)» تنحسب من هذا الالتزام، مو من مصروف أسبوعك.")
                    }
                }

                Section {
                    Picker("طريقة الدفع", selection: $schedule) {
                        ForEach(ObligationSchedule.allCases) { Text($0.arabicName).tag($0) }
                    }
                    .pickerStyle(.segmented)
                    RiyalField(title: schedule.amountTitle, halalas: $halalas)
                    if schedule == .installments {
                        Stepper("باقي \(installmentsLeft) دفعات", value: $installmentsLeft, in: 1...60)
                    }
                    if schedule == .lumpSum {
                        Stepper("تغطي \(coversMonths) شهور", value: $coversMonths, in: 2...24)
                    }
                } header: {
                    Text("كم وكيف تدفعه؟")
                } footer: {
                    VStack(alignment: .leading, spacing: 4) {
                        Text(schedule.explanation)
                        if schedule == .lumpSum, halalas > 0 {
                            Text("يعني \((Money(halalas: halalas) / coversMonths).wholeText) بالشهر في خطتك.")
                                .fontWeight(.semibold)
                        }
                    }
                }

                if let message = problem, !(name.isEmpty && halalas == 0) {
                    Text(message)
                        .font(.app(.footnote))
                        .foregroundStyle(.red)
                }
            }
            .onWater()
            .navigationTitle(existing == nil ? "التزام جديد" : "تعديل الالتزام")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("إلغاء") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("حفظ") { save() }
                        .disabled(problem != nil)
                }
            }
        }
    }

    private var trimmedName: String { name.trimmingCharacters(in: .whitespaces) }
    private var effectiveCategory: String { category.isEmpty ? trimmedName : category }

    private var problem: String? {
        if trimmedName.isEmpty { return "اكتب اسم الالتزام أو اختر واحد من فوق." }
        if halalas <= 0 { return "اكتب المبلغ." }
        return nil
    }

    private func save() {
        let item = existing ?? ObligationItem(name: "", category: "", amount: .zero, schedule: .monthly)
        item.name = trimmedName
        item.category = effectiveCategory
        item.amountHalalas = halalas
        item.scheduleRaw = schedule.rawValue
        item.installmentsLeft = installmentsLeft
        item.coversMonths = coversMonths
        if existing == nil { context.insert(item) }
        dismiss()
    }
}

struct GoalForm: View {
    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss
    let existing: GoalItem?
    @State private var name: String
    @State private var target: Int
    @State private var saved: Int
    @State private var priority: Int

    init(existing: GoalItem?, nextPriority: Int) {
        self.existing = existing
        _name = State(initialValue: existing?.name ?? "")
        _target = State(initialValue: existing?.targetHalalas ?? 0)
        _saved = State(initialValue: existing?.savedHalalas ?? 0)
        _priority = State(initialValue: existing?.priority ?? nextPriority)
    }

    var body: some View {
        NavigationStack {
            WaterForm {
                Section {
                    TextField("الهدف (مثل: جوال جديد)", text: $name)
                    RiyalField(title: "كم يكلف؟", halalas: $target)
                    RiyalField(title: "جمعت له لين الحين", halalas: $saved, hint: "اتركه فاضي لو ما بديت.")
                }
                Section {
                    Stepper("رقم \(priority) في الترتيب", value: $priority, in: 1...20)
                } footer: {
                    Text("رقم 1 يتجمع له أول.")
                }
                if let problem, !(name.isEmpty && target == 0) {
                    Text(problem)
                        .font(.app(.footnote))
                        .foregroundStyle(.red)
                }
            }
            .onWater()
            .navigationTitle(existing == nil ? "هدف جديد" : "تعديل الهدف")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("إلغاء") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("حفظ") { save() }
                        .disabled(problem != nil)
                }
            }
        }
    }

    private var trimmedName: String { name.trimmingCharacters(in: .whitespaces) }

    private var problem: String? {
        if trimmedName.isEmpty { return "اكتب اسم الهدف." }
        if target <= 0 { return "اكتب كم يكلف." }
        if saved > target { return "اللي جمعته أكبر من سعر الهدف." }
        return nil
    }

    private func save() {
        let goal = existing ?? GoalItem(name: "", target: .zero, priority: priority)
        goal.name = trimmedName
        goal.targetHalalas = target
        goal.savedHalalas = saved
        goal.priority = priority
        if existing == nil { context.insert(goal) }
        dismiss()
    }
}
