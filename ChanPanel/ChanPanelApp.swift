import SwiftUI

@main
@MainActor
struct ChanPanelApp: App {
    @StateObject private var session = AppSession()

    var body: some Scene {
        WindowGroup {
            RootView()
                .environmentObject(session)
                .preferredColorScheme(colorScheme)
        }
    }

    private var colorScheme: ColorScheme? {
        switch session.themeMode {
        case 1: return .light
        case 2: return .dark
        default: return nil
        }
    }
}

struct RootView: View {
    @EnvironmentObject var session: AppSession

    var body: some View {
        Group {
            if session.loggedIn {
                MainTabs()
            } else {
                LoginView()
            }
        }
        .task { await session.bootstrap() }
        .onOpenURL { url in
            session.handleWidgetURL(url)
        }
    }
}

struct MainTabs: View {
    @EnvironmentObject var session: AppSession
    @State private var tab = 0
    @State private var didInit = false

    var body: some View {
        TabView(selection: $tab) {
            NavigationView { ControlView() }
                .navigationViewStyle(.stack)
                .tabItem { Label("控车", systemImage: "car.fill") }
                .tag(0)

            NavigationView { DashboardView() }
                .navigationViewStyle(.stack)
                .tabItem { Label("仪表盘", systemImage: "speedometer") }
                .tag(1)

            NavigationView { MineView() }
                .navigationViewStyle(.stack)
                .tabItem { Label("我的", systemImage: "person.crop.circle.fill") }
                .tag(2)
        }
        .tint(Brand.red)
        .onAppear {
            guard !didInit else { return }
            didInit = true
            switch SessionStore.defaultPage {
            case 0: tab = 1      // 仪表盘
            case 3: tab = 2      // 我的
            default: tab = 0     // 云端控车 / 蓝牙控车
            }
        }
    }
}
