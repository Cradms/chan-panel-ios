import SwiftUI

struct FlowLayout: Layout {
    var spacing: CGFloat = 10

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let width = proposal.width ?? 320
        var x: CGFloat = 0, y: CGFloat = 0, rowH: CGFloat = 0, maxX: CGFloat = 0
        for sv in subviews {
            let size = sv.sizeThatFits(.unspecified)
            if x > 0 && x + size.width > width {
                x = 0; y += rowH + spacing; rowH = 0
            }
            x += size.width + spacing
            rowH = max(rowH, size.height)
            maxX = max(maxX, x - spacing)
        }
        return CGSize(width: max(width, maxX), height: y + rowH)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        var x = bounds.minX, y = bounds.minY, rowH: CGFloat = 0
        for sv in subviews {
            let size = sv.sizeThatFits(.unspecified)
            if x > bounds.minX && x + size.width > bounds.maxX {
                x = bounds.minX; y += rowH + spacing; rowH = 0
            }
            sv.place(at: CGPoint(x: x, y: y),
                     proposal: ProposedViewSize(width: size.width, height: size.height))
            x += size.width + spacing
            rowH = max(rowH, size.height)
        }
    }
}

struct SectionTitle: View {
    let title: String
    var trailing: String = ""
    var body: some View {
        HStack(alignment: .firstTextBaseline) {
            Text(title)
                .font(.system(size: 15, weight: .semibold))
                .foregroundColor(Brand.text)
            Spacer()
            if !trailing.isEmpty {
                Text(trailing)
                    .font(.system(size: 11.5, weight: .medium))
                    .foregroundColor(Brand.tertiary)
            }
        }
    }
}

struct RowLink: View {
    let icon: String
    let title: String
    var value: String = ""
    var badge: Int = 0

    var body: some View {
        HStack(spacing: 12) {
            IconBadge(icon: icon, tint: Brand.secondary, size: 34)
            Text(title)
                .font(.system(size: 15, weight: .medium))
                .foregroundColor(Brand.text)
            Spacer()
            if badge > 0 {
                Text("\(badge)")
                    .font(.system(size: 11, weight: .bold))
                    .monospacedDigit()
                    .foregroundColor(.white)
                    .padding(.horizontal, 7).padding(.vertical, 3)
                    .background(Brand.accent).clipShape(Capsule())
            }
            if !value.isEmpty {
                Text(value)
                    .font(.system(size: 12.5))
                    .foregroundColor(Brand.tertiary)
                    .lineLimit(1)
            }
            Image(systemName: "chevron.right")
                .font(.system(size: 11, weight: .semibold))
                .foregroundColor(Brand.tertiary.opacity(0.8))
        }
        .frame(minHeight: 50)
        .contentShape(Rectangle())
    }
}

struct RowDivider: View {
    var body: some View {
        Rectangle().fill(Brand.stroke).frame(height: 1).padding(.leading, 46)
    }
}

struct ToastView: View {
    let text: String
    var body: some View {
        HStack(spacing: 8) {
            Image(systemName: "checkmark.circle.fill").font(.system(size: 14))
            Text(text).font(.system(size: 13, weight: .medium)).lineLimit(3)
        }
        .foregroundColor(.white)
        .padding(.horizontal, 16).padding(.vertical, 11)
        .background(.ultraThinMaterial)
        .background(Color(hex: 0x0B1120).opacity(0.92))
        .clipShape(Capsule())
        .overlay(Capsule().stroke(Color.white.opacity(0.14), lineWidth: 1))
        .shadow(color: .black.opacity(0.28), radius: 16, y: 8)
    }
}

struct EmptyTip: View {
    let text: String
    var icon: String = "tray"
    var body: some View {
        VStack(spacing: 8) {
            Image(systemName: icon).font(.system(size: 24, weight: .medium)).foregroundColor(Brand.tertiary)
            Text(text).font(.system(size: 13)).foregroundColor(Brand.tertiary)
                .multilineTextAlignment(.center)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 26)
    }
}

/// 小型图标按钮（44pt 点击区）。
struct CircleIconButton: View {
    let icon: String
    var tint: Color = Brand.accent
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Image(systemName: icon)
                .font(.system(size: 15, weight: .semibold))
                .foregroundColor(tint)
                .frame(width: 44, height: 44)
                .background(Brand.surface)
                .clipShape(Circle())
                .overlay(Circle().stroke(Brand.stroke, lineWidth: 1))
        }
        .buttonStyle(PressableTileStyle())
    }
}
