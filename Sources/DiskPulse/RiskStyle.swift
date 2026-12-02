import DiskPulseCore
import SwiftUI

extension RiskLevel {
    var color: Color {
        switch self {
        case .safe: .green
        case .caution: .yellow
        case .risky: .orange
        case .protected: .gray
        }
    }

    var symbol: String {
        switch self {
        case .safe: "checkmark.shield"
        case .caution: "exclamationmark.triangle"
        case .risky: "exclamationmark.octagon"
        case .protected: "lock"
        }
    }
}

/// A colored tag showing an item's risk level.
struct RiskTag: View {
    let risk: RiskLevel

    var body: some View {
        Label(risk.title, systemImage: risk.symbol)
            .font(.caption.weight(.semibold))
            .labelStyle(.titleAndIcon)
            .padding(.horizontal, 8)
            .padding(.vertical, 3)
            .foregroundStyle(risk.color)
            .background(risk.color.opacity(0.15), in: Capsule())
            .help(risk.summary)
            .accessibilityLabel("Risk: \(risk.title). \(risk.summary)")
    }
}
