import SwiftUI
import SwiftData
import QistasCore

/// Every obligation by name: what is left to pay first, then what is paid.
struct ObligationsCard: View {
    let month: Ledger.Month
    let obligations: [ObligationItem]
    let transactions: [TransactionItem]
    let onOpen: (ObligationItem) -> Void
    let onUnmatched: () -> Void

    var body: some View {
        let lines = month.board.lines.filter { $0.planned > .zero || !$0.parts.isEmpty }
        let left = lines.filter { !$0.isDone }
        let done = lines.filter(\.isDone)

        VStack(alignment: .leading, spacing: 4) {
            HStack {
                Text("الالتزامات").font(.headline)
                Spacer()
                Text(left.isEmpty && !lines.isEmpty ? "كلها مدفوعة" : "باقي \(month.board.remaining.wholeText)")
                    .font(.subheadline)
                    .monospacedDigit()
                    .foregroundStyle(.secondary)
                    .accessibilityIdentifier("obligationsLeft")
            }
            .padding(.bottom, 4)

            if lines.isEmpty {
                Text("أضف التزاماتك من «الخطة»، وتشوف هنا وش اندفع ووش باقي.")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            }
            ForEach(left) { row($0) }
            ForEach(done) { row($0) }

            if !month.board.unmatched.isEmpty {
                Divider().padding(.vertical, 4)
                unmatchedRow
            }
        }
        .card()
    }

    @ViewBuilder
    private func row(_ line: ObligationLine) -> some View {
        if let item = obligations.first(where: { $0.stableID == line.id }) {
            let likely = Ledger.likelyPayment(for: line, in: month, transactions: transactions)
            Button { onOpen(item) } label: {
                HStack(spacing: 10) {
                    Image(systemName: line.isDone ? "checkmark.circle.fill" : likely != nil ? "questionmark.circle" : line.paid > .zero ? "circle.lefthalf.filled" : "circle")
                        .foregroundStyle(line.isDone ? .green : likely != nil ? .orange : .secondary)
                        .accessibilityHidden(true)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(line.name).foregroundStyle(line.isDone ? .secondary : .primary)
                        if likely != nil {
                            Text("فيه دفعة بنفس المبلغ، هي؟")
                                .font(.caption.weight(.semibold))
                        } else if !line.isDone, line.paid > .zero {
                            Text("دفعت \(line.paid.wholeFormatted) من \(line.planned.wholeText)")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        } else if !line.isDone, item.schedule == .lumpSum {
                            Text("تتجمع لدفعة \(item.amount.wholeText)")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                    }
                    Spacer()
                    Text((line.isDone ? line.paid : line.remaining).wholeText)
                        .monospacedDigit()
                        .foregroundStyle(line.isDone ? .secondary : .primary)
                }
                .frame(minHeight: 44)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityElement(children: .combine)
            .accessibilityValue(line.isDone ? "مدفوع" : "باقي")
            .accessibilityAddTraits(.isButton)
            .accessibilityIdentifier("obligation-\(line.name)")
        }
    }

    /// Counted on top of the plan, so a rent filed under another word would count twice.
    private var unmatchedRow: some View {
        let total = month.board.unmatched.map(\.amount).sum()
        let worthChecking = month.board.remaining > .zero
        return Button(action: onUnmatched) {
            HStack(spacing: 10) {
                Image(systemName: "questionmark.circle")
                    .foregroundStyle(worthChecking ? .orange : .secondary)
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 2) {
                    Text("دفعات مو في خطتك")
                    Text(worthChecking ? "إذا وحدة منها لالتزام فوق، اربطها عشان ما تنحسب مرتين." : "انحسبت مع التزاماتك هالشهر.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .multilineTextAlignment(.leading)
                }
                Spacer()
                Text(total.wholeText).monospacedDigit()
            }
            .frame(minHeight: 44)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isButton)
        .accessibilityIdentifier("unmatched")
    }
}

/// One obligation this month: its payments, and every way to correct them.
struct ObligationSheet: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.modelContext) private var context
    @Query private var settingsList: [PlanSettings]
    @Query(sort: \ObligationItem.createdAt) private var obligations: [ObligationItem]
    @Query(sort: \TransactionItem.date, order: .reverse) private var transactions: [TransactionItem]
    @Query(sort: \WeekDecisionItem.decidedAt) private var decisions: [WeekDecisionItem]
    let obligation: ObligationItem
    @State private var choosing = false
    @State private var editing = false
    @State private var opened: TransactionItem?

    var body: some View {
        NavigationStack {
            Form {
                if let settings = settingsList.first {
                    let month = Ledger.month(transactions: transactions, settings: settings, obligations: obligations, decisions: decisions)
                    if let line = month.board.lines.first(where: { $0.id == obligation.stableID }) {
                        content(line, month)
                    }
                }
            }
            .navigationTitle(obligation.name)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("إغلاق") { dismiss() } }
                ToolbarItem(placement: .primaryAction) { Button("تعديل") { editing = true } }
            }
            .sheet(isPresented: $editing) {
                ObligationForm(existing: obligation, ownCategories: obligations.map(\.category))
            }
            .sheet(isPresented: $choosing) { ChoosePaymentView(obligation: obligation) }
            .sheet(item: $opened) { MessageDetailView(item: $0) { _ in } }
        }
    }

    @ViewBuilder
    private func content(_ line: ObligationLine, _ month: Ledger.Month) -> some View {
        if let likely = Ledger.likelyPayment(for: line, in: month, transactions: transactions) {
            Section("هي هذي؟") {
                TransactionRow(item: likely)
                Button("إيه، هذي دفعة \(obligation.name)") {
                    withAnimation { _ = Ledger.link(likely, to: obligation, reach: .justThis, context: context) }
                }
                .accessibilityIdentifier("linkLikely")
            }
        }

        Section {
            LabeledContent("هالشهر", value: line.planned.wholeText)
            LabeledContent("دفعت", value: line.paid.wholeText)
            LabeledContent("باقي", value: line.remaining.wholeText).fontWeight(.semibold)
        } footer: {
            switch line.mark {
            case .paid: Text("قلت لي إنك دفعته. لو وصلت رسالته بعدين ما تنحسب مرتين.")
            case .settled: Text("قلت لي إنه خلص هالشهر بأقل من المكتوب، والباقي رجع لمصروفك.")
            case nil: EmptyView()
            }
        }
        .monospacedDigit()

        if !line.parts.isEmpty {
            Section {
                ForEach(line.parts, id: \.payment) { part in
                    let item = transactions[part.payment]
                    Button { opened = item } label: { TransactionRow(item: item) }
                        .foregroundStyle(.primary)
                }
            } header: {
                Text("الدفعات")
            } footer: {
                Text("وحدة منها مو لهالالتزام؟ اضغط عليها وغيّرها.")
            }
        }

        Section {
            if line.mark != nil {
                Button("تراجع، ما دفعته كامل للحين") { withAnimation { Ledger.mark(obligation, nil) } }
            } else if !line.isDone {
                Button("اختر دفعته من رسايلك") { choosing = true }
                if line.paid > .zero {
                    Button("خلاص، ما بقي منه شي هالشهر") { withAnimation { Ledger.mark(obligation, .settled) } }
                } else {
                    Button("دفعته، وما له رسالة") { withAnimation { Ledger.mark(obligation, .paid) } }
                }
            }
        }
    }
}

