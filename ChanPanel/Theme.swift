import SwiftUI
import UIKit

// MARK: - Color utilities

extension UIColor {
    convenience init(hex: UInt32, alpha: CGFloat = 1.0) {
        self.init(
            red: CGFloat((hex >> 16) & 0xFF) / 255.0,
            green: CGFloat((hex >> 8) & 0xFF) / 255.0,
            blue: CGFloat(hex & 0xFF) / 255.0,
            alpha: alpha
        )
    }
}

extension Color {
    init(hex: UInt32, alpha: Double = 1.0) {
        self.init(.sRGB,
                  red: Double((hex >> 16) & 0xFF) / 255.0,
                  green: Double((hex >> 8) & 0xFF) / 255.0,
                  blue: Double(hex & 0xFF) / 255.0,
                  opacity: alpha)
    }

    /// 语义色：同一 token 在浅色/深色模式映射到不同值。
    static func adaptive(light: UInt32, dark: UInt32) -> Color {
        Color(UIColor { traits in
            traits.userInterfaceStyle == .dark ? UIColor(hex: dark) : UIColor(hex: light)
        })
    }
}

// MARK: - Design tokens (Midnight Cockpit)

/// 设计依据：ui-ux-pro-max 的 Dark Mode (OLED) + Data-Dense Dashboard 结果，
/// 色彩取 Automotive 调色板（ink #1E293B / action red #DC2626），
/// 深色模式使用 #020617 底 / #0E1223 卡 / #334155 分隔。
enum Brand {
    static let accent = Color.adaptive(light: 0xDC2626, dark: 0xFF4D5E)
    static let accentStrong = Color.adaptive(light: 0xB91C1C, dark: 0xFF6B78)
    static let red = accent
    static let redSoft = Color.adaptive(light: 0xFEE2E2, dark: 0x2D1218)

    static let bg = Color.adaptive(light: 0xF3F6FB, dark: 0x05070D)
    static let surface = Color.adaptive(light: 0xFFFFFF, dark: 0x0E1223)
    static let surface2 = Color.adaptive(light: 0xF8FAFC, dark: 0x141B30)
    static let surface3 = Color.adaptive(light: 0xEEF2F7, dark: 0x1A2339)
    static let stroke = Color.adaptive(light: 0xE2E8F0, dark: 0x25304A)
    static let strokeStrong = Color.adaptive(light: 0xCBD5E1, dark: 0x334155)

    static let text = Color.adaptive(light: 0x0F172A, dark: 0xF8FAFC)
    static let secondary = Color.adaptive(light: 0x475569, dark: 0xC7D2E5)
    static let tertiary = Color.adaptive(light: 0x64748B, dark: 0x93A4BF)

    static let green = Color.adaptive(light: 0x15803D, dark: 0x4ADE80)
    static let orange = Color.adaptive(light: 0xB45309, dark: 0xFBBF24)
    static let blue = Color.adaptive(light: 0x1D4ED8, dark: 0x60A5FA)
    static let purple = Color.adaptive(light: 0x6D28D9, dark: 0xC4B5FD)
    static let danger = accent

    static let okBg = Color.adaptive(light: 0xDCFCE7, dark: 0x0F2A1D)
    static let warnBg = Color.adaptive(light: 0xFEF3C7, dark: 0x2B2110)
    static let idleBg = Color.adaptive(light: 0xEEF2F7, dark: 0x1A1E2F)
    static let avatarBg = Color.adaptive(light: 0xE2E8F0, dark: 0x1E293B)

    // 驾驶舱 hero：深色保持午夜蓝黑，浅色切为冰蓝玻璃卡，避免白底界面里突兀一大块黑色。
    static let heroTop = Color.adaptive(light: 0xFFFFFF, dark: 0x16233A)
    static let heroBottom = Color.adaptive(light: 0xE8F0FB, dark: 0x050810)
    static let heroText = Color.adaptive(light: 0x0F172A, dark: 0xFFFFFF)
    static let heroMuted = Color.adaptive(light: 0x5B6B82, dark: 0xA9B8CE)
    static let heroStroke = Color.adaptive(light: 0xD5DFEC, dark: 0x263247)
    static let heroInset = Color.adaptive(light: 0xDCE7F4, dark: 0x1B2940)
    static let heroInsetStroke = Color.adaptive(light: 0xC5D4E5, dark: 0x2E3E58)
}

// MARK: - Card / surface

struct CardModifier: ViewModifier {
    var radius: CGFloat = 20
    var padding: CGFloat = 16
    @Environment(\.colorScheme) private var scheme

    func body(content: Content) -> some View {
        content
            .padding(padding)
            .background(Brand.surface)
            .clipShape(RoundedRectangle(cornerRadius: radius, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: radius, style: .continuous)
                    .stroke(Brand.stroke, lineWidth: 1)
            )
            .shadow(color: Color.black.opacity(scheme == .dark ? 0.28 : 0.05),
                    radius: scheme == .dark ? 14 : 12, x: 0, y: 6)
    }
}

extension View {
    func card(radius: CGFloat = 20, padding: CGFloat = 16) -> some View {
        modifier(CardModifier(radius: radius, padding: padding))
    }
}

