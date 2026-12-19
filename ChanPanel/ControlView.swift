import SwiftUI
import UIKit

struct ControlView: View {
    @EnvironmentObject var session: AppSession

    @State private var channel = 0
    @State private var didInitChannel = false
    @State private var editing = false
    @State private var order: [ControlAction] = ControlAction.defaultOrder
    @State private var widths: [String: Int] = [:]
    @State private var busyAction: ControlAction?
    @State private var pendingAction: ControlAction?
    @State private var temp = 24
    @State private var toast: String?

    var body: some View {
        ScrollView {
            VStack(spacing: 12) {
                heroCard
                pillsRow
                channelTabs

                if channel == 0 { cloudPane } else { DigitalKeyPanel() }
            }
            .padding(.horizontal, 14)
            .padding(.bottom, 20)
        }
        .background(Brand.bg.ignoresSafeArea())
        .navigationTitle("控车")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .navigationBarTrailing) {
                Button { Task { await session.refreshAll() } } label: {
                    Image(systemName: "arrow.clockwise").foregroundColor(Brand.red)
                }
            }
        }
        .onAppear {
            if !didInitChannel {
                didInitChannel = true
                channel = SessionStore.defaultPage == 2 ? 1 : 0
            }
            let saved = SessionStore.controlOrder.compactMap { ControlAction(rawValue: $0) }
            var merged = saved.filter { ControlAction.allCases.contains($0) }
            for a in ControlAction.defaultOrder where !merged.contains(a) { merged.append(a) }
            order = merged
            widths = SessionStore.controlWidths
            if let s = session.status {
                if let t = Double(s.acTemperature), t > 0 { temp = Int(t) }
            }
        }
        .overlay(alignment: .bottom) {
            if let t = toast {
                ToastView(text: t).padding(.bottom, 22).transition(.opacity)
            }
        }
        .alert(item: $pendingAction) { action in
            Alert(title: Text("确认下发「\(action.label)」"),
                  message: Text(action == .openAir ? "空调温度 \(temp)℃" : "指令将发送到当前车辆"),
                  primaryButton: .default(Text("执行")) { Task { await run(action) } },
                  secondaryButton: .cancel(Text("取消")))
        }
    }

    // MARK: hero

    private var heroCard: some View {
        VStack(spacing: 10) {
            HStack {
                Text(session.carTitle).font(.system(size: 17, weight: .bold)).foregroundColor(Brand.text)
                Text("● 在线").font(.system(size: 11, weight: .medium)).foregroundColor(Brand.green)
                Spacer()
                if session.loading { ProgressView().scaleEffect(0.8) }
            }
            HStack(spacing: 12) {
                if let img = session.carImage {
                    Image(uiImage: img).resizable().scaledToFit().frame(width: 130, height: 72)
                } else {
                    ZStack {
                        RoundedRectangle(cornerRadius: 12).fill(Brand.bg).frame(width: 130, height: 72)
                        Image(systemName: "car.side.fill").font(.system(size: 34)).foregroundColor(Brand.tertiary)
                    }
                }
                VStack(alignment: .leading, spacing: 8) {
                    HStack(spacing: 14) {
                        miniStat("续航", session.status?.range ?? "--", "km")
                        miniStat("油量", session.status?.fuel ?? "--", "L")
                    }
                    Text(updatedText).font(.system(size: 11)).foregroundColor(Brand.tertiary)
                }
                Spacer(minLength: 0)
            }
        }
        .card(radius: 16, padding: 14)
    }

    private func miniStat(_ label: String, _ value: String, _ unit: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(label).font(.system(size: 11)).foregroundColor(Brand.tertiary)
            HStack(alignment: .firstTextBaseline, spacing: 2) {
                Text(value).font(.system(size: 21, weight: .bold, design: .rounded)).foregroundColor(Brand.text)
                Text(unit).font(.system(size: 10)).foregroundColor(Brand.tertiary)
            }
        }
    }

    private var updatedText: String {
        guard let d = session.lastUpdated else { return "等待刷新" }
        let f = DateFormatter(); f.dateFormat = "HH:mm"
        return "更新于 \(f.string(from: d))"
    }

    private var pillsRow: some View {
        HStack(spacing: 8) {
            pill("车锁", lockState)
            pill("发动机", engineState)
            pill("车窗", windowState)
            Spacer(minLength: 0)
        }
    }

    private var lockState: (Bool?, String) {
        guard let locked = session.status?.locked else { return (nil, "车锁 --") }
        return (locked, locked ? "车锁 已锁" : "车锁 未锁")
    }

    private var engineState: (Bool?, String) {
        guard let on = session.status?.engineOn else { return (nil, "发动机 --") }
        return (on, on ? "发动机 运行" : "发动机 已熄火")
    }

    private var windowState: (Bool?, String) {
        guard let closed = session.status?.windowsClosed else { return (nil, "车窗 --") }
        return (closed, closed ? "车窗 已关" : "车窗 未关")
    }

    private func pill(_ title: String, _ state: (Bool?, String)) -> some View {
        let fg: Color = state.0 == nil ? Brand.secondary : (state.0 == true ? Brand.green : Brand.orange)
        let bg: Color = state.0 == nil ? Brand.idleBg : (state.0 == true ? Brand.okBg : Brand.warnBg)
        return Text(state.1)
            .font(.system(size: 11.5, weight: .semibold))
            .foregroundColor(fg)
            .padding(.horizontal, 9).padding(.vertical, 5)
            .background(bg)
            .clipShape(Capsule())
    }

    private var channelTabs: some View {
        HStack(spacing: 0) {
            tab("云端控车", 0)
            tab("蓝牙控车", 1)
            Spacer()
            if channel == 0 {
                Button(editing ? "完成" : "编辑") { editing.toggle() }
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundColor(Brand.red)
            }
        }
        .padding(.top, 2)
    }

    private func tab(_ title: String, _ value: Int) -> some View {
        Button { channel = value; editing = false } label: {
            VStack(spacing: 5) {
                Text(title)
                    .font(.system(size: 14.5, weight: channel == value ? .semibold : .regular))
                    .foregroundColor(channel == value ? Brand.text : Brand.tertiary)
                Rectangle().fill(channel == value ? Brand.red : Color.clear).frame(height: 2)
                    .frame(width: 64)
            }
        }
    }

    // MARK: cloud pane

    private var cloudPane: some View {
        VStack(alignment: .leading, spacing: 8) {
            if editing {
                Text("点方块切宽度（2→3→4 列）· 左右箭头调顺序 · 点「完成」保存")
                    .font(.system(size: 11.5)).foregroundColor(Brand.tertiary)
            }
            FlowLayout(spacing: 10) {
                ForEach(order) { action in
                    tile(action)
                }
            }
        }
    }

    private func columns(_ action: ControlAction) -> Int {
        let v = widths[action.rawValue] ?? 2
        return [2, 3, 4].contains(v) ? v : 2
    }

    private func tile(_ action: ControlAction) -> some View {
        let cols = columns(action)
        let total = UIScreen.main.bounds.width - 28
        let width = (total - CGFloat(cols - 1) * 10) / CGFloat(cols)
        let busy = busyAction == action
        return ZStack(alignment: .topTrailing) {
            VStack(alignment: .leading, spacing: 6) {
                Image(systemName: action.icon)
                    .font(.system(size: 19, weight: .medium))
                    .foregroundColor(action == .lock ? Brand.red : Brand.text)
                Spacer(minLength: 0)
                Text(action.label)
                    .font(.system(size: cols == 4 ? 11.5 : 13, weight: .semibold))
                    .foregroundColor(Brand.text)
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
                if action == .openAir {
                    HStack(spacing: 4) {
                        Button { temp = max(16, temp - 1) } label: {
                            Image(systemName: "minus.circle").font(.system(size: 16)).foregroundColor(Brand.tertiary)
                        }.buttonStyle(.plain)
                        Text("\(temp)℃").font(.system(size: 12, weight: .medium)).foregroundColor(Brand.secondary)
                        Button { temp = min(32, temp + 1) } label: {
                            Image(systemName: "plus.circle").font(.system(size: 16)).foregroundColor(Brand.tertiary)
                        }.buttonStyle(.plain)
                    }
                }
            }
            .padding(11)
            .frame(width: width, height: cols == 4 ? 92 : 82, alignment: .leading)
            .background(Brand.surface)
            .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).stroke(Brand.stroke, lineWidth: 1))
            .opacity(busy ? 0.55 : 1)

            if busy {
                ProgressView().padding(10)
            } else if editing {
                HStack(spacing: 4) {
                    Button { cycleWidth(action) } label: {
                        Text("\(cols)列").font(.system(size: 10, weight: .bold)).foregroundColor(.white)
                            .padding(.horizontal, 5).padding(.vertical, 3).background(Brand.blue).clipShape(Capsule())
                    }.buttonStyle(.plain)
                    Button { move(action, -1) } label: {
                        Image(systemName: "arrow.left.circle.fill").foregroundColor(Brand.tertiary)
                    }.buttonStyle(.plain)
                    Button { move(action, 1) } label: {
                        Image(systemName: "arrow.right.circle.fill").foregroundColor(Brand.tertiary)
                    }.buttonStyle(.plain)
                }
                .font(.system(size: 15))
                .padding(5)
            }
        }
        .contentShape(Rectangle())
        .onTapGesture {
            if editing { cycleWidth(action) }
            else if busyAction == nil { pendingAction = action }
        }
    }

    private func cycleWidth(_ action: ControlAction) {
        let cur = columns(action)
        let next = cur == 2 ? 3 : (cur == 3 ? 4 : 2)
        widths[action.rawValue] = next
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
