import SwiftUI
import SwiftData
import QistasCore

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
            WaterForm {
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
            .onWater()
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
        case .daily: return "أكل وقهوة وبقالة وأي مصروف صغير. ينخصم من أسبوعه."
        case .obligation: return "ينخصم من الالتزام اللي بنفس الاسم في خطتك."
        case .wish: return "شي تبيه مو ضروري. ينخصم من أسبوعه مثل أي مصروف."
        case .income: return "فلوس وصلتك غير الراتب، تتوزع على أسابيعك الباقية."
        default: return ""
        }
    }
}
