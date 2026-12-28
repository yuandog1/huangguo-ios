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
        Group {
            switch store.screen {
            case .home:
                HomeView(store: store)
            case .detail:
                if let video = store.currentVideo {
                    DetailView(store: store, video: video, ep: store.currentEp)
                } else {
                    HomeView(store: store)
                }
            case .short:
                ShortVideoView(store: store)
            }
        }
        .task { await store.loadAll() }
        .animation(.easeInOut(duration: 0.2), value: store.screen)
    }
}
