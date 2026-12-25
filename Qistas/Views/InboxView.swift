import SwiftUI
import SwiftData
import QistasCore

/// The heart of the app: every bank message lands here. New shops and people get one
/// question at a time, and everything already answered is sorted below.
struct InboxView: View {
    @Environment(\.modelContext) private var context
    @Query(sort: \TransactionItem.date, order: .reverse) private var transactions: [TransactionItem]
    @Query private var settingsList: [PlanSettings]
    @State private var sheet: InboxSheet?
    @State private var opened: TransactionItem?
    @State private var later: [PersistentIdentifier] = []
    @State private var answered: Ledger.Answered?
    @State private var order: Order = .date

    enum Order: String, CaseIterable {
        case date = "بالوقت"
        case category = "وين راحت"
    }

    enum InboxSheet: String, Identifiable {
        case paste, manual, learned, setup
        var id: String { rawValue }
    }

    var body: some View {
        NavigationStack {
            List {
                if transactions.isEmpty {
                    welcome
                } else {
                    questionSection
                    sortedSections
                }
            }
            .navigationTitle("الرسايل")
            .toolbar { toolbar }
            .sheet(item: $sheet) { sheet in
                switch sheet {
                case .paste: PasteMessagesView()
                case .manual: ManualEntryView()
                case .learned: LearnedView()
                case .setup: SetupGuideView()
                }
            }
            .sheet(item: $opened) { item in
                MessageDetailView(item: item) { show($0) }
            }
            .safeAreaInset(edge: .bottom) { confirmation }
        }
    }

    private var toolbar: some ToolbarContent {
        ToolbarItemGroup(placement: .primaryAction) {
            Button("الصق رسايل", systemImage: "doc.on.clipboard") { sheet = .paste }
            Menu("المزيد", systemImage: "ellipsis.circle") {
                Button("إضافة يدوية", systemImage: "plus") { sheet = .manual }
                Button("وش تعلّم قسطاس", systemImage: "brain") { sheet = .learned }
                Button("خلّ الرسايل تدخل لحالها", systemImage: "bolt") { sheet = .setup }
            }
        }
    }

    // MARK: - Empty

    private var welcome: some View {
        Section {
            VStack(spacing: 14) {
                Image(systemName: "tray.and.arrow.down")
                    .font(.system(size: 44))
                    .foregroundStyle(.secondary)
                Text("خلّ رسايل البنك تجي هنا")
                    .font(.title3.bold())
                Text("كل محل جديد يسألك عنه قسطاس مرة وحدة «وش هذي؟»، وبعدها يعرفه لحاله.")
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
                Button { sheet = .setup } label: {
                    Text("خلّها تدخل لحالها").frame(maxWidth: .infinity)
                }
                .buttonStyle(.borderedProminent)
                Button { sheet = .paste } label: {
                    Text("الصق رسايل عندك").frame(maxWidth: .infinity)
                }
                .buttonStyle(.bordered)
            }
            .controlSize(.large)
            .padding(.vertical, 24)
        }
    }

    // MARK: - Questions

    /// Newest first, with the ones put off at the end.
    private var questions: [[TransactionItem]] {
        let all = Ledger.questions(transactions)
        return all.filter { !isLater($0) } + all.filter(isLater)
    }

    private func isLater(_ question: [TransactionItem]) -> Bool {
        question.first.map { later.contains($0.persistentModelID) } ?? false
    }

    @ViewBuilder
    private var questionSection: some View {
        let questions = questions
        if let current = questions.first, let item = current.first {
            Section {
                QuestionCard(
                    items: current,
                    lastAnswer: Ledger.lastAnswer(for: item, in: transactions),
                    canSkip: questions.count > 1,
                    onAnswered: show,
                    onSkip: { skip(item) }
                )
                .id(item.persistentModelID)
            } header: {
                Text(questions.count == 1 ? "باقي سؤال واحد" : "تنتظر جوابك: \(questions.count)")
            }
        }
    }

    private func skip(_ item: TransactionItem) {
        withAnimation {
            later.removeAll { $0 == item.persistentModelID }
            later.append(item.persistentModelID)
        }
    }

    private func show(_ result: Ledger.Answered) {
        withAnimation { answered = result }
    }

