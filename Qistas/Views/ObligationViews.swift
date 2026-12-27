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
        // One paid far over its price is not settled: a payment there may belong elsewhere.
        let left = lines.filter { !$0.isDone || $0.isOver }
        let done = lines.filter { $0.isDone && !$0.isOver }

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
            let isSettled = line.isDone && !line.isOver
            Button { onOpen(item) } label: {
                HStack(spacing: 10) {
                    Image(systemName: icon(line, hasLikely: likely != nil))
                        .foregroundStyle(isSettled ? .green : likely != nil || line.isOver ? .orange : .secondary)
                        .accessibilityHidden(true)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(line.name).foregroundStyle(isSettled ? .secondary : .primary)
                        if line.isOver {
                            Text("المكتوب \(line.planned.wholeText)، تأكد من دفعاته")
                                .font(.caption.weight(.semibold))
                        } else if likely != nil {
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
                        .foregroundStyle(isSettled ? .secondary : .primary)
                }
                .frame(minHeight: 44)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityElement(children: .combine)
            .accessibilityValue(line.isOver ? "مدفوع أكثر من المكتوب" : line.isDone ? "مدفوع" : "باقي")
            .accessibilityAddTraits(.isButton)
            .accessibilityIdentifier("obligation-\(line.name)")
        }
    }

    private func icon(_ line: ObligationLine, hasLikely: Bool) -> String {
        if line.isOver { return "exclamationmark.circle" }
        if line.isDone { return "checkmark.circle.fill" }
        if hasLikely { return "questionmark.circle" }
        return line.paid > .zero ? "circle.lefthalf.filled" : "circle"
    }

    /// Counted on top of the plan, so a rent filed under another word would count twice.
    private var unmatchedRow: some View {
        let total = month.board.unmatched.map(\.amount).sum()
        let worthChecking = month.board.remaining > .zero && !month.board.unanswered.isEmpty
        return Button(action: onUnmatched) {
            HStack(spacing: 10) {
                Image(systemName: "questionmark.circle")
                    .foregroundStyle(worthChecking ? .orange : .secondary)
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 2) {
                    Text(worthChecking ? "دفعات ما عرفت لأي التزام" : "دفعات مو في خطتك")
                    Text(worthChecking ? "اضغط وقل لي كل وحدة لأيش، عشان ما تنحسب مرتين." : "انحسبت مع التزاماتك هالشهر.")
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
    @State private var answered: Ledger.Answered?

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
            }
            .answeredBar($answered)
            .sheet(isPresented: $editing) {
                ObligationForm(existing: obligation, ownCategories: obligations.map(\.category))
            }
            .sheet(isPresented: $choosing) { ChoosePaymentView(obligation: obligation) { answered = $0 } }
            .sheet(item: $opened) { MovePaymentView(item: $0) { answered = $0 } }
        }
    }

    @ViewBuilder
    private func content(_ line: ObligationLine, _ month: Ledger.Month) -> some View {
        if let likely = Ledger.likelyPayment(for: line, in: month, transactions: transactions) {
            Section("هي هذي؟") {
                TransactionRow(item: likely)
                Button("إيه، هذي دفعة \(obligation.name)") {
                    withAnimation { answered = Ledger.link(likely, to: obligation, reach: .justThis, context: context) }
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
                    MovableRow(item: item) { opened = item }
                        .accessibilityIdentifier("payment-\(item.total.wholeFormatted)")
                }
            } header: {
                Text("الدفعات")
            } footer: {
                Text(line.isOver
                     ? "المدفوع أكبر بكثير من المكتوب لـ\(obligation.name). إذا وحدة منها مو له، اضغط عليها وانقلها."
                     : "إذا وحدة منها مو لـ\(obligation.name)، اضغط عليها وانقلها.")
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
            Button("عدّل اسم الالتزام أو مبلغه") { editing = true }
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
    let onLinked: (Ledger.Answered) -> Void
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
                pickedTitle,
                isPresented: Binding(get: { picked != nil }, set: { if !$0 { picked = nil } }),
                titleVisibility: .visible,
                presenting: picked
            ) { item in
                if isTooBig(item) {
                    Button("إيه، هذي له") { link(item, .justThis) }
                } else {
                    Button("هذي بس") { link(item, .justThis) }
                    Button("كلها لـ\(obligation.name)") { link(item, .everyTime) }
                }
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

    private func isTooBig(_ item: TransactionItem) -> Bool { ObligationLine.isTooBig(item.total, for: obligation.amount) }

    private var pickedTitle: String {
        guard let picked else { return "" }
        return isTooBig(picked)
            ? "الدفعة \(picked.total.wholeText)، و\(obligation.name) مكتوب \(obligation.amount.wholeText). هي له؟"
            : "المرات الجاية من «\(picked.counterparty)»؟"
    }

    private func pick(_ item: TransactionItem) {
        let asksNextTime = item.learningKey != nil && !item.counterparty.isEmpty && !item.isInstalment
        if isTooBig(item) || asksNextTime { picked = item } else { link(item, .justThis) }
    }

    private func link(_ item: TransactionItem, _ reach: AnswerReach) {
        let result = Ledger.link(item, to: obligation, reach: reach, context: context)
        dismiss()
        onLinked(result)
    }
}

/// A payment that says it can be moved, instead of only being a row.
private struct MovableRow: View {
    let item: TransactionItem
    let onTap: () -> Void

    var body: some View {
        Button(action: onTap) {
            VStack(alignment: .leading, spacing: 6) {
                TransactionRow(item: item)
                Label("غيّر التزامها", systemImage: "arrow.left.arrow.right")
                    .font(.subheadline)
                    .foregroundStyle(.tint)
            }
            .frame(minHeight: 44)
            .contentShape(Rectangle())
        }
        .foregroundStyle(.primary)
    }
}

/// "لأي التزام هذي؟" for one payment: another obligation, none of them, or not one at all.
struct MovePaymentView: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.modelContext) private var context
    let item: TransactionItem
    let onAnswered: (Ledger.Answered) -> Void

    var body: some View {
        NavigationStack {
            Form {
                Section { TransactionRow(item: item) }
                ObligationChoices(item: item, onPick: finish)
                Section {
                    NavigationLink("مو التزام، مصروف عادي") {
                        Form {
                            Section { TransactionRow(item: item) }
                            Section("وش هي؟") {
                                AnswerGrid(item: item) { option in
                                    finish(Ledger.answer(item, with: option, reach: .justThis, context: context))
                                }
                            }
                        }
                        .navigationTitle("وش هي؟")
                    }
                    .accessibilityIdentifier("notAnObligation")
                }
            }
            .navigationTitle("لأي التزام هذي؟")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("إلغاء") { dismiss() } }
            }
        }
    }

    private func finish(_ answered: Ledger.Answered) {
        dismiss()
        onAnswered(answered)
    }
}