/// This month's payments, the closest amounts first.
struct ChoosePaymentView: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.modelContext) private var context
    @Query private var settingsList: [PlanSettings]
    @Query(sort: \ObligationItem.createdAt) private var obligations: [ObligationItem]
    @Query(sort: \TransactionItem.date, order: .reverse) private var transactions: [TransactionItem]
    @Query(sort: \WeekDecisionItem.decidedAt) private var decisions: [WeekDecisionItem]
    let obligation: ObligationItem
    @State private var picked: TransactionItem?

    var body: some View {
        NavigationStack {
            List {
                let items = payments
                if items.isEmpty {
                    ContentUnavailableView("ما فيه دفعات", systemImage: "tray", description: Text("ما فيه رسايل دفع من راتبك الأخير غير اللي انحسبت لالتزاماتك."))
                }
                ForEach(items) { item in
                    Button { pick(item) } label: { TransactionRow(item: item) }
                        .foregroundStyle(.primary)
                }
            }
            .navigationTitle("وين دفعة \(obligation.name)؟")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("إلغاء") { dismiss() } }
            }
            .confirmationDialog(
                "المرات الجاية من «\(picked?.counterparty ?? "")»؟",
                isPresented: Binding(get: { picked != nil }, set: { if !$0 { picked = nil } }),
                titleVisibility: .visible,
                presenting: picked
            ) { item in
                Button("هذي بس") { link(item, .justThis) }
                Button("كلها لـ\(obligation.name)") { link(item, .everyTime) }
                Button("إلغاء", role: .cancel) {}
            }
        }
    }

    private var payments: [TransactionItem] {
        guard let settings = settingsList.first else { return [] }
        let month = Ledger.month(transactions: transactions, settings: settings, obligations: obligations, decisions: decisions)
        return Ledger.payable(in: month, transactions: transactions)
            .sorted { ($0.total - obligation.monthlyShare).magnitude < ($1.total - obligation.monthlyShare).magnitude }
    }

    private func pick(_ item: TransactionItem) {
        if item.learningKey == nil || item.counterparty.isEmpty { link(item, .justThis) } else { picked = item }
    }

    private func link(_ item: TransactionItem, _ reach: AnswerReach) {
        _ = Ledger.link(item, to: obligation, reach: reach, context: context)
        dismiss()
    }
}

/// Fixed payments that match nothing in the plan. Opening one asks which obligation it is.
struct UnmatchedPaymentsView: View {
    @Environment(\.dismiss) private var dismiss
    @Query private var settingsList: [PlanSettings]
    @Query(sort: \ObligationItem.createdAt) private var obligations: [ObligationItem]
    @Query(sort: \TransactionItem.date, order: .reverse) private var transactions: [TransactionItem]
    @Query(sort: \WeekDecisionItem.decidedAt) private var decisions: [WeekDecisionItem]
    @State private var opened: TransactionItem?

    var body: some View {
        NavigationStack {
            List {
                if let settings = settingsList.first {
                    let board = Ledger.month(transactions: transactions, settings: settings, obligations: obligations, decisions: decisions).board
                    if board.unmatched.isEmpty {
                        ContentUnavailableView("كلها مرتبطة", systemImage: "checkmark.circle", description: Text("كل دفعة ثابتة لها التزام في خطتك."))
                    } else {
                        Section {
                            ForEach(board.unmatched, id: \.id) { payment in
                                let item = transactions[payment.id]
                                Button { opened = item } label: { TransactionRow(item: item) }
                                    .foregroundStyle(.primary)
                            }
                        } footer: {
                            Text("هذي انحسبت فوق التزاماتك. اضغط على أي وحدة وقل لي هي لأي التزام.")
                        }
                    }
                }
            }
            .navigationTitle("دفعات مو في خطتك")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("إغلاق") { dismiss() } }
            }
            .sheet(item: $opened) { MessageDetailView(item: $0) { _ in } }
        }
    }
}
