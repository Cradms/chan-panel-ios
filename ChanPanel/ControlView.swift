import SwiftUI
import UIKit

struct ControlView: View {
    @EnvironmentObject var session: AppSession

    @State private var channel = 0
    @State private var didInitChannel = false
    @State private var editing = false
    @State private var selectedAction: ControlAction?
    @State private var order: [ControlAction] = ControlAction.defaultOrder
    @State private var widths: [String: Int] = [:]
    @State private var busyAction: ControlAction?
    @State private var pendingAction: ControlAction?
    @State private var temp = 24
    @State private var toast: String?

    var body: some View {
        ScrollView {
            VStack(spacing: 14) {
                header
                heroCard
                statusRow
                channelTabs

                if channel == 0 {
                    cloudPane
                } else {
                    DigitalKeyPanel()
                }
            }
            .padding(.horizontal, 16)
            .padding(.top, 48)
            .padding(.bottom, 28)
        }
        .background(AppBackground())
        .navigationBarHidden(true)
        .onAppear {
            if !didInitChannel {
                didInitChannel = true
                channel = SessionStore.defaultPage == 2 ? 1 : 0
            }
            let saved = SessionStore.controlOrder.compactMap { ControlAction(rawValue: $0)?.togglePrimary }
            var merged: [ControlAction] = []
            for a in saved + ControlAction.defaultOrder where !merged.contains(a) { merged.append(a) }
            order = merged
            SessionStore.controlOrder = merged.map { $0.rawValue }
            widths = SessionStore.controlWidths
            if let s = session.status, let t = Double(s.acTemperature), t > 0 { temp = Int(t) }
            consumeWidgetAction()
        }
        .onChange(of: session.pendingWidgetAction) { _ in
            consumeWidgetAction()
        }
        .overlay(alignment: .bottom) {
            if let t = toast {
                ToastView(text: t).padding(.horizontal, 24).padding(.bottom, 18).transition(.move(edge: .bottom).combined(with: .opacity))
            }
        }
        .animation(.easeOut(duration: 0.2), value: toast)
        .alert(item: $pendingAction) { action in
            Alert(title: Text("确认执行「\(action.label)」？"),
                  message: Text(action == .openAir ? "空调设定 \(temp)℃" : "指令将发送到 \(session.carTitle)"),
                  primaryButton: .default(Text("执行")) { Task { await run(action) } },
                  secondaryButton: .cancel(Text("取消")))
        }
    }

    // MARK: Header

    private var header: some View {
        HStack(alignment: .top, spacing: 12) {
            ScreenHeader(eyebrow: "CHAN-PANEL · LIVE", title: "控车",
                         subtitle: "\(session.carTitle) · 更新于 \(timeLabel)")
            Spacer(minLength: 0)
            CircleIconButton(icon: "arrow.clockwise", tint: Brand.accent) {
                Task { await session.refreshAll() }
            }
            .accessibilityLabel("刷新车况")
        }
    }

    private var timeLabel: String {
        guard let d = session.lastUpdated else { return "--:--" }
        let f = DateFormatter(); f.dateFormat = "HH:mm"
        return f.string(from: d)
    }

    // MARK: Hero