/// Every obligation with what is left of it, and "none of them". A tap moves the payment.
struct ObligationChoices: View {
    @Environment(\.modelContext) private var context
    @Query private var settingsList: [PlanSettings]
    @Query(sort: \ObligationItem.createdAt) private var obligations: [ObligationItem]
    @Query(sort: \TransactionItem.date, order: .reverse) private var transactions: [TransactionItem]
    let item: TransactionItem
    let onPick: (Ledger.Answered) -> Void
    @State private var tooBig: ObligationItem?
    @State private var everyTime: Bool

    init(item: TransactionItem, onPick: @escaping (Ledger.Answered) -> Void) {
        self.item = item
        self.onPick = onPick
        _everyTime = State(initialValue: item.learningKey.map { !$0.isPerson } ?? false)
    }

    private var canLearn: Bool { !item.isInstalment && item.learningKey != nil && !item.counterparty.isEmpty }

    var body: some View {
        let board = board
        let current = board?.lines.first { $0.parts.contains { $0.payment == index } }?.id
        Section {
            ForEach(obligations) { obligation in
                let line = board?.lines.first { $0.id == obligation.stableID }
                choice(obligation.name, detail: detail(line), isCurrent: obligation.stableID == current) {
                    if ObligationLine.isTooBig(item.total, for: obligation.amount) { tooBig = obligation } else { link(obligation) }
                }
                .accessibilityIdentifier("link-\(obligation.name)")
            }
            choice("ولا واحد منها", detail: "تنحسب لحالها، وما تعتبر دفعة لأي التزام", isCurrent: item.obligationID == ObligationPayment.belongsToNone) {
                onPick(Ledger.setApart(item, context: context))
            }
            .accessibilityIdentifier("link-none")
            if canLearn {
                Toggle("كل عمليات «\(item.counterparty)» مثلها", isOn: $everyTime)
            }
        } header: {
            Text("لأي التزام؟")
        } footer: {
            if item.isInstalment {
                Text("كل قسط لحاله، لأن «\(item.title)» ممكن يكون لأكثر من شي. والشهر الجاي أعرف نفس القسط من مبلغه.")
            }
        }
        .confirmationDialog(
            tooBigTitle, isPresented: Binding(get: { tooBig != nil }, set: { if !$0 { tooBig = nil } }), titleVisibility: .visible, presenting: tooBig
        ) { obligation in
            Button("إيه، هذي له") { link(obligation) }
            Button("إلغاء", role: .cancel) {}
        }
    }

