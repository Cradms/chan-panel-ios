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
            sv.place(at: CGPoint(x: x, y: y), proposal: ProposedViewSize(width: size.width, height: size.height))
            x += size.width + spacing
            rowH = max(rowH, size.height)
        }
    }
}

struct SectionTitle: View {
    let title: String
    var trailing: String = ""
    var body: some View {
        HStack {
            Text(title).font(.system(size: 14, weight: .semibold)).foregroundColor(Brand.text)
            Spacer()
            if !trailing.isEmpty {
                Text(trailing).font(.system(size: 12)).foregroundColor(Brand.tertiary)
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
        HStack(spacing: 10) {
            Image(systemName: icon).foregroundColor(Brand.red).frame(width: 22)
            Text(title).font(.system(size: 14.5)).foregroundColor(Brand.text)
            Spacer()
            if badge > 0 {
                Text("\(badge)")
                    .font(.system(size: 11, weight: .bold)).foregroundColor(.white)
                    .padding(.horizontal, 6).padding(.vertical, 2)
                    .background(Brand.red).clipShape(Capsule())
            }
            if !value.isEmpty {
                Text(value).font(.system(size: 12.5)).foregroundColor(Brand.tertiary)
            }
            Image(systemName: "chevron.right").font(.system(size: 11, weight: .semibold)).foregroundColor(Brand.tertiary)
        }
        .padding(.vertical, 10)
        .contentShape(Rectangle())
    }
}

struct ToastView: View {
    let text: String
    var body: some View {
        Text(text)
            .font(.system(size: 13, weight: .medium))
            .foregroundColor(.white)
            .padding(.horizontal, 16).padding(.vertical, 10)
            .background(Color.black.opacity(0.82))
            .clipShape(Capsule())
    }
}

struct EmptyTip: View {
    let text: String
    var body: some View {
        Text(text)
            .font(.system(size: 13))
            .foregroundColor(Brand.tertiary)
            .frame(maxWidth: .infinity)
            .padding(.vertical, 24)
    }
}
