import SwiftUI

/// Chunky, bright, game-like palette.
enum Pop {
    // Apple's system colors (dark appearance), so SWARM reads like part of macOS.
    static let green = Color(red: 48/255, green: 209/255, blue: 88/255)
    static let greenDark = Color(red: 36/255, green: 138/255, blue: 61/255)
    static let blue = Color(red: 10/255, green: 132/255, blue: 255/255)
    static let purple = Color(red: 191/255, green: 90/255, blue: 242/255)
    static let orange = Color(red: 255/255, green: 159/255, blue: 10/255)
    static let red = Color(red: 255/255, green: 69/255, blue: 58/255)
    static let yellow = Color(red: 255/255, green: 214/255, blue: 10/255)
    static let pink = Color(red: 255/255, green: 55/255, blue: 95/255)
    static let teal = Color(red: 64/255, green: 200/255, blue: 224/255)
    static let card = Color.white.opacity(0.08)       // like quaternarySystemFill on black
    static let cardEdge = Color.white.opacity(0.06)
    static let ink = Color.white
    static let dim = Color(white: 0.6)                // secondary label

    static let bodies: [Color] = [blue, purple, orange, pink, teal, green, red, yellow]

    static func color(for name: String) -> Color {
        var h: UInt64 = 1469598103934665603
        for b in name.utf8 { h = (h ^ UInt64(b)) &* 1099511628211 }
        return bodies[Int(h % UInt64(bodies.count))]
    }
}

extension Heat {
    /// Status-dot colour: green while fresh, yellow, orange, blue as it cools, grey when it's ash.
    var dot: Color {
        switch self {
        case .blazing: Pop.green
        case .warm: Pop.yellow
        case .cooling: Pop.orange
        case .cold: Pop.blue
        case .ash: Color.gray
        }
    }
}

extension Project {
    /// "Today", "Yesterday", "3d", "5w".
    var idleShort: String {
        switch idleDays {
        case ..<1: "Today"
        case 1: "Yesterday"
        case ..<14: "\(idleDays)d"
        default: "\(idleDays / 7)w"
        }
    }
}

/// A small status dot: green while Claude is working or the project is fresh, cooling colours after.
struct HeatDot: View {
    let heat: Heat
    var live = false
    var size: CGFloat = 8
    var body: some View {
        Circle().fill(live ? Pop.green : heat.dot).frame(width: size, height: size)
            .accessibilityLabel(live ? "Live" : heat.title)
    }
}

/// An Apple-style capsule button: solid tint for the main action, a soft grey fill for the rest.
struct PillButtonStyle: ButtonStyle {
    var fill: Color = Pop.blue
    var fg: Color = .white
    var wide = true

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: 13, weight: .semibold))
            .foregroundStyle(fg)
            .padding(.vertical, 7).padding(.horizontal, wide ? 0 : 10)
            .frame(maxWidth: wide ? .infinity : nil)
            .background(Capsule().fill(fill))
            .opacity(configuration.isPressed ? 0.7 : 1)
            .animation(.easeOut(duration: 0.1), value: configuration.isPressed)
    }
}

/// A stat in the style of an Apple widget: tinted symbol, big number, quiet label.
struct StatChip: View {
    let symbol: String
    let value: String
    let label: String
    let color: Color

    var body: some View {
        HStack(spacing: 8) {
            Image(systemName: symbol).font(.system(size: 14, weight: .semibold)).foregroundStyle(color).frame(width: 18)
            VStack(alignment: .leading, spacing: 0) {
                Text(value).font(.system(size: 17, weight: .semibold).monospacedDigit()).foregroundStyle(.white)
                Text(label).font(.system(size: 11)).foregroundStyle(Pop.dim)
            }
        }
        .padding(.horizontal, 12).padding(.vertical, 7)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(Pop.card))
    }
}
