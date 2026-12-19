import SwiftUI
import UIKit

extension UIColor {
    convenience init(hex: UInt32) {
        self.init(red: CGFloat((hex >> 16) & 0xFF) / 255,
                  green: CGFloat((hex >> 8) & 0xFF) / 255,
                  blue: CGFloat(hex & 0xFF) / 255,
                  alpha: 1)
    }
}

extension Color {
    init(hex: UInt32) {
        self.init(red: Double((hex >> 16) & 0xFF) / 255,
                  green: Double((hex >> 8) & 0xFF) / 255,
                  blue: Double(hex & 0xFF) / 255)
    }

    static func dynamic(light: UInt32, dark: UInt32) -> Color {
        Color(UIColor { trait in
            trait.userInterfaceStyle == .dark ? UIColor(hex: dark) : UIColor(hex: light)
        })
    }
}

/// Palette reprise de l'interface web (mode clair et mode sombre).
enum Theme {
    static let accent = Color(hex: 0xe45b32)
    static let accent2 = Color(hex: 0xf08a42)
    static let blue = Color(hex: 0x2563eb)
    static let green = Color(hex: 0x15966a)
    static let err = Color(hex: 0xdc3545)
    static let warn = Color(hex: 0xf2a12e)
    static let good = Color(hex: 0x20b77b)

    static let background = Color.dynamic(light: 0xeef2f7, dark: 0x0c1220)
    static let card = Color.dynamic(light: 0xffffff, dark: 0x151e2e)
    static let soft = Color.dynamic(light: 0xf5f7fb, dark: 0x1b2638)
    static let line = Color.dynamic(light: 0xe4eaf2, dark: 0x29364a)
    static let muted = Color.dynamic(light: 0x718096, dark: 0x9ba9bd)
    static let text = Color.dynamic(light: 0x172033, dark: 0xedf2fa)
}

/// Carte avec titre et pictogramme, comme les sections de la page web.
struct Card<Content: View>: View {
    let title: String
    let icon: String
    let content: Content

    init(_ title: String, icon: String, @ViewBuilder content: () -> Content) {
        self.title = title
        self.icon = icon
        self.content = content()
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 15) {
            HStack(spacing: 9) {
                Text(icon)
                    .font(.system(size: 15))
                    .frame(width: 29, height: 29)
                    .background(Theme.soft)
                    .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                Text(title)
                    .font(.system(size: 15, weight: .heavy))
                    .foregroundColor(Theme.text)
                Spacer(minLength: 0)
            }
            content
        }
        .padding(18)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Theme.card)
        .clipShape(RoundedRectangle(cornerRadius: 20, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 20, style: .continuous).stroke(Theme.line, lineWidth: 1))
        .shadow(color: Color.black.opacity(0.06), radius: 12, x: 0, y: 6)
    }
}

struct AppButtonStyle: ButtonStyle {
    enum Kind { case primary, normal, selected, ghost }
    var kind: Kind = .normal

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: 14, weight: .bold))
            .lineLimit(1)
            .minimumScaleFactor(0.8)
            .frame(maxWidth: .infinity, minHeight: 44)
            .padding(.horizontal, 6)
            .foregroundColor(foreground)
            .background(background)
            .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous)
                        .stroke(kind == .ghost ? Theme.line : Color.clear, lineWidth: 1))
            .scaleEffect(configuration.isPressed ? 0.98 : 1)
    }

    private var foreground: Color {
        switch kind {
        case .ghost: return Theme.text
        default: return .white
        }
    }

    @ViewBuilder private var background: some View {
        switch kind {
        case .primary:
            LinearGradient(colors: [Theme.accent, Theme.accent2], startPoint: .leading, endPoint: .trailing)
        case .normal:
            Theme.accent
        case .selected:
            Color(hex: 0x17243a)
        case .ghost:
            Theme.soft
        }
    }
}
