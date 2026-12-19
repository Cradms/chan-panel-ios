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
    }
}

struct MainTabs: View {
    @EnvironmentObject var session: AppSession
    @State private var tab = 0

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
    }
}
