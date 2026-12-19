import SwiftUI

enum VehicleDataMode {
    case driving, media, records, pin

    var title: String {
        switch self {
        case .driving: return "行车轨迹"
        case .media: return "全景照片"
        case .records: return "操作记录"
        case .pin: return "控车码管理"
        }
    }
}

struct VehicleDataView: View {
    let mode: VehicleDataMode
    @EnvironmentObject var session: AppSession

    @State private var trips: [Trip] = []
    @State private var media: [MediaItem] = []
    @State private var records: [OperationRecord] = []
    @State private var pinSwitch = false
    @State private var pinText = SessionStore.controlPin
    @State private var days = 7
    @State private var loading = false
    @State private var message = ""
    @State private var fullItem: MediaItem?
    @State private var toast = ""
    @State private var shooting = false
    @State private var waitingUpload = false
    @State private var showPhotoPin = false
    @State private var photoPin = ""

    private let api = ChanAPI.shared

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 10) {
                if !message.isEmpty {
                    Text(message).font(.system(size: 12.5)).foregroundColor(Brand.tertiary)
                        .frame(maxWidth: .infinity, alignment: .center).padding(.vertical, 8)
                }
                if loading { ProgressView().frame(maxWidth: .infinity).padding(.vertical, 16) }
                switch mode {
                case .driving: drivingContent
                case .media: mediaContent
                case .records: recordsContent
                case .pin: pinContent
                }
            }
            .padding(.horizontal, 14)
            .padding(.bottom, 24)
        }
        .background(AppBackground())
        .navigationTitle(mode.title)
        .navigationBarTitleDisplayMode(.inline)
        .task { await load() }
        .sheet(item: $fullItem) { item in
            NavigationView {
                ScrollView {
                    AsyncImage(url: URL(string: item.url)) { phase in
                        if let image = phase.image { image.resizable().scaledToFit() }
                        else if phase.error != nil { EmptyTip(text: "图片加载失败") }
                        else { ProgressView().padding(40) }
                    }
                }
                .navigationTitle(item.name.isEmpty ? "全景照片" : item.name)
                .toolbar { ToolbarItem(placement: .cancellationAction) { Button("关闭") { fullItem = nil } } }
            }
        }
        .overlay(alignment: .bottom) {
            if !toast.isEmpty { ToastView(text: toast).padding(.bottom, 20) }
        }
        .alert("输入控车码", isPresented: $showPhotoPin) {
            TextField("6 位数字控车码", text: $photoPin)
                .keyboardType(.numberPad)
            Button("取消", role: .cancel) {}
            Button("拍摄") {
                let value = photoPin.trimmingCharacters(in: .whitespacesAndNewlines)
                guard value.count == 6, value.allSatisfy({ $0.isNumber }) else {
                    toast = "控车码应为 6 位数字"
                    return
                }
                SessionStore.controlPin = value
                pinText = value
                Task { await shoot() }
            }
        } message: {
            Text("车辆未设置控车码时无需填写，会使用当前登录账号的免密通道；只有服务端返回“控车码错误”时才需要输入官方 App 的 6 位控车码。")
        }
    }

    private func load() async {
        loading = true
        message = ""
        switch mode {
        case .driving:
            trips = await api.fetchTrips(days: days)
            if trips.isEmpty { message = "没有行程记录" }
        case .media:
            media = await api.fetchMedia()
        case .records:
            records = await api.fetchActionRecords()
            if records.isEmpty { message = "最近一年没有远程操作记录。" }
        case .pin:
            pinSwitch = await api.fetchPinSwitch()
        }
        loading = false
    }

    private var drivingContent: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 8) {
                ForEach([7, 30, 90], id: \.self) { d in
                    Button(d == 7 ? "7 天" : (d == 30 ? "30 天" : "90 天")) {
                        days = d
                        Task { await load() }
                    }
                    .font(.system(size: 12, weight: .medium))
                    .foregroundColor(days == d ? Brand.red : Brand.secondary)
                    .padding(.horizontal, 12).padding(.vertical, 6)
                    .background(days == d ? Brand.redSoft : Brand.idleBg)
                    .clipShape(Capsule())
                }
                Spacer()
            }
            ForEach(trips) { t in
                VStack(alignment: .leading, spacing: 6) {
                    HStack {
                        Text(t.startTime).font(.system(size: 12)).foregroundColor(Brand.tertiary)
                        Spacer()
                        Text(String(format: "%.1f km", t.mileage)).font(.system(size: 14, weight: .bold)).foregroundColor(Brand.text)
                    }
                    HStack(alignment: .top, spacing: 8) {
                        Image(systemName: "location.circle.fill").foregroundColor(Brand.red)
                        Text(t.startAddr.isEmpty ? "起点" : t.startAddr).font(.system(size: 13.5)).foregroundColor(Brand.text)
                    }
                    HStack(alignment: .top, spacing: 8) {
                        Image(systemName: "mappin.circle.fill").foregroundColor(Brand.blue)
                        Text(t.endAddr.isEmpty ? "终点" : t.endAddr).font(.system(size: 13.5)).foregroundColor(Brand.text)
                    }
                    Text(String(format: "%.0f 分钟 · 均速 %.0f km/h", t.minutes, t.avgSpeed))
                        .font(.system(size: 11.5)).foregroundColor(Brand.tertiary)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .card(radius: 14, padding: 12)
            }
        }
    }

    private var mediaContent: some View {
        VStack(alignment: .leading, spacing: 10) {
            shootBar
            if media.isEmpty && !loading {
                EmptyTip(text: "没有全景照片。点“远程拍照”下发 photograph 指令，等待车端上传。", icon: "camera.viewfinder")
            }
            LazyVGrid(columns: [GridItem(.flexible(), spacing: 8), GridItem(.flexible(), spacing: 8)], spacing: 8) {
                ForEach(media) { item in
                    Button { fullItem = item } label: {
                        VStack(alignment: .leading, spacing: 4) {
                            AsyncImage(url: URL(string: item.thumb)) { phase in
                                if let image = phase.image {
                                    image.resizable().scaledToFill()
                                } else if phase.error != nil {
                                    ZStack { Color.gray.opacity(0.15); Image(systemName: "photo").foregroundColor(Brand.tertiary) }
                                } else {
                                    ZStack { Color.gray.opacity(0.12); ProgressView() }
                                }
                            }
                            .frame(height: 110).frame(maxWidth: .infinity).clipped()
                            .clipShape(RoundedRectangle(cornerRadius: 10))
                            Text(item.time.isEmpty ? item.name : item.time)
                                .font(.system(size: 10.5)).foregroundColor(Brand.tertiary).lineLimit(1)
                        }
                    }
                    .buttonStyle(.plain)
                }
            }
        }
    }

    private var shootBar: some View {
        VStack(alignment: .leading, spacing: 8) {
            Button { requestPhotograph() } label: {
                HStack(spacing: 8) {
                    if shooting { ProgressView().tint(.white) }
                    else { Image(systemName: waitingUpload ? "arrow.triangle.2.circlepath.camera" : "camera.fill") }
                    Text(shooting ? "正在下发拍照指令…" : (waitingUpload ? "等待车端上传照片…" : "远程拍照 · 360 全景"))
                        .font(.system(size: 14, weight: .semibold))
                }
                .frame(maxWidth: .infinity).frame(minHeight: 48)
            }
            .buttonStyle(BrandButtonStyle())
            .disabled(shooting || waitingUpload)
            .opacity((shooting || waitingUpload) ? 0.7 : 1)

            Text(shooting || waitingUpload ? "拍照指令已发出，约 25 秒后自动刷新照片列表。" : "账号已开通引力域时走免密通道；只有服务端明确要求控车码时才弹输入框。")
                .font(.system(size: 11)).foregroundColor(Brand.tertiary)
        }
        .card(radius: 14, padding: 12)
    }

    private func requestPhotograph() {
        // 不预先拦截：无控车码车辆先走账号免密链路；仅服务端真的拒绝 PIN 时再弹输入框。
        photoPin = ""
        Task { await shoot() }
    }

    @MainActor
    private func shoot() async {
        guard !shooting && !waitingUpload else { return }
        shooting = true
        toast = "正在下发拍照指令…"
        let outcome = await api.sendPhotograph()
        shooting = false
        toast = outcome.message
        guard outcome.ok else {
            if outcome.message.contains("控车码错误") || outcome.message.contains("请先填写控车码") {
                photoPin = ""
                showPhotoPin = true
            }
            return
        }
        waitingUpload = true
        try? await Task.sleep(nanoseconds: 25_000_000_000)
        await load()
        waitingUpload = false
        toast = media.isEmpty ? "拍照指令已生效，照片尚未上传，可稍后下拉刷新" : "已刷新，收到 \(media.count) 张全景照片"
    }

    private var recordsContent: some View {
        VStack(alignment: .leading, spacing: 8) {
            ForEach(records) { r in
                VStack(alignment: .leading, spacing: 5) {
                    HStack {
                        Text(r.label).font(.system(size: 14.5, weight: .semibold)).foregroundColor(Brand.text)
                        Spacer()
                        Text(r.status).font(.system(size: 12, weight: .medium))
                            .foregroundColor(r.ok ? Brand.green : Brand.orange)
                    }
                    Text(r.sendTime).font(.system(size: 11.5)).foregroundColor(Brand.tertiary)
                    if !r.result.isEmpty {
                        Text(r.result).font(.system(size: 12.5)).foregroundColor(Brand.secondary)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .card(radius: 14, padding: 12)
            }
        }
    }

    private var pinContent: some View {
        VStack(alignment: .leading, spacing: 12) {
            VStack(alignment: .leading, spacing: 8) {
                Text("控车码").font(.system(size: 15, weight: .semibold)).foregroundColor(Brand.text)
                Text(pinSwitch ? "账号已在官方 App 设置过控车码。本机保存的控车码仅用于本 App 下发指令。"
                               : "账号还没有控车码。请先在官方 App 中设置，再回到这里填写。")
                    .font(.system(size: 12.5)).foregroundColor(Brand.secondary)
                SecureField("输入 6 位控车码", text: $pinText)
                    .keyboardType(.numberPad)
                    .font(.system(size: 17, weight: .semibold))
                    .padding(.horizontal, 12).frame(height: 48)
                    .background(Brand.bg).clipShape(RoundedRectangle(cornerRadius: 11))
                    .overlay(RoundedRectangle(cornerRadius: 11).stroke(Brand.stroke))
                Button("保存控车码") {
                    let v = pinText.trimmingCharacters(in: .whitespacesAndNewlines)
                    guard v.count == 6, v.allSatisfy({ $0.isNumber }) else { toast = "请输入 6 位数字控车码"; return }
                    SessionStore.controlPin = v
                    toast = "控车码已保存"
                }
                .buttonStyle(BrandButtonStyle())
                Text("6 位数字，只保存在本机，用于下发控车指令；与官方 App 设置的控车码保持一致。")
                    .font(.system(size: 11.5)).foregroundColor(Brand.tertiary)
            }
            .card(radius: 16, padding: 14)
        }
    }
}
