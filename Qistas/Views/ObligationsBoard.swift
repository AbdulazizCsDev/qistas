import SwiftUI
import SwiftData
import QistasCore

/// The obligations tab.
struct ObligationsView: View {
    @Query(sort: \ObligationItem.createdAt) private var obligations: [ObligationItem]
    @State private var adding = false

    var body: some View {
        NavigationStack {
            ObligationsBoard()
                .navigationTitle("الالتزامات")
                .toolbar {
                    ToolbarItem(placement: .primaryAction) {
                        Button("إضافة التزام", systemImage: "plus") { adding = true }
                    }
                }
                .sheet(isPresented: $adding) { ObligationForm(existing: nil, ownCategories: obligations.map(\.category)) }
        }
    }
}

/// A jar for every obligation, filled as far as it is paid. What is left to pay comes first.
struct ObligationsBoard: View {
    @Query private var settingsList: [PlanSettings]
    @Query(sort: \ObligationItem.createdAt) private var obligations: [ObligationItem]
    @Query(sort: \TransactionItem.date, order: .reverse) private var transactions: [TransactionItem]
    @Query(sort: \WeekDecisionItem.decidedAt) private var decisions: [WeekDecisionItem]
    @State private var opened: ObligationItem?
    @State private var showsUnmatched = false

    var body: some View {
        ScrollView {
            if let settings = settingsList.first {
                let month = Ledger.month(transactions: transactions, settings: settings, obligations: obligations, decisions: decisions)
                content(month)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .foregroundStyle(Water.ink)
        .background(Water.air.ignoresSafeArea())
        .sheet(item: $opened) { ObligationSheet(obligation: $0) }
        .sheet(isPresented: $showsUnmatched) { UnmatchedPaymentsView() }
    }

    @ViewBuilder
    private func content(_ month: Ledger.Month) -> some View {
        let lines = month.board.lines.filter { $0.planned > .zero || !$0.parts.isEmpty }
        // One paid far over its price is not settled: a payment there may belong elsewhere.
        let ordered = lines.filter { !$0.isDone || $0.isOver } + lines.filter { $0.isDone && !$0.isOver }

        if lines.isEmpty && month.board.unmatched.isEmpty {
            VStack(spacing: 14) {
                IconCircle(symbol: "house.fill", tint: Water.obligation, size: 84)
                Text("وش تدفع كل شهر؟").font(.app(.title3, .semibold))
                Text("أضف السكن والنت والأقساط من زر +، وتشوف هنا وش اندفع ووش باقي.")
                    .foregroundStyle(Water.soft)
                    .multilineTextAlignment(.center)
            }
            .padding(40)
        } else {
            VStack(spacing: 22) {
                summary(month.board)
                if !month.board.unmatched.isEmpty { unmatched(month.board) }
                LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 16, alignment: .top), count: 3), spacing: 24) {
                    ForEach(ordered) { line in
                        if let item = obligations.first(where: { $0.stableID == line.id }) {
                            Jar(line: line, item: item, hasLikely: Ledger.likelyPayment(for: line, in: month, transactions: transactions) != nil) { opened = item }
                        }
                    }
                }
            }
            .padding(.horizontal, 24)
            .padding(.vertical, 10)
        }
    }

    private func summary(_ board: ObligationBoard) -> some View {
        // Rounded so that paid and left make up the whole here too.
        let committed = board.committed.roundedToRiyal, paid = board.paid.roundedToRiyal
        let left = committed - paid
        let part = committed > .zero ? min(1, Double(paid.halalas) / Double(committed.halalas)) : 0
        return VStack(spacing: 10) {
            HStack(alignment: .top) {
                VStack(alignment: .leading, spacing: 0) {
                    Text(left == .zero ? "كلها مدفوعة" : "باقي تدفع").font(.app(.body, .medium)).foregroundStyle(Water.soft)
                    MoneyText(left, size: 44, weight: .bold).accessibilityIdentifier("obligationsLeft")
                }
                Spacer()
                VStack(alignment: .trailing, spacing: 4) {
                    Text("دفعت").font(.app(.body, .medium)).foregroundStyle(Water.soft)
                    MoneyText(paid, size: 21).foregroundStyle(Water.soft).accessibilityIdentifier("obligationsPaid")
                }
            }
            GeometryReader { space in
                Capsule().fill(Water.obligationSoft)
                    .overlay(alignment: .leading) { Capsule().fill(Water.obligation).frame(width: space.size.width * part) }
            }
            .frame(height: 14)
            .accessibilityHidden(true)
        }
    }

    /// Counted on top of the plan, so a rent filed under another word would count twice.
    private func unmatched(_ board: ObligationBoard) -> some View {
        let worthChecking = board.remaining > .zero && !board.unanswered.isEmpty
        return Button { showsUnmatched = true } label: {
            HStack(spacing: 12) {
                IconCircle(symbol: "questionmark", tint: worthChecking ? Water.warn : Water.before, size: 42)
                VStack(alignment: .leading, spacing: 2) {
                    Text(worthChecking ? "دفعات ما عرفت لأي التزام" : "دفعات مو في خطتك").font(.app(.subheadline, .semibold))
                    Text(worthChecking ? "قل لي كل وحدة لأيش، عشان ما تنحسب مرتين." : "انحسبت مع التزاماتك هالشهر.")
                        .font(.app(.caption))
                        .foregroundStyle(Water.soft)
                        .multilineTextAlignment(.leading)
                }
                Spacer(minLength: 4)
                MoneyText(board.unmatched.map(\.amount).sum().roundedToRiyal, size: 17)
            }
            .padding(12)
            .background(Water.card, in: RoundedRectangle(cornerRadius: 20))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isButton)
        .accessibilityIdentifier("unmatched")
    }
}