/// 页面底：纯色 + 极轻的顶部/右侧光晕，避免大面积平涂。
struct AppBackground: View {
    @Environment(\.colorScheme) private var scheme
    var body: some View {
        ZStack {
            Brand.bg.ignoresSafeArea()
            RadialGradient(colors: [Brand.accent.opacity(scheme == .dark ? 0.12 : 0.055), .clear],
                           center: .topTrailing, startRadius: 0, endRadius: 360)
                .ignoresSafeArea()
            LinearGradient(colors: [Brand.surface2.opacity(scheme == .dark ? 0.35 : 0.6), .clear],
                           startPoint: .top, endPoint: .center)
                .ignoresSafeArea()
        }
    }
}

// MARK: - Buttons / fields

struct BrandButtonStyle: ButtonStyle {
    var filled: Bool = true
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: 15, weight: .semibold))
            .foregroundColor(filled ? .white : Brand.text)
            .frame(maxWidth: .infinity)
            .frame(minHeight: 50)
            .background(filled ? Brand.accent : Brand.surface2)
            .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous)
                .stroke(filled ? Color.clear : Brand.strokeStrong, lineWidth: 1))
            .opacity(configuration.isPressed ? 0.82 : 1)
            .scaleEffect(configuration.isPressed ? 0.985 : 1)
            .animation(.easeOut(duration: 0.12), value: configuration.isPressed)
    }
}

/// 通用按压缩放反馈（卡片/方块控件）。
struct PressableTileStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .opacity(configuration.isPressed ? 0.84 : 1)
            .scaleEffect(configuration.isPressed ? 0.975 : 1)
            .animation(.easeOut(duration: 0.12), value: configuration.isPressed)
    }
}

struct FieldBox: View {
    let icon: String
    let placeholder: String
    @Binding var text: String
    var keyboard: UIKeyboardType = .default
    var secure: Bool = false

    var body: some View {
        HStack(spacing: 10) {
            Image(systemName: icon)
                .font(.system(size: 15, weight: .medium))
                .foregroundColor(Brand.secondary)
                .frame(width: 22)
            Group {
                if secure { SecureField(placeholder, text: $text) }
                else { TextField(placeholder, text: $text) }
            }
            .keyboardType(keyboard)
            .autocapitalization(.none)
            .disableAutocorrection(true)
            .font(.system(size: 16))
            .foregroundColor(Brand.text)
        }
        .padding(.horizontal, 14)
        .frame(minHeight: 50)
        .background(Brand.surface2)
        .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous)
            .stroke(Brand.stroke, lineWidth: 1))
    }
}

// MARK: - Small building blocks

struct IconBadge: View {
    let icon: String
    var tint: Color = Brand.accent
    var size: CGFloat = 40

    var body: some View {
        Image(systemName: icon)
            .font(.system(size: size * 0.44, weight: .semibold))
            .foregroundColor(tint)
            .frame(width: size, height: size)
            .background(tint.opacity(0.13))
            .clipShape(RoundedRectangle(cornerRadius: size * 0.30, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: size * 0.30, style: .continuous)
                .stroke(tint.opacity(0.18), lineWidth: 1))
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

/// 状态胶囊：图标 + 文案 + 语义色，颜色不是唯一信息载体。
struct StatusChip: View {
    let icon: String
    let text: String
    let state: Bool?

    var body: some View {
        let fg: Color = state == nil ? Brand.secondary : (state == true ? Brand.green : Brand.orange)
        let bg: Color = state == nil ? Brand.idleBg : (state == true ? Brand.okBg : Brand.warnBg)
        HStack(spacing: 5) {
            Image(systemName: icon).font(.system(size: 11, weight: .bold))
            Text(text).font(.system(size: 12, weight: .semibold)).lineLimit(1)
        }
        .foregroundColor(fg)
        .padding(.horizontal, 11).padding(.vertical, 7)
        .background(bg)
        .clipShape(Capsule())
        .overlay(Capsule().stroke(fg.opacity(0.15), lineWidth: 1))
        .accessibilityElement(children: .combine)
    }
}

struct ScreenHeader: View {
    let eyebrow: String
    let title: String
    let subtitle: String

    var body: some View {
        VStack(alignment: .leading, spacing: 5) {
            Text(eyebrow.uppercased())
                .font(.system(size: 10.5, weight: .bold))
                .tracking(1.4)
                .foregroundColor(Brand.accent)
            Text(title)
                .font(.system(size: 27, weight: .bold, design: .rounded))
                .foregroundColor(Brand.text)
            if !subtitle.isEmpty {
                Text(subtitle)
                    .font(.system(size: 13.5))
                    .foregroundColor(Brand.secondary)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

struct MetricBlock: View {
    let label: String
    let value: String
    let unit: String
    var tint: Color = Brand.heroText

    var body: some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(label)
                .font(.system(size: 11.5, weight: .medium))
                .foregroundColor(Brand.heroMuted)
            HStack(alignment: .firstTextBaseline, spacing: 3) {
                Text(value)
                    .font(.system(size: 28, weight: .bold, design: .rounded))
                    .monospacedDigit()
                    .foregroundColor(tint)
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
                Text(unit)
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundColor(Brand.heroMuted)
            }
        }
    }
}
