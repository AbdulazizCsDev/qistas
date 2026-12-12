import SwiftUI
import SwiftData
import QistasCore

struct TransactionsView: View {
    @Environment(\.modelContext) private var context
    @Query(sort: \TransactionItem.date, order: .reverse) private var transactions: [TransactionItem]
    @State private var showPaste = false
    @State private var showManual = false
    @State private var editing: TransactionItem?

    var body: some View {
        NavigationStack {
            List {
                if transactions.isEmpty {
                    ContentUnavailableView(
                        "ما فيه عمليات",
                        systemImage: "tray",
                        description: Text("الصق رسالة من الراجحي، أو فعّل الأتمتة في تطبيق الاختصارات عشان تتسجل الرسائل لحالها.")
                    )
                }
                ForEach(transactions) { item in
                    TransactionRow(item: item)
                        .contentShape(Rectangle())
                        .onTapGesture { editing = item }
                }
                .onDelete { offsets in
                    for index in offsets { context.delete(transactions[index]) }
                }
            }
            .navigationTitle("العمليات")
            .toolbar {
                ToolbarItemGroup(placement: .primaryAction) {
                    Button { showPaste = true } label: { Label("الصق رسالة", systemImage: "doc.on.clipboard") }
                    Button { showManual = true } label: { Label("إضافة يدوية", systemImage: "plus") }
                }
            }
            .sheet(isPresented: $showPaste) { PasteSMSView() }
            .sheet(isPresented: $showManual) { ManualEntryView() }
            .sheet(item: $editing) { item in EditTransactionView(item: item) }
        }
    }
}

struct TransactionRow: View {
    let item: TransactionItem

    var body: some View {
        HStack {
            VStack(alignment: .leading, spacing: 2) {
                Text(item.title).lineLimit(1)
                Text("\(item.category) · \(item.bucket.arabicName)")
                    .font(.caption)
                    .foregroundStyle(item.bucket.tint)
            }
            Spacer()
            VStack(alignment: .trailing, spacing: 2) {
                Text(amountText)
                    .monospacedDigit()
                    .foregroundStyle(item.kind.direction == .inflow ? .green : .primary)
                Text(item.date, format: .dateTime.day().month(.abbreviated).hour().minute())
                    .font(.caption2)
                    .foregroundStyle(.secondary)
            }
        }
        .opacity(item.bucket == .ignored || item.bucket == .transfer ? 0.55 : 1)
    }

    private var amountText: String {
        if item.kind == .unknown && item.total == .zero { return "—" }
        switch item.kind.direction {
        case .inflow: return "+" + item.total.formatted
        case .outflow: return "-" + item.total.formatted
        case .neutral: return item.total.formatted
        }
    }
}

struct PasteSMSView: View {
    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss
    @State private var text = ""
    @State private var result: String?

    var body: some View {
        NavigationStack {
            Form {
                Section("نص رسالة الراجحي") {
                    TextEditor(text: $text)
                        .frame(minHeight: 160)
                }
                if let result {
                    Text(result).foregroundStyle(.secondary)
                }
            }
            .navigationTitle("الصق رسالة")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("إغلاق") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("سجّل") {
                        if let item = Ledger.ingest(sms: text, context: context), item.kind != .unknown {
                            dismiss()
                        } else {
                            result = "ما قدرت أقرأ الرسالة. إذا كانت عملية مالية، انحفظت في العمليات للمراجعة."
                        }
                    }
                    .disabled(text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                }
            }
        }
    }
}

struct ManualEntryView: View {
    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss
    @Query(sort: \ObligationItem.createdAt) private var obligations: [ObligationItem]
    @State private var title = ""
    @State private var halalas = 0
    @State private var bucket: Bucket = .daily
    @State private var category = "أخرى"
    @State private var date = Date()

    private let buckets: [Bucket] = [.daily, .obligation, .wish, .income]

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    RiyalField(title: "المبلغ", halalas: $halalas)
                    TextField("وش هي؟ (اختياري)", text: $title)
                }

                Section {
                    Picker("ينحسب من", selection: $bucket) {
                        ForEach(buckets, id: \.self) { b in
                            Text(b.arabicName).tag(b)
                        }
                    }
                    .pickerStyle(.segmented)
                    ChipPicker(options: categories, selection: $category)
                } header: {
                    Text("ينحسب من")
                } footer: {
                    Text(bucketExplanation)
                }

                DatePicker("التاريخ", selection: $date, in: ...Date(), displayedComponents: .date)
            }
            .navigationTitle("إضافة يدوية")
            .navigationBarTitleDisplayMode(.inline)
            .onChange(of: bucket) { _, newBucket in
                let options = options(for: newBucket)
                if !options.contains(category) { category = options.first ?? "أخرى" }
            }
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("إلغاء") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("حفظ") {
                        let kind: TransactionKind = bucket == .income ? .incomingTransfer : .manual
                        let name = title.trimmingCharacters(in: .whitespaces)
                        let item = TransactionItem(date: date, amount: Money(halalas: halalas), kind: kind, bucket: bucket, category: category, counterparty: name)
                        context.insert(item)
                        dismiss()
                    }
                    .disabled(halalas <= 0)
                }
            }
        }
    }

    private var categories: [String] { options(for: bucket) }

    /// For obligations, the person's own obligation names come first, so the
    /// payment counts toward the right line in the plan.
    private func options(for bucket: Bucket) -> [String] {
        if bucket == .obligation {
            return ObligationCategories.merged(with: obligations.map(\.category))
        }
        return bucket.suggestedCategories
    }

    private var bucketExplanation: String {
        switch bucket {
        case .daily: return "أكل وقهوة وبقالة وأي مصروف صغير."
        case .obligation: return "ينخصم من الالتزام اللي بنفس الاسم في خطتك."
        case .wish: return "شي تبيه مو ضروري، ينخصم من المتاح للرغبات."
        case .income: return "فلوس وصلتك غير الراتب، تزيد المتاح للرغبات."
        default: return ""
        }
    }
}

struct EditTransactionView: View {
    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss
    @Bindable var item: TransactionItem
    @Query(sort: \ObligationItem.createdAt) private var obligations: [ObligationItem]
    @State private var rememberRule = true

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    LabeledContent("المبلغ", value: item.total.riyalText)
                    LabeledContent("النوع", value: item.kind.arabicName)
                    if !item.card.isEmpty { LabeledContent("البطاقة", value: item.card) }
                }
                Section("التصنيف") {
                    TextField("التصنيف", text: $item.category)
                    if item.bucket == .obligation {
                        ChipPicker(
                            options: ObligationCategories.merged(with: obligations.map(\.category)),
                            selection: $item.category
                        )
                    }
                    Picker("يحسب كـ", selection: Binding(get: { item.bucket }, set: { item.bucket = $0; item.needsReview = false })) {
                        ForEach(Bucket.allCases.filter { $0 != .review }, id: \.self) { b in
                            Text(b.arabicName).tag(b)
                        }
                    }
                    if !item.counterparty.isEmpty {
                        Toggle("طبّقه على كل عمليات «\(item.counterparty)» الجاية", isOn: $rememberRule)
                    }
                }
                if !item.rawText.isEmpty {
                    Section("نص الرسالة") {
                        Text(item.rawText).font(.footnote).textSelection(.enabled)
                    }
                }
            }
            .navigationTitle(item.title)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("تم") {
                        if rememberRule { Ledger.remember(item, context: context) }
                        dismiss()
                    }
                }
            }
        }
    }
}
