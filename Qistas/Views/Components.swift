import SwiftUI
import QistasCore

extension Money {
    var riyalText: String { formatted + " ر.س" }
}

/// A text field for riyal amounts bound to a halalas Int.
struct RiyalField: View {
    let title: String
    @Binding var halalas: Int

    var body: some View {
        HStack {
            Text(title)
            Spacer()
            TextField("0", value: riyals, format: .number.precision(.fractionLength(0...2)))
                .keyboardType(.decimalPad)
                .multilineTextAlignment(.leading)
                .frame(maxWidth: 140)
            Text("ر.س").foregroundStyle(.secondary)
        }
    }

    private var riyals: Binding<Double> {
        Binding(
            get: { Double(halalas) / 100 },
            set: { halalas = Int(($0 * 100).rounded()) }
        )
    }
}

struct StatCard: View {
    let title: String
    let systemImage: String
    let value: String
    let note: String

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Label(title, systemImage: systemImage)
                .font(.caption)
                .foregroundStyle(.secondary)
            Text(value)
                .font(.title3.weight(.semibold))
                .monospacedDigit()
            Text(note)
                .font(.caption2)
                .foregroundStyle(.secondary)
                .lineLimit(2)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(12)
        .background(.background.secondary, in: RoundedRectangle(cornerRadius: 14))
    }
}

struct ProgressRow: View {
    let spent: Money
    let budget: Money

    var body: some View {
        let fraction = budget.halalas > 0 ? min(1, Double(spent.halalas) / Double(budget.halalas)) : 0
        ProgressView(value: fraction)
            .tint(fraction >= 1 ? .red : (fraction > 0.8 ? .orange : .green))
    }
}

extension Bucket {
    var tint: Color {
        switch self {
        case .income, .reimbursement: return .green
        case .obligation: return .blue
        case .daily: return .primary
        case .wish: return .purple
        case .savings: return .teal
        case .transfer, .ignored: return .secondary
        case .review: return .orange
        }
    }
}
