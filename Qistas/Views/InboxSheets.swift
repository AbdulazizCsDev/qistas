import SwiftUI
import SwiftData
import QistasCore

/// Takes any number of messages at once and says what became of them.
struct PasteMessagesView: View {
    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss
    @State private var text = ""
    @State private var summary: Ledger.BatchSummary?

    var body: some View {
        NavigationStack {
            WaterForm {
                Section {
                    PasteButton(payloadType: String.self) { strings in
                        Task { @MainActor in text = strings.joined(separator: "\n\n") }
                    }
                    TextEditor(text: $text)
                        .frame(minHeight: 200)
                        .accessibilityIdentifier("pasteField")
                } footer: {
                    Text("الصق رسالة أو مية رسالة ورا بعض. المكرر ما ينحسب مرتين، ورموز التحقق ما تنحفظ.")
                }
                if let summary {
                    Section {
                        Text(summary.text).accessibilityIdentifier("pasteResult")
                    }
                }
            }
            .onWater()
            .navigationTitle("الصق رسايل")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("إغلاق") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("سجّلها") {
                        let result = Ledger.ingestOld([text], context: context)
                        summary = result
                        if result.added > 0 { text = "" }
                    }
                    .disabled(text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                }
            }
        }
    }
}

/// Every answer the app remembers. Deleting one makes it ask again.
struct LearnedView: View {
    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss
    @Query(sort: \MerchantRuleItem.keyword) private var rules: [MerchantRuleItem]

    var body: some View {
        NavigationStack {
            WaterList {
                if rules.isEmpty {
                    ContentUnavailableView(
                        "ما تعلّم شي للحين",
                        systemImage: "brain",
                        description: Text("كل جواب تعطيه عن محل جديد يطلع هنا.")
                    )
                } else {
                    Section {
                        ForEach(rules) { rule in
                            LabeledContent(name(rule.rule), value: rule.category)
                        }
                        .onDelete { offsets in offsets.forEach { context.delete(rules[$0]) } }
                    } footer: {
                        Text("اسحب أي واحد لليمين أو اليسار واحذفه، ويرجع يسألك عنه مع أول رسالة جديدة.")
                    }
                }
            }
            .onWater()
            .navigationTitle("وش تعلّم قسطاس")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("إغلاق") { dismiss() } }
            }
        }
    }

    private func name(_ rule: MerchantRule) -> String {
        switch rule.scope {
        case .text: return "رسايل بنفس الصيغة"
        case .incoming: return "من \(rule.keyword)"
        case .outgoing: return "إلى \(rule.keyword)"
        case .any, .purchase: return rule.keyword
        }
    }
}

/// How to make new messages arrive on their own, for someone who has not set it up.
struct SetupGuideView: View {
    @Environment(\.dismiss) private var dismiss

    private let steps = [
        "افتح تطبيق **الاختصارات**، ثم **الأتمتة**، ثم **+**.",
        "اختر **الرسالة**. اترك المرسل فاضي، وفي خانة **الرسالة تحتوي على** اكتب: شراء",
        "اختر **تشغيل فورًا**، ثم **التالي**.",
        "ابحث عن **سجّل رسالة بنك** من قسطاس واختره.",
        "في خانة **نص الرسالة** اختر **مدخل الاختصار**، ثم احفظ.",
        "كرر نفس الخطوات مرة ثانية، واكتب: حوالة",
    ]

    var body: some View {
        NavigationStack {
            WaterList {
                Section {
                    ForEach(Array(steps.enumerated()), id: \.offset) { index, step in
                        HStack(alignment: .firstTextBaseline, spacing: 12) {
                            Text("\(index + 1)")
                                .font(.app(.headline, .semibold))
                                .foregroundStyle(.tint)
                                .monospacedDigit()
                            Text(LocalizedStringKey(step))
                        }
                    }
                } header: {
                    Text("مرة وحدة، وبعدها كل رسالة جديدة تدخل لحالها")
                } footer: {
                    Text("الآيفون ما يسمح لأي تطبيق يفتح رسايلك بنفسه، فالاختصارات هي اللي ترسلها لقسطاس. كل شي يبقى على جوالك، ورموز التحقق ما تنحفظ.")
                }
                Section("الرسايل القديمة") {
                    Text("الأتمتة تبدأ من الرسايل الجاية. القديمة انسخها والصقها من زر **الصق رسايل**، كثيرة مرة وحدة.")
                }
            }
            .onWater()
            .navigationTitle("خلّها تدخل لحالها")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("إغلاق") { dismiss() } }
            }
        }
    }
}
