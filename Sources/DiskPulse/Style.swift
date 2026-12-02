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
        case .safe: "checkmark.shield.fill"
        case .caution: "exclamationmark.triangle.fill"
        case .risky: "exclamationmark.octagon.fill"
        case .protected: "lock.fill"
        }
    }
}

extension ItemKind {
    var tint: Color {
        switch self {
        case .cache: .blue
        case .log: .gray
        case .developer: .indigo
        case .backup: .teal
        case .installer: .purple
        case .appData: .pink
        case .userFile: .brown
        case .system: .secondary
        }
    }
}

/// A small colored tag showing an item's risk level.
struct RiskTag: View {
    let risk: RiskLevel

    var body: some View {
        Label(risk.title, systemImage: risk.symbol)
            .font(.caption.weight(.semibold))
            .labelStyle(.titleAndIcon)
            .padding(.horizontal, 8)
            .padding(.vertical, 3)
            .foregroundStyle(risk.color)
            .background(risk.color.opacity(0.14), in: .capsule)
            .help(risk.summary)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("Risk: \(risk.title). \(risk.summary)")
    }
}

/// An SF Symbol in a tinted rounded square, like System Settings uses.
struct IconTile: View {
    let symbol: String
    let tint: Color
    var size: CGFloat = 28

    var body: some View {
        Image(systemName: symbol)
            .font(.system(size: size * 0.5, weight: .semibold))
            .foregroundStyle(.white)
            .frame(width: size, height: size)
            .background(tint.gradient, in: .rect(cornerRadius: size * 0.27))
            .accessibilityHidden(true)
    }
}

/// Whether Liquid Glass is drawn. Offscreen rendering for README screenshots can't draw live glass,
/// so debug screenshot runs turn it off and get the solid fallback.
@MainActor
enum GlassStyle {
    static var isEnabled = true
}

// Liquid Glass needs the macOS 26 SDK (Swift 6.2, Xcode 26). With an older Xcode the app still builds,
// using the standard styles.
extension View {
    /// Liquid Glass on macOS 26 and later, a material on earlier versions.
    @ViewBuilder
    func glassBackground(in shape: some Shape = .capsule) -> some View {
        #if compiler(>=6.2)
            if #available(macOS 26, *), GlassStyle.isEnabled {
                glassEffect(.regular, in: shape)
            } else {
                solidBackground(in: shape)
            }
        #else
            solidBackground(in: shape)
        #endif
    }

    @ViewBuilder
    private func solidBackground(in shape: some Shape) -> some View {
        if GlassStyle.isEnabled {
            background(.regularMaterial, in: shape)
                .overlay(shape.stroke(.separator, lineWidth: 0.5))
        } else {
            background(Color(nsColor: .controlBackgroundColor), in: shape)
                .overlay(shape.stroke(.separator, lineWidth: 0.5))
                .shadow(color: .black.opacity(0.25), radius: 10, y: 4)
        }
    }

    /// The app's main action style: glass on macOS 26 and later, bordered elsewhere.
    @ViewBuilder
    func prominentButtonStyle() -> some View {
        #if compiler(>=6.2)
            if #available(macOS 26, *), GlassStyle.isEnabled {
                buttonStyle(.glassProminent)
            } else {
                buttonStyle(.borderedProminent)
            }
        #else
            buttonStyle(.borderedProminent)
        #endif
    }

    @ViewBuilder
    func secondaryButtonStyle() -> some View {
        #if compiler(>=6.2)
            if #available(macOS 26, *), GlassStyle.isEnabled {
                buttonStyle(.glass)
            } else {
                buttonStyle(.bordered)
            }
        #else
            buttonStyle(.bordered)
        #endif
    }

    /// A rounded card used for summaries.
    func card() -> some View {
        padding(16)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(.background.secondary, in: .rect(cornerRadius: 14))
    }
}