    private var heroCard: some View {
        ZStack(alignment: .topTrailing) {
            RoundedRectangle(cornerRadius: 28, style: .continuous)
                .fill(LinearGradient(colors: [Brand.heroTop, Brand.heroBottom],
                                     startPoint: .topLeading, endPoint: .bottomTrailing))

            Circle().fill(Brand.accent.opacity(0.22))
                .frame(width: 210, height: 210)
                .blur(radius: 38)
                .offset(x: 66, y: -96)
            Circle().fill(Color(hex: 0x2563EB).opacity(0.18))
                .frame(width: 180, height: 180)
                .blur(radius: 40)
                .offset(x: -150, y: 110)

            VStack(alignment: .leading, spacing: 14) {
                HStack(alignment: .top) {
                    VStack(alignment: .leading, spacing: 5) {
                        Text(session.carTitle)
                            .font(.system(size: 27, weight: .bold, design: .rounded))
                            .foregroundColor(Brand.heroText)
                            .lineLimit(1)
                            .minimumScaleFactor(0.7)
                        HStack(spacing: 6) {
                            Circle().fill(Brand.green).frame(width: 7, height: 7)
                                .shadow(color: Brand.green.opacity(0.7), radius: 4)
                            Text("在线 · 车辆已连接")
                                .font(.system(size: 12, weight: .medium))
                                .foregroundColor(Brand.heroMuted)
                        }
                    }
                    Spacer()
                    if session.loading {
                        ProgressView().tint(.white).scaleEffect(0.85).padding(.top, 6)
                    }
                }

                HStack(alignment: .center, spacing: 16) {
                    carVisual
                    HStack(spacing: 20) {
                        MetricBlock(label: "续航", value: session.status?.range ?? "--", unit: "km")
                        MetricBlock(label: "油量", value: session.status?.fuel ?? "--", unit: "L")
                    }
                    Spacer(minLength: 0)
                }

                HStack(spacing: 8) {
                    Image(systemName: "clock").font(.system(size: 11, weight: .medium))
                    Text("\(session.status?.terminalTime ?? "--") 更新").font(.system(size: 11.5)).lineLimit(1)
                    Spacer()
                    Text(session.selectedCar?.vin ?? SessionStore.vin)
                        .font(.system(size: 10.5, weight: .medium, design: .monospaced))
                        .lineLimit(1)
                        .minimumScaleFactor(0.65)
                }
                .foregroundColor(Brand.heroMuted)
            }
            .padding(18)
        }
        .clipShape(RoundedRectangle(cornerRadius: 28, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 28, style: .continuous).stroke(Brand.heroStroke, lineWidth: 1))
        .shadow(color: Color.black.opacity(0.28), radius: 22, x: 0, y: 12)
    }