private struct Jar: View {
    let line: ObligationLine
    let item: ObligationItem
    let hasLikely: Bool
    let onOpen: () -> Void

    private var isSettled: Bool { line.isDone && !line.isOver }

    private var part: Double {
        if line.isDone { return 1 }
        guard line.planned > .zero else { return 0 }
        return min(1, max(0, Double(line.paid.halalas) / Double(line.planned.halalas)))
    }

    var body: some View {
        Button(action: onOpen) {
            VStack(spacing: 6) {
                jar
                Text(line.name)
                    .font(.app(.subheadline, .medium))
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
                    .padding(.top, 2)
                HStack(spacing: 4) {
                    if isSettled {
                        Image(systemName: "checkmark.circle.fill").font(.system(size: 15)).foregroundStyle(Water.good)
                    }
                    MoneyText((line.isDone ? line.paid : line.remaining).roundedToRiyal, size: isSettled ? 15 : 19, weight: isSettled ? .medium : .bold)
                        .foregroundStyle(isSettled ? Water.soft : Water.ink)
                }
                if let note {
                    Text(note.text)
                        .font(.app(.caption, note.isWarning ? .semibold : .regular))
                        .foregroundStyle(note.isWarning ? Water.warn : Water.soft)
                        .multilineTextAlignment(.center)
                        .lineLimit(2)
                        .minimumScaleFactor(0.8)
                }
            }
            .frame(maxWidth: .infinity)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .dynamicTypeSize(...DynamicTypeSize.xxLarge)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(label)
        .accessibilityAddTraits(.isButton)
        .accessibilityIdentifier("obligation-\(line.name)")
    }

    private var jar: some View {
        let symbol = Image(systemName: Symbols.symbol(line.name, item.category, fallback: "calendar")).font(.system(size: 32, weight: .medium)).symbolRenderingMode(.monochrome)
        return VStack(spacing: -4) {
            RoundedRectangle(cornerRadius: 5).fill(Water.obligation).frame(height: 14).padding(.horizontal, 12)
            RoundedRectangle(cornerRadius: 24)
                .fill(Water.drop.shadow(.drop(color: .black.opacity(0.08), radius: 7, y: 3)))
                .overlay {
                    ZStack {
                        symbol.foregroundStyle(Water.obligation)
                        // The part of the picture that is under stays clear to see.
                        ZStack {
                            LinearGradient(colors: [Water.obligation, Water.obligationDeep], startPoint: .top, endPoint: .bottom)
                            symbol.foregroundStyle(.white)
                        }
                        .mask { Level(part: part, wave: 2.5) }
                    }
                    .clipShape(RoundedRectangle(cornerRadius: 20))
                    .padding(4)
                }
                .frame(height: 108)
        }
        .overlay(alignment: .topTrailing) {
            if line.isOver || (hasLikely && !line.isDone) {
                Image(systemName: line.isOver ? "exclamationmark.circle.fill" : "questionmark.circle.fill")
                    .font(.system(size: 22, weight: .semibold))
                    .symbolRenderingMode(.palette)
                    .foregroundStyle(.white, Color(rgb: 0xB55F00))
                    .offset(x: 5, y: -3)
            }
        }
    }

    private var note: (text: String, isWarning: Bool)? {
        if line.isOver { return ("المكتوب \(line.planned.wholeFormatted)، تأكد", true) }
        if line.isDone { return nil }
        if hasLikely { return ("فيه دفعة مثله، هي؟", true) }
        if line.paid > .zero { return ("من \(line.planned.wholeFormatted)", false) }
        if item.schedule == .lumpSum { return ("لدفعة \(item.amount.wholeFormatted)", false) }
        return nil
    }

    private var label: String {
        let state = line.isDone ? "مدفوع \(line.paid.wholeText)" : "باقي \(line.remaining.wholeText)"
        let paid = !line.isDone && line.paid > .zero ? ["دفعت \(line.paid.wholeFormatted) من \(line.planned.wholeFormatted)"] : []
        let warning = note.map { $0.isWarning ? [$0.text] : [] } ?? []
        return ([line.name, state] + paid + warning).joined(separator: "، ")
    }
}
