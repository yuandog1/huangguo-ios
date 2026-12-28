import SwiftUI

@main
struct HuangguoVideoApp: App {
    @StateObject private var store = AppStore()

    init() {
        HGAudio.configure()
    }

    var body: some Scene {
        WindowGroup {
            RootView(store: store)
        }
    }
}

struct RootView: View {
    @ObservedObject var store: AppStore

    var body: some View {
        ZStack(alignment: .bottom) {
            Group {
                switch store.screen {
                case .home:
                    HomeView(store: store)
                case .profile:
                    ProfileView(store: store)
                case .detail:
                    if let video = store.currentVideo {
                        DetailView(store: store, video: video, ep: store.currentEp)
                    } else {
                        HomeView(store: store)
                    }
                case .search:
                    SearchView(store: store)
                }
            }

            if store.screen == .home || store.screen == .profile {
                tabBar
                    .transition(.move(edge: .bottom).combined(with: .opacity))
            }
        }
        .overlay(alignment: .top) { toastView }
        .task { await store.loadAll() }
        .animation(.easeInOut(duration: 0.2), value: store.screen)
        .animation(.easeInOut(duration: 0.2), value: store.toast)
    }

    private var tabBar: some View {
        HStack(spacing: 0) {
            tabButton(title: "首页", icon: "house", activeIcon: "house.fill", active: store.screen == .home) {
                store.screen = .home
            }
            tabButton(title: "我的", icon: "person", activeIcon: "person.fill", active: store.screen == .profile) {
                store.screen = .profile
            }
        }
        .padding(.top, 7)
        .padding(.bottom, 3)
        .background(
            Color(.systemBackground)
                .ignoresSafeArea(edges: .bottom)
        )
        .overlay(alignment: .top) {
            Rectangle()
                .fill(Color(.separator))
                .frame(height: 0.5)
        }
    }

    private func tabButton(title: String, icon: String, activeIcon: String, active: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            VStack(spacing: 3) {
                Image(systemName: active ? activeIcon : icon)
                    .font(.system(size: 19, weight: .semibold))
                Text(title)
                    .font(.system(size: 10, weight: active ? .semibold : .regular))
            }
            .foregroundColor(active ? .pink : .secondary)
            .frame(maxWidth: .infinity)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    @ViewBuilder
    private var toastView: some View {
        if let toast = store.toast {
            Text(toast)
                .font(.system(size: 13, weight: .medium))
                .foregroundColor(.white)
                .padding(.horizontal, 16)
                .padding(.vertical, 9)
                .background(Color.black.opacity(0.82))
                .clipShape(Capsule())
                .shadow(color: Color.black.opacity(0.16), radius: 8, y: 3)
                .padding(.horizontal, 24)
                .padding(.top, 8)
                .transition(.move(edge: .top).combined(with: .opacity))
                .allowsHitTesting(false)
        }
    }
}