    private var carVisual: some View {
        ZStack {
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .fill(Color.white.opacity(0.065))
            if let img = session.carImage {
                Image(uiImage: img)
                    .resizable().scaledToFit()
                    .padding(6)
            } else {
                Image(systemName: "car.side.fill")
                    .font(.system(size: 38, weight: .regular))
                    .foregroundColor(Color.white.opacity(0.78))
            }
        }
        .frame(width: 112, height: 74)
        .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous).stroke(Color.white.opacity(0.10), lineWidth: 1))
        .accessibilityHidden(true)
    }

    // MARK: Status

    private var statusRow: some View {
        HStack(spacing: 7) {
            StatusChip(icon: (session.status?.locked ?? true) ? "lock.fill" : "lock.open.fill",
                       text: lockText, state: session.status?.locked)
            StatusChip(icon: "power", text: engineText, state: session.status?.engineOn)
            StatusChip(icon: "rectangle.split.3x1", text: windowText, state: session.status?.windowsClosed)
            Spacer(minLength: 0)
        }
    }

    private var lockText: String {
        guard let v = session.status?.locked else { return "车锁 --" }
        return v ? "已上锁" : "未上锁"
    }

    private var engineText: String {
        guard let v = session.status?.engineOn else { return "发动机 --" }
        return v ? "发动机运行" : "发动机已熄火"
    }

    private var windowText: String {
        guard let v = session.status?.windowsClosed else { return "车窗 --" }
        return v ? "车窗已关" : "车窗未关"
    }

    // MARK: Channel

    private var channelTabs: some View {
        HStack(spacing: 4) {
            segment("云端控车", "antenna.radiowaves.left.and.right", 0)
            segment("蓝牙控车", "wave.3.right", 1)
        }
        .padding(4)
        .background(Brand.surface2)
        .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous).stroke(Brand.stroke, lineWidth: 1))
    }

    private func segment(_ title: String, _ icon: String, _ value: Int) -> some View {
        let selected = channel == value
        return Button {
            channel = value
            editing = false
            selectedAction = nil
        } label: {
            HStack(spacing: 6) {
                Image(systemName: icon).font(.system(size: 12, weight: .semibold))
                Text(title).font(.system(size: 14, weight: .semibold))
            }
            .foregroundColor(selected ? Brand.accent : Brand.secondary)
            .frame(maxWidth: .infinity).frame(minHeight: 44)
            .background(selected ? Brand.surface : Color.clear)
            .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
            .shadow(color: selected ? Color.black.opacity(0.08) : .clear, radius: 8, y: 3)
        }
        .buttonStyle(PressableTileStyle())
        .accessibilityAddTraits(selected ? .isSelected : [])
    }

    // MARK: Cloud pane

    private var cloudPane: some View {
        VStack(spacing: 10) {
            HStack(spacing: 8) {
                Text(channel == 0 ? "\(order.count) 组双态控车指令" : "近场数字钥匙")
                    .font(.system(size: 12.5, weight: .medium))
                    .foregroundColor(Brand.secondary)
                Spacer()
                if channel == 0 {
                    Button(editing ? "完成" : "编辑布局") {
                        editing.toggle()
                        if editing { selectedAction = order.first } else { selectedAction = nil }
                    }
                    .font(.system(size: 12.5, weight: .semibold))
                    .foregroundColor(Brand.accent)
                    .frame(minHeight: 44)
                    .padding(.horizontal, 6)
                }
            }

            if channel == 0 {
                if editing { editBar }
                FlowLayout(spacing: 10) {
                    ForEach(order) { action in
                        tile(action)
                    }
                }
            } else {
                DigitalKeyPanel()
            }
        }
    }

    private var editBar: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 8) {
                Image(systemName: "slider.horizontal.3")
                    .foregroundColor(Brand.accent)
                Text(selectedAction?.label ?? "点选下方方块")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundColor(Brand.text)
                Spacer()
                Button { if let a = selectedAction { move(a, -1) } } label: {
                    Image(systemName: "arrow.left").frame(width: 36, height: 36)
                }
                .buttonStyle(PressableTileStyle())
                .foregroundColor(Brand.secondary)
                .accessibilityLabel("向前移动")
                Button { if let a = selectedAction { move(a, 1) } } label: {
                    Image(systemName: "arrow.right").frame(width: 36, height: 36)
                }
                .buttonStyle(PressableTileStyle())
                .foregroundColor(Brand.secondary)
                .accessibilityLabel("向后移动")
            }
            if let a = selectedAction {
                HStack(spacing: 8) {
                    Text("宽度").font(.system(size: 12)).foregroundColor(Brand.tertiary)
                    ForEach([2, 3, 4], id: \.self) { n in
                        Button("\(n) 列") { setWidth(a, n) }
                            .font(.system(size: 12, weight: .semibold))
                            .foregroundColor(columns(a) == n ? .white : Brand.secondary)
                            .padding(.horizontal, 12).frame(minHeight: 36)
                            .background(columns(a) == n ? Brand.accent : Brand.surface2)
                            .clipShape(Capsule())
                    }
                    Spacer()
                }
            }
        }
        .padding(12)
        .background(Brand.surface)
        .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous).stroke(Brand.stroke, lineWidth: 1))
    }

    private func columns(_ action: ControlAction) -> Int {
        // 双态开关至少有半个屏幕宽度，避免四列小卡片里滑动条和文字挤在一起。
        if action.togglePartner != nil { return 2 }
        let v = widths[action.rawValue] ?? 2
        return [2, 3, 4].contains(v) ? v : 2
    }

    private func statusCaption(_ primary: ControlAction) -> String {
        switch primary {
        case .lock:
            guard let v = session.status?.locked else { return "车锁状态 · 等待刷新" }
            return v ? "当前 · 已上锁" : "当前 · 未上锁"
        case .remoteStart:
            guard let v = session.status?.engineOn else { return "发动机 · 等待刷新" }
            return v ? "当前 · 发动机运行" : "当前 · 已熄火"
        case .openAir:
            guard let v = session.status?.acOn else { return "空调 · 等待刷新" }
            return v ? "当前 · 空调开启" : "当前 · 空调关闭"
        case .openWindows:
            guard let v = session.status?.windowsClosed else { return "车窗 · 等待刷新" }
            return v ? "当前 · 车窗全关" : "当前 · 车窗有开启"
        case .openSunroof:
            guard let v = session.status?.sunroofOpen else { return "天窗 · 等待刷新" }
            return v ? "当前 · 天窗开启" : "当前 · 天窗关闭"
        case .openTrunk:
            guard let v = session.status?.trunkOpen else { return "后备箱 · 等待刷新" }
            return v ? "当前 · 后备箱开启" : "当前 · 后备箱关闭"
        default:
            return ""
        }
    }

    private func tint(_ action: ControlAction) -> Color {
        switch action {
        case .lock, .unlock: return Brand.accent
        case .openAir, .closeAir: return Brand.blue
        case .remoteStart, .remoteStop: return Brand.green
        case .openWindows, .closeWindows, .windowSlit, .openSunroof, .closeSunroof: return Brand.purple
        case .flashLight, .hornWhistle, .searchCar: return Brand.orange
        case .openTrunk, .closeTrunk: return Brand.secondary
        }
    }

    /// 当前应执行的动作：例如已上锁时按钮显示“解锁”，成功解锁后滑回“锁车”。
    private func targetAction(for primary: ControlAction) -> ControlAction {
        switch primary {
        case .lock:
            return session.status?.locked == true ? .unlock : .lock
        case .remoteStart:
            return session.status?.engineOn == true ? .remoteStop : .remoteStart
        case .openAir:
            return session.status?.acOn == true ? .closeAir : .openAir
        case .openWindows:
            return session.status?.windowsClosed == false ? .closeWindows : .openWindows
        case .openSunroof:
            return session.status?.sunroofOpen == true ? .closeSunroof : .openSunroof
        case .openTrunk:
            return session.status?.trunkOpen == true ? .closeTrunk : .openTrunk
        default:
            return primary
        }
    }

    private func pairSwitch(primary: ControlAction, target: ControlAction, cols: Int) -> some View {
        let partner = primary.togglePartner ?? target
        let color = tint(target)
        let activeFont: CGFloat = cols == 4 ? 9.5 : 11.5
        return GeometryReader { geo in
            ZStack {
                Capsule().fill(Brand.bg)
                // 只显示非激活一侧的灰色文字；激活一侧由实色滑块承载，避免两层文字叠字。
                HStack(spacing: 0) {
                    if target == primary {
                        Color.clear.frame(maxWidth: .infinity)
                    } else {
                        Text(primary.label)
                            .font(.system(size: 10.5, weight: .medium))
                            .foregroundColor(Brand.tertiary.opacity(0.72))
                            .lineLimit(1)
                            .frame(maxWidth: .infinity)
                    }
                    if target == partner {
                        Color.clear.frame(maxWidth: .infinity)
                    } else {
                        Text(partner.label)
                            .font(.system(size: 10.5, weight: .medium))
                            .foregroundColor(Brand.tertiary.opacity(0.72))
                            .lineLimit(1)
                            .frame(maxWidth: .infinity)
                    }
                }

                HStack(spacing: 4) {
                    Image(systemName: target.icon).font(.system(size: activeFont, weight: .semibold))
                    Text(target.label).font(.system(size: activeFont, weight: .semibold))
                        .lineLimit(1).minimumScaleFactor(0.72)
                }
                .foregroundColor(.white)
                .frame(width: max(30, geo.size.width / 2 - 4), height: 32)
                .background(color)
                .clipShape(Capsule())
                .shadow(color: color.opacity(0.28), radius: 5, y: 2)
                .offset(x: target == primary ? 2 : (geo.size.width / 2 + 2))
                .animation(.spring(response: 0.36, dampingFraction: 0.84), value: target)
            }
        }
        .frame(height: 36)
    }

    private func tile(_ action: ControlAction) -> some View {
        let cols = columns(action)
        let total = UIScreen.main.bounds.width - 32
        let width = (total - CGFloat(cols - 1) * 10) / CGFloat(cols)
        let target = targetAction(for: action)
        let busy = busyAction == target
        let selected = editing && selectedAction == action
        let isPair = action.togglePartner != nil
        let cardHeight: CGFloat
        if isPair {
            cardHeight = action == .openAir ? 132 : 108
        } else {
            cardHeight = cols == 4 ? 104 : 116
        }
        return VStack(alignment: .leading, spacing: 0) {
            if isPair {
                HStack(spacing: 4) {
                    Text(statusCaption(action))
                        .font(.system(size: 11.5, weight: .medium))
                        .foregroundColor(Brand.tertiary)
                        .lineLimit(1)
                        .minimumScaleFactor(0.75)
                    Spacer(minLength: 4)
                    if busy { ProgressView().tint(Brand.accent).scaleEffect(0.8) }
                    else if selected {
                        Image(systemName: "checkmark.circle.fill").foregroundColor(Brand.accent)
                    }
                }
                .frame(height: 20)
                Spacer(minLength: 6)
                pairSwitch(primary: action, target: target, cols: cols)
            } else {
                HStack(alignment: .top) {
                    IconBadge(icon: target.icon, tint: tint(target), size: cols == 4 ? 34 : 42)
                        .animation(.spring(response: 0.34, dampingFraction: 0.82), value: target)
                    Spacer(minLength: 4)
                    if busy { ProgressView().tint(Brand.accent) }
                    else if selected {
                        Image(systemName: "checkmark.circle.fill").foregroundColor(Brand.accent)
                    }
                }
                Spacer(minLength: 5)
                Text(target.label)
                    .font(.system(size: cols == 4 ? 12.5 : 15, weight: .semibold))
                    .foregroundColor(Brand.text)
                    .lineLimit(1)
                    .minimumScaleFactor(0.68)
            }
            if action == .openAir && cols == 2 {
                HStack(spacing: 6) {
                    Button { temp = max(16, temp - 1) } label: {
                        Image(systemName: "minus.circle.fill").font(.system(size: 18)).foregroundColor(Brand.secondary)
                            .frame(width: 32, height: 32)
                    }.buttonStyle(.plain)
                    Text("\(temp)℃").font(.system(size: 12, weight: .semibold)).monospacedDigit().foregroundColor(Brand.secondary)
                    Button { temp = min(32, temp + 1) } label: {
                        Image(systemName: "plus.circle.fill").font(.system(size: 18)).foregroundColor(Brand.accent)
                            .frame(width: 32, height: 32)
                    }.buttonStyle(.plain)
                }
                .padding(.top, 3)
            } else if action == .openAir {
                Text("\(temp)℃").font(.system(size: 11, weight: .medium)).monospacedDigit().foregroundColor(Brand.secondary)
                    .padding(.top, 2)
            }
        }
        .padding(13)
        .frame(width: width, height: cardHeight, alignment: .leading)
        .background(Brand.surface)
        .clipShape(RoundedRectangle(cornerRadius: 20, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 20, style: .continuous)
            .stroke(selected ? Brand.accent : Brand.stroke, lineWidth: selected ? 1.6 : 1))
        .shadow(color: Color.black.opacity(0.05), radius: 10, y: 5)
        .opacity(busy ? 0.62 : 1)
        .contentShape(Rectangle())
        .onTapGesture {
            if busyAction != nil { return }
            if editing { selectedAction = action }
            else { pendingAction = target }
        }
        .accessibilityElement(children: .combine)
        .accessibilityLabel("\(target.label)，\(action == .openAir ? "设定 \(temp) 摄氏度" : "")")
    }

    private func consumeWidgetAction() {
        guard let action = session.pendingWidgetAction else { return }
        channel = 0
        editing = false
        selectedAction = nil
        session.pendingWidgetAction = nil
        if busyAction != nil {
            pendingAction = action
            return
        }
        // 小组件是一次点击深链：进入 App 后直接下发，不再多弹一次确认框。
        Task { await run(action) }
    }

    private func setWidth(_ action: ControlAction, _ n: Int) {
        widths[action.rawValue] = n
        SessionStore.controlWidths = widths
    }

    private func move(_ action: ControlAction, _ delta: Int) {
        guard let i = order.firstIndex(of: action) else { return }
        let j = i + delta
        guard j >= 0 && j < order.count else { return }
        order.swapAt(i, j)
        SessionStore.controlOrder = order.map { $0.rawValue }
    }

    private func run(_ action: ControlAction) async {
        busyAction = action
        let outcome = await session.sendControl(action, temperature: action == .openAir ? "\(temp)" : nil)
        busyAction = nil
        toast = outcome.message
        DispatchQueue.main.asyncAfter(deadline: .now() + 2.8) {
            if toast == outcome.message { toast = nil }
        }
    }
}
