import SwiftUI

enum InfoCategory {
    case control
    case security

    var title: String { self == .control ? "点火熄火" : "安全守护" }
    var path: String { self == .control ? "APP-CONTROL" : "APP-SECURITY" }
    var localKind: String { self == .control ? InfoCenter.kindIgnition : InfoCenter.kindSafety }
}

struct InfoCenterView: View {
    let category: InfoCategory
    @EnvironmentObject var session: AppSession

    @State private var official: [OfficialMessage] = []
    @State private var local: [LocalMessage] = []
    @State private var total = 0
    @State private var loading = false
    @State private var message = ""
    @State private var trackUserId = ""

    private let api = ChanAPI.shared

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 10) {
                if !message.isEmpty {
                    Text(message).font(.system(size: 12)).foregroundColor(Brand.tertiary)
                        .frame(maxWidth: .infinity, alignment: .center).padding(.top, 6)
                }

                if !official.isEmpty {
                    HStack {
                        SectionTitle(title: "官方消息", trailing: "\(official.count) / \(total)")
                        Button("全部已读") { Task { await markAll() } }
                            .font(.system(size: 12.5, weight: .medium)).foregroundColor(Brand.red)
                    }
                    ForEach(official) { msg in
                        officialRow(msg)
                    }
                    if official.count < total {
                        Button { Task { await load(offset: official.count) } } label: {
                            Text("加载更多").font(.system(size: 13, weight: .medium)).foregroundColor(Brand.red)
                                .frame(maxWidth: .infinity).padding(.vertical, 12)
                        }
                    }
                }

                if !local.isEmpty {
                    SectionTitle(title: "本机记录")
                    ForEach(local) { m in
                        VStack(alignment: .leading, spacing: 4) {
                            HStack {
                                Text(m.title).font(.system(size: 14.5, weight: .semibold)).foregroundColor(Brand.text)
                                Spacer()
                                if !m.read { Circle().fill(Brand.red).frame(width: 7, height: 7) }
                            }
                            Text(m.detail).font(.system(size: 13)).foregroundColor(Brand.secondary)
                            Text(timeText(m.time)).font(.system(size: 11)).foregroundColor(Brand.tertiary)
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .card(radius: 14, padding: 12)
                    }
                }

                if official.isEmpty && local.isEmpty && !loading {
                    EmptyTip(text: "还没有官方消息。")
                }
                if loading { ProgressView().frame(maxWidth: .infinity).padding(.vertical, 12) }
            }
            .padding(.horizontal, 14)
            .padding(.bottom, 24)
        }
        .background(Brand.bg.ignoresSafeArea())
        .navigationTitle(category.title)
        .navigationBarTitleDisplayMode(.inline)
        .task { await load(offset: 0) }
    }

    private func officialRow(_ msg: OfficialMessage) -> some View {
        Button { Task { await markOne(msg) } } label: {
            VStack(alignment: .leading, spacing: 5) {
                HStack(alignment: .top) {
                    Text(msg.title.isEmpty ? msg.typeName : msg.title)
                        .font(.system(size: 14.5, weight: .semibold)).foregroundColor(Brand.text)
                    Spacer()
                    if !msg.read { Circle().fill(Brand.red).frame(width: 7, height: 7).padding(.top, 4) }
                }
                if !msg.content.isEmpty {
                    Text(msg.content).font(.system(size: 13)).foregroundColor(Brand.secondary).lineLimit(4)
                }
                Text(msg.createdAt).font(.system(size: 11)).foregroundColor(Brand.tertiary)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .card(radius: 14, padding: 12)
        }
        .buttonStyle(.plain)
    }

    private func load(offset: Int) async {
        loading = true
        message = ""
        if category == .security && trackUserId.isEmpty {
            trackUserId = SessionStore.officialUid.isEmpty ? await api.fetchOfficialUserId() : SessionStore.officialUid
        }
        if category == .control && trackUserId.isEmpty { trackUserId = SessionStore.vcsUid }
        let result = await api.fetchOfficialMessages(offset: offset, path: category.path, trackUserId: trackUserId)
        loading = false
        if result.items.isEmpty && offset == 0 {
            message = "官方消息拉取失败，下面显示本机检测记录。"
        }
        if offset == 0 { official = result.items } else { official.append(contentsOf: result.items) }
        total = result.total
        local = InfoCenter.messages().filter { $0.kind == category.localKind }
        if official.isEmpty && local.isEmpty { message = "还没有官方消息。" }
    }

    private func markOne(_ msg: OfficialMessage) async {
        guard !msg.read else { return }
        let ok = await api.markMessagesRead([msg], trackUserId: trackUserId)
        if ok, let i = official.firstIndex(where: { $0.id == msg.id }) {
            official[i].read = true
        }
    }

    private func markAll() async {
        let unread = official.filter { !$0.read }
        if !unread.isEmpty { _ = await api.markMessagesRead(unread, trackUserId: trackUserId) }
        official = official.map { var m = $0; m.read = true; return m }
        InfoCenter.markAllRead()
        local = InfoCenter.messages().filter { $0.kind == category.localKind }
    }

    private func timeText(_ ms: Int64) -> String {
        let d = Date(timeIntervalSince1970: Double(ms) / 1000)
        let f = DateFormatter(); f.dateFormat = "yyyy-MM-dd HH:mm"
        return f.string(from: d)
    }
}