    private var tooBigTitle: String {
        guard let tooBig else { return "" }
        return "الدفعة \(item.total.wholeText)، و\(tooBig.name) مكتوب \(tooBig.amount.wholeText). هي له؟"
    }

    private func choice(_ title: String, detail: String, isCurrent: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text(title)
                    Text(detail).font(.caption).foregroundStyle(.secondary)
                }
                Spacer()
                if isCurrent { Image(systemName: "checkmark").foregroundStyle(.tint) }
            }
            .frame(minHeight: 44)
            .contentShape(Rectangle())
        }
        .foregroundStyle(.primary)
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(isCurrent ? [.isButton, .isSelected] : .isButton)
    }

    private func detail(_ line: ObligationLine?) -> String {
        guard let line else { return "" }
        return line.isDone ? "مدفوع، المكتوب \(line.planned.wholeText)" : "باقي \(line.remaining.wholeFormatted) من \(line.planned.wholeText)"
    }

    private var index: Int? { transactions.firstIndex(of: item) }

    /// The month this payment was made in, which may not be this one.
    private var board: ObligationBoard? {
        guard let settings = settingsList.first else { return nil }
        let salaries = Ledger.salaries(transactions, settings: settings)
        return Ledger.input(
            transactions: transactions, cycle: salaries.cycle(containing: item.date),
            plan: Ledger.plan(settings: settings, obligations: obligations), salaries: salaries
        ).board
    }

    private func link(_ obligation: ObligationItem) {
        onPick(Ledger.link(item, to: obligation, reach: canLearn && everyTime ? .everyTime : .justThis, context: context))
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
    @State private var answered: Ledger.Answered?

    var body: some View {
        NavigationStack {
            List {
                if let settings = settingsList.first {
                    let board = Ledger.month(transactions: transactions, settings: settings, obligations: obligations, decisions: decisions).board
                    let setApart = board.unmatched.filter(\.isSetApart)
                    if board.unmatched.isEmpty {
                        ContentUnavailableView("كلها مرتبطة", systemImage: "checkmark.circle", description: Text("كل دفعة ثابتة لها التزام في خطتك."))
                    }
                    if !board.unanswered.isEmpty {
                        Section {
                            rows(board.unanswered)
                        } footer: {
                            Text("هذي انحسبت فوق التزاماتك. اضغط على أي وحدة وقل لي هي لأي التزام.")
                        }
                    }
                    if !setApart.isEmpty {
                        Section("قلت لي إنها مو لأي التزام") { rows(setApart) }
                    }
                }
            }
            .navigationTitle("دفعات مو في خطتك")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("إغلاق") { dismiss() } }
            }
            .answeredBar($answered)
            .sheet(item: $opened) { MovePaymentView(item: $0) { answered = $0 } }
        }
    }

    private func rows(_ payments: [ObligationPayment]) -> some View {
        ForEach(payments, id: \.id) { payment in
            let item = transactions[payment.id]
            MovableRow(item: item) { opened = item }
                .accessibilityIdentifier("payment-\(item.total.wholeFormatted)")
        }
    }
}

extension View {
    /// Says what a tap did and offers a way back, at the bottom of a sheet.
    func answeredBar(_ answered: Binding<Ledger.Answered?>) -> some View {
        safeAreaInset(edge: .bottom) {
            if let done = answered.wrappedValue {
                ConfirmationBar(id: done.id, text: done.text, undo: done.undo) { answered.wrappedValue = nil }
            }
        }
    }
}