    @ViewBuilder
    private var confirmation: some View {
        if let answered {
            HStack {
                Image(systemName: "checkmark.circle.fill").foregroundStyle(.green)
                Text(answered.text)
                    .font(.subheadline)
                    .accessibilityIdentifier("confirmation")
                Spacer()
                Button("تراجع") {
                    withAnimation {
                        answered.undo()
                        self.answered = nil
                    }
                }
                .fontWeight(.semibold)
            }
            .padding(14)
            .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 16))
            .padding(.horizontal)
            .padding(.bottom, 8)
            .transition(.move(edge: .bottom).combined(with: .opacity))
            .task(id: answered.id) {
                try? await Task.sleep(for: .seconds(8))
                guard !Task.isCancelled else { return }
                withAnimation { self.answered = nil }
            }
        }
    }

    // MARK: - Sorted

    private var sorted: [TransactionItem] { transactions.filter { !$0.needsReview } }

    @ViewBuilder
    private var sortedSections: some View {
        if !sorted.isEmpty {
            Section {
                Picker("الترتيب", selection: $order) {
                    ForEach(Order.allCases, id: \.self) { Text($0.rawValue).tag($0) }
                }
                .pickerStyle(.segmented)
                .listRowInsets(EdgeInsets())
                .listRowBackground(Color.clear)
            }
            switch order {
            case .date: byDate
            case .category: byCategory
            }
        }
    }

    private var byDate: some View {
        let items = sorted
        return Section("مرتّبة") {
            ForEach(items) { item in row(item) }
                .onDelete { offsets in offsets.forEach { context.delete(items[$0]) } }
        }
    }

    /// This salary month's spending, biggest first, in the words the person chose.
    private var byCategory: some View {
        let cycle = Ledger.salaries(transactions, settings: settingsList.first).cycle(containing: Date())
        let groups = CategoryTotal.make(from: sorted.filter { cycle.contains($0.date) })
        return Section("من الراتب الأخير") {
            if groups.isEmpty {
                Text("ما فيه مصاريف مرتبة من الراتب الأخير.").foregroundStyle(.secondary)
            }
            ForEach(groups) { group in
                DisclosureGroup {
                    ForEach(group.items) { item in row(item) }
                } label: {
                    HStack {
                        Text(group.name)
                        Text(counted(group.items.count, one: "مرة", two: "مرتين", few: "مرات"))
                            .font(.caption)
                            .foregroundStyle(.secondary)
                        Spacer()
                        // More came back than went out, like a shared bill paid back.
                        Text(group.total.isNegative ? "رجع لك \(group.total.magnitude.wholeText)" : group.total.wholeText)
                            .monospacedDigit()
                    }
                }
            }
        }
    }

    private func row(_ item: TransactionItem) -> some View {
        Button { opened = item } label: { TransactionRow(item: item) }
            .foregroundStyle(.primary)
    }
}

/// What went to one kind of spending, less what others paid back.
struct CategoryTotal: Identifiable {
    var name: String
    var total: Money
    var items: [TransactionItem]
    var id: String { name }

    static func make(from transactions: [TransactionItem]) -> [CategoryTotal] {
        let spending: Set<Bucket> = [.daily, .obligation, .wish, .reimbursement]
        return Dictionary(grouping: transactions.filter { spending.contains($0.bucket) }, by: \.category)
            .map { name, items in
                let total = items.map { $0.bucket == .reimbursement ? Money.zero - $0.total : $0.total }.sum()
                return CategoryTotal(name: name, total: total, items: items)
            }
            .sorted { ($0.total, $1.name) > ($1.total, $0.name) }
    }
}

extension Ledger.Answered {
    var id: String { "\(name)-\(answer)-\(count)" }

    var text: String {
        if answer == AnswerOption.notMoneyCategory { return "تمام، ما راح أسألك عن مثلها." }
        guard count > 1 else { return "تمام، «\(answer)»." }
        let others = counted(count - 1, one: "عملية", two: "عمليتين", few: "عمليات")
        return "تمام، «\(answer)». ورتّبت معها \(others) بعد."
    }
}

extension Ledger.BatchSummary {
    var text: String {
        if added == 0 && repeated == 0 { return "ما لقيت عمليات في هالنص." }
        var parts = [added == 0 ? "ما فيه جديد" : "دخلت \(added)"]
        if repeated > 0 { parts.append("\(repeated) مسجلة من قبل") }
        if notMoney > 0 { parts.append("\(notMoney) مو عمليات وما حفظتها") }
        let counts = parts.joined(separator: "، ") + "."
        guard let salaryDate else { return counts }
        let day = salaryDate.formatted(Date.FormatStyle(locale: Locale(identifier: "ar_SA@numbers=latn;calendar=gregorian"), calendar: .riyadh, timeZone: Calendar.riyadh.timeZone).day().month(.wide))
        return counts + " وشهرك صار يبدأ من راتبك يوم \(day)."
    }
}

struct TransactionRow: View {
    let item: TransactionItem

    var body: some View {
        HStack {
            VStack(alignment: .leading, spacing: 2) {
                Text(item.title).lineLimit(1)
                Text(item.category)
                    .font(.caption)
                    .foregroundStyle(item.bucket.tint)
            }
            Spacer()
            VStack(alignment: .trailing, spacing: 2) {
                Text(amountText)
                    .monospacedDigit()
                    .foregroundStyle(item.direction == .inflow ? .green : .primary)
                Text(item.date, format: .dateTime.day().month(.abbreviated).hour().minute())
                    .font(.caption2)
                    .foregroundStyle(.secondary)
            }
        }
        .contentShape(Rectangle())
        .opacity(item.bucket == .ignored || item.bucket == .transfer ? 0.55 : 1)
    }

    private var amountText: String {
        if item.kind == .unknown && item.total == .zero { return "—" }
        switch item.direction {
        case .inflow: return "+" + item.total.formatted
        case .outflow: return "-" + item.total.formatted
        case .neutral: return item.total.formatted
        }
    }
}
