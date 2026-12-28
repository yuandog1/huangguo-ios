import Foundation

final class AppStore: ObservableObject {
    enum Screen: Equatable {
        case home
        case detail
        case short
    }

    @Published var screen: Screen = .home
    @Published var selectedCategory: String = "recommend"
    @Published var feeds: [String: [HGVideo]] = [:]
    @Published var currentVideo: HGVideo?
    @Published var currentEp: Int = 1
    @Published var shortQueue: [HGVideo] = []
    @Published var shortIndex: Int = 0
    @Published var isLoading: Bool = false
    @Published var toast: String?

    var api: HGAPI { HGAPI.shared }

    @MainActor var categories: [HGCategory] {
        var list = api.catalog.categories
        if list.isEmpty {
            list = [
                HGCategory(key: "recommend", name: "推荐", id: 0),
                HGCategory(key: "ai-duanju", name: "短剧", id: 24),
                HGCategory(key: "ai-manju", name: "漫剧", id: 25),
                HGCategory(key: "ai-mogai", name: "AI魔改", id: 27),
                HGCategory(key: "ai-huanlian", name: "AI换脸", id: 26),
                HGCategory(key: "rank", name: "排行榜", id: 99),
                HGCategory(key: "newest", name: "最近更新", id: 100),
            ]
        }
        return list
    }

    @MainActor var currentFeed: [HGVideo] {
        if let cached = feeds[selectedCategory], !cached.isEmpty { return cached }
        return api.localVideos(for: selectedCategory)
    }

    @MainActor func loadAll() async {
        isLoading = true
        api.loadLocalCatalog()
        for c in categories {
            let local = api.localVideos(for: c.key)
            if !local.isEmpty { feeds[c.key] = local }
        }
        await loadFeed(selectedCategory)
        isLoading = false
    }

    @MainActor func loadFeed(_ key: String) async {
        selectedCategory = key
        let local = api.localVideos(for: key)
        if !local.isEmpty && feeds[key] == nil { feeds[key] = local }
        isLoading = true
        let fresh = await api.fetchFeed(category: key)
        if !fresh.isEmpty { feeds[key] = fresh }
        isLoading = false
    }

    @MainActor func refreshCurrent() async {
        await loadFeed(selectedCategory)
    }

    @MainActor func openDetail(_ video: HGVideo, ep: Int = 1) {
        currentVideo = video
        currentEp = ep
        screen = .detail
    }

    @MainActor func enterShortMode() {
        guard let video = currentVideo else { return }
        let pool = currentFeed
        var queue: [HGVideo] = [video]
        if let idx = pool.firstIndex(where: { $0.id == video.id }) {
            let rest = pool.dropFirst(idx + 1)
            for v in rest where v.id != video.id { queue.append(v) }
            for v in pool.prefix(idx) where v.id != video.id { queue.append(v) }
        } else {
            for v in pool where v.id != video.id { queue.append(v) }
        }
        shortQueue = Array(queue.prefix(40))
        shortIndex = 0
        screen = .short
    }

    @MainActor func moveShort(by delta: Int) {
        guard !shortQueue.isEmpty else { return }
        let next = (shortIndex + delta + shortQueue.count) % shortQueue.count
        shortIndex = next
        currentVideo = shortQueue[next]
        currentEp = 1
    }

    @MainActor func setEp(_ ep: Int) {
        currentEp = ep
    }

    @MainActor func showToast(_ text: String) {
        toast = text
        Task { @MainActor in
            try? await Task.sleep(nanoseconds: 1_800_000_000)
            if toast == text { toast = nil }
        }
    }
}
