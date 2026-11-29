import SwiftUI
import SwiftData
import QistasCore

struct PlanView: View {
    @Environment(\.modelContext) private var context
    @Query private var settingsList: [PlanSettings]
    @Query(sort: \ObligationItem.createdAt) private var obligations: [ObligationItem]
    @Query(sort: \GoalItem.priority) private var goals: [GoalItem]
    @State private var showObligation = false
    @State private var showGoal = false

    var body: some View {
        NavigationStack {
            Form {
                if let settings = settingsList.first {
                    SalarySection(settings: settings)
                    summary(settings)
                }

                Section {
                    ForEach(obligations) { item in
                        HStack {
                            VStack(alignment: .leading) {
                                Text(item.name)
                                Text("\(item.category) · \(item.detail)").font(.caption).foregroundStyle(.secondary)
                            }
                            Spacer()
                            Text(item.monthlyShare.formatted).monospacedDigit()
                        }
                    }
                    .onDelete { offsets in offsets.forEach { context.delete(obligations[$0]) } }
                    Button("إضافة التزام", systemImage: "plus") { showObligation = true }
                } header: {
                    Text("الالتزامات")
                } footer: {
                    Text("المصاريف اللي تنصرف على تصنيف الالتزام (مثل «بنزين») تنحسب منه تلقائياً.")
                }

                Section("الأهداف (بالترتيب)") {
                    ForEach(goals) { goal in
                        HStack {
                            Text("\(goal.priority).")
                            Text(goal.name)
                            Spacer()
                            Text(Money(halalas: goal.targetHalalas).formatted).monospacedDigit()
                        }
                    }
                    .onDelete { offsets in offsets.forEach { context.delete(goals[$0]) } }
                    Button("إضافة هدف", systemImage: "plus") { showGoal = true }
                }
            }
            .navigationTitle("الخطة")
            .sheet(isPresented: $showObligation) { ObligationForm() }
            .sheet(isPresented: $showGoal) { GoalForm(nextPriority: (goals.map(\.priority).max() ?? 0) + 1) }
            .onAppear { _ = Ledger.settings(in: context) }
        }
    }

    private func summary(_ settings: PlanSettings) -> some View {
        let plan = Ledger.plan(settings: settings, obligations: obligations)
        return Section("الخلاصة الشهرية") {
            LabeledContent("الراتب", value: plan.salary.riyalText)
            LabeledContent("الالتزامات", value: "- " + plan.plannedObligations.riyalText)
            LabeledContent("الادخار", value: "- " + plan.savingsTarget.riyalText)
            LabeledContent("المصروف اليومي", value: "- " + plan.dailyBudget.riyalText)
            LabeledContent("يبقى للرغبات", value: plan.plannedWishBudget.riyalText)
                .fontWeight(.semibold)
                .foregroundStyle(plan.plannedWishBudget.isNegative ? .red : .green)
        }
    }
}

struct SalarySection: View {
    @Bindable var settings: PlanSettings

    var body: some View {
        Section("الراتب والتوزيع") {
            RiyalField(title: "الراتب", halalas: $settings.salaryHalalas)
            Stepper("ينزل يوم \(settings.payday)", value: $settings.payday, in: 1...31)
            RiyalField(title: "المصروف اليومي بالشهر", halalas: $settings.dailyBudgetHalalas)
            RiyalField(title: "الادخار بالشهر", halalas: $settings.savingsTargetHalalas)
        }
        Section {
            TextField("آخر أرقام الحساب الأساسي", text: $settings.mainAccount)
                .keyboardType(.numberPad)
                .keyboardDoneButton()
            TextField("آخر أرقام حساب الادخار", text: $settings.savingsAccount)
                .keyboardType(.numberPad)
                .keyboardDoneButton()
        } header: {
            Text("الحسابات")
        } footer: {
            Text("عشان يعرف قسطاس التحويلات بين حساباتك، ويحسب كم سحبت من الادخار.")
        }
    }
}

struct ObligationForm: View {
    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss
    @State private var name = ""
    @State private var category = ""
    @State private var halalas = 0
    @State private var schedule: ObligationSchedule = .monthly
    @State private var installmentsLeft = 4
    @State private var coversMonths = 3

    private let suggestions = ["إيجار", "بنزين", "جوال", "أقساط", "اشتراكات", "نادي", "مطعم", "حلاقة", "غسيل سيارة", "مصروف الأهل"]

    var body: some View {
        NavigationStack {
            Form {
                TextField("الاسم (مثل: إيجار)", text: $name)
                TextField("التصنيف", text: $category)
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack {
                        ForEach(suggestions, id: \.self) { s in
                            Button(s) {
                                category = s
                                if name.isEmpty { name = s }
                            }
                            .buttonStyle(.bordered)
                            .font(.caption)
                        }
                    }
                }
                RiyalField(title: "المبلغ", halalas: $halalas)
                Picker("الدفع", selection: $schedule) {
                    ForEach(ObligationSchedule.allCases) { Text($0.arabicName).tag($0) }
                }
                if schedule == .installments {
                    Stepper("باقي \(installmentsLeft) دفعات", value: $installmentsLeft, in: 1...60)
                }
                if schedule == .lumpSum {
                    Stepper("تغطي \(coversMonths) شهور", value: $coversMonths, in: 2...24)
                }
            }
            .navigationTitle("التزام جديد")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("إلغاء") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("حفظ") {
                        let item = ObligationItem(
                            name: name,
                            category: category.isEmpty ? name : category,
                            amount: Money(halalas: halalas),
                            schedule: schedule,
                            installmentsLeft: installmentsLeft,
                            coversMonths: coversMonths
                        )
                        context.insert(item)
                        dismiss()
                    }
                    .disabled(name.isEmpty || halalas <= 0)
                }
            }
        }
    }
}

struct GoalForm: View {
    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss
    let nextPriority: Int
    @State private var name = ""
    @State private var target = 0
    @State private var saved = 0
    @State private var priority = 1

    var body: some View {
        NavigationStack {
            Form {
                TextField("الهدف (مثل: جوال)", text: $name)
                RiyalField(title: "المبلغ المطلوب", halalas: $target)
                RiyalField(title: "جمعت منه", halalas: $saved)
                Stepper("الأولوية \(priority)", value: $priority, in: 1...20)
            }
            .navigationTitle("هدف جديد")
            .navigationBarTitleDisplayMode(.inline)
            .onAppear { priority = nextPriority }
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("إلغاء") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("حفظ") {
                        context.insert(GoalItem(name: name, target: Money(halalas: target), saved: Money(halalas: saved), priority: priority))
                        dismiss()
                    }
                    .disabled(name.isEmpty || target <= 0)
                }
            }
        }
    }
}
