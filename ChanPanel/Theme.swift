import SwiftUI
import UIKit

extension Color {
    init(hex: UInt32, alpha: Double = 1.0) {
        self.init(.sRGB,
                  red: Double((hex >> 16) & 0xFF) / 255.0,
                  green: Double((hex >> 8) & 0xFF) / 255.0,
                  blue: Double(hex & 0xFF) / 255.0,
                  opacity: alpha)
    }
}

enum Brand {
    static let red = Color(hex: 0xE8465F)
    static let redSoft = Color(hex: 0xFBE9EC)
    static let bg = Color(hex: 0xF7F8FB)
    static let surface = Color.white
    static let stroke = Color(hex: 0xEDEFF3)
    static let text = Color(hex: 0x111217)
    static let secondary = Color(hex: 0x6E7787)
    static let tertiary = Color(hex: 0x7C8695)
    static let green = Color(hex: 0x22C55E)
    static let orange = Color(hex: 0xE0A03C)
    static let blue = Color(hex: 0x2563EB)
    static let purple = Color(hex: 0x7C3AED)
    static let danger = Color(hex: 0xDC2626)
    static let okBg = Color(hex: 0xE9F7EF)
    static let warnBg = Color(hex: 0xFDF1E0)
    static let idleBg = Color(hex: 0xF1F3F7)
    static let avatarBg = Color(hex: 0xE6EBF2)
}

struct CardModifier: ViewModifier {
    var radius: CGFloat = 16
    var padding: CGFloat = 14
    func body(content: Content) -> some View {
        content
            .padding(padding)
            .background(Brand.surface)
            .clipShape(RoundedRectangle(cornerRadius: radius, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: radius, style: .continuous).stroke(Brand.stroke, lineWidth: 1))
    }
}

extension View {
    func card(radius: CGFloat = 16, padding: CGFloat = 14) -> some View {
        modifier(CardModifier(radius: radius, padding: padding))
    }
}

struct Pill: View {
    let text: String
    let ok: Bool?
    var body: some View {
        let fg: Color = ok == nil ? Brand.secondary : (ok == true ? Brand.green : Brand.orange)
        let bg: Color = ok == nil ? Brand.idleBg : (ok == true ? Brand.okBg : Brand.warnBg)
        Text(text)
            .font(.system(size: 12, weight: .semibold))
            .foregroundColor(fg)
            .padding(.horizontal, 10).padding(.vertical, 5)
            .background(bg)
            .clipShape(Capsule())
    }
}

struct BrandButtonStyle: ButtonStyle {
    var filled: Bool = true
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: 15, weight: .semibold))
            .foregroundColor(filled ? .white : Brand.red)
            .frame(maxWidth: .infinity)
            .frame(height: 46)
            .background(filled ? Brand.red.opacity(configuration.isPressed ? 0.75 : 1) : Brand.surface)
            .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous)
                .stroke(filled ? Color.clear : Brand.red.opacity(0.35), lineWidth: 1))
    }
}

struct FieldBox: View {
    let icon: String
    let placeholder: String
    @Binding var text: String
    var keyboard: UIKeyboardType = .default
    var secure: Bool = false

    var body: some View {
        HStack(spacing: 8) {
            Image(systemName: icon).foregroundColor(Brand.tertiary).frame(width: 20)
            Group {
                if secure { SecureField(placeholder, text: $text) }
                else { TextField(placeholder, text: $text) }
            }
            .keyboardType(keyboard)
            .autocapitalization(.none)
            .disableAutocorrection(true)
            .font(.system(size: 15))
        }
        .padding(.horizontal, 12)
        .frame(height: 46)
        .background(Brand.bg)
        .clipShape(RoundedRectangle(cornerRadius: 11, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 11, style: .continuous).stroke(Brand.stroke, lineWidth: 1))
    }
}
