import Foundation

final class AppStore: ObservableObject {
    enum Screen: Equatable {
        case home
        case profile
        case detail
        case search
    }

    @Published var screen: Screen = .home
    @Published var detailBackScreen: Screen = .home
    @Published var selectedCategory: String = "recommend"
    @Published var feeds: [String: [HGVideo]] = [:]
    @Published var currentVideo: HGVideo?
    @Published var currentEp: Int = 1
    @Published var isLoading: Bool = false
    @Published var toast: String?

    // 搜索状态
    @Published var searchQuery: String = ""
    @Published var searchResults: [HGVideo] = []
    @Published var searchPage: Int = 1
    @Published var searchHasMore: Bool = false
    @Published var searchLoading: Bool = false
    @Published var searchDidRun: Bool = false
    @Published var hotKeywords: [String] = []
    @Published var searchHistory: [String] = []

    private let historyKey = "hg_search_history_v1"

    var api: HGAPI { HGAPI.shared }

    init() {
        searchHistory = UserDefaults.standard.stringArray(forKey: historyKey) ?? []
    }

    @MainActor var categories: [HGCategory] {
        var list = api.catalog.categories
        if list.isEmpty {
            list = [
                HGCategory(key: "recommend", name: "推荐", id: 0),
                HGCategory(key: "ai-duanju", name: "短剧", id: 24),
                HGCategory(key: "ai-manju", name: "漫剧", id: 25),
                HGCategory(key: "popular", name: "最热", id: 101),
                HGCategory(key: "newest", name: "最近更新", id: 100),
                HGCategory(key: "rank", name: "排行榜", id: 99),
                HGCategory(key: "tag:都市", name: "都市", id: 200),
                HGCategory(key: "tag:重生", name: "重生", id: 201),
                HGCategory(key: "tag:穿越", name: "穿越", id: 202),
                HGCategory(key: "tag:逆袭", name: "逆袭", id: 203),
                HGCategory(key: "tag:甜宠", name: "甜宠", id: 204),
                HGCategory(key: "tag:霸总", name: "霸总", id: 205),
                HGCategory(key: "tag:悬疑", name: "悬疑", id: 206),
                HGCategory(key: "tag:大女主", name: "大女主", id: 207),
                HGCategory(key: "tag:修仙", name: "修仙", id: 208),
                HGCategory(key: "tag:校园", name: "校园", id: 209),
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

    @MainActor func openDetail(_ video: HGVideo, ep: Int = 1, from: Screen = .home) {
        detailBackScreen = from
        currentVideo = video
        currentEp = ep
        screen = .detail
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

    // MARK: - 搜索

    @MainActor func loadHotKeywords() async {
        if !hotKeywords.isEmpty { return }
        hotKeywords = await api.fetchHotKeywords()
    }

    @MainActor func runSearch(reset: Bool = true) async {
        let q = searchQuery.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !q.isEmpty else {
            searchResults = []
            searchDidRun = false
            searchHasMore = false
            searchLoading = false
            return
        }
        let page = reset ? 1 : searchPage + 1
        if reset {
            searchResults = []
            searchPage = 1
            searchHasMore = false
            searchDidRun = true
        }
        searchLoading = true
        let (items, hasMore) = await api.searchVideos(keyword: q, page: page)
        searchLoading = false
        guard searchQuery.trimmingCharacters(in: .whitespacesAndNewlines) == q else { return }
        if reset {
            searchResults = items
            addHistory(q)
        } else {
            let existing = Set(searchResults.map { $0.id })
            searchResults.append(contentsOf: items.filter { !existing.contains($0.id) })
        }
        searchPage = page
        searchHasMore = hasMore
    }

    @MainActor func loadMoreSearch() async {
        guard searchHasMore, !searchLoading else { return }
        await runSearch(reset: false)
    }

    @MainActor func addHistory(_ word: String) {
        let w = word.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !w.isEmpty else { return }
        var arr = searchHistory.filter { $0 != w }
        arr.insert(w, at: 0)
        if arr.count > 12 { arr = Array(arr.prefix(12)) }
        searchHistory = arr
        UserDefaults.standard.set(arr, forKey: historyKey)
    }

    @MainActor func clearHistory() {
        searchHistory = []
        UserDefaults.standard.removeObject(forKey: historyKey)
    }
}
