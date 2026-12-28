import Foundation

final class HGAPI: ObservableObject {
    static let shared = HGAPI()

    private let customLinesKey = "hg_custom_lines_v2"
    private let preferredURLKey = "hg_preferred_line_url_v2"

    @Published var catalog: HGCatalog = .empty()
    @Published var activeLineIndex: Int = 0
    @Published var statusText: String = "正在连接"
    @Published var customLines: [HGLine] = []

    var defaultLines: [HGLine] {
        [
            HGLine(name: "线路 01 · 极速", url: "https://91e8b.ynnaguvm.cc"),
            HGLine(name: "线路 02 · CDN", url: "https://d2f1636icqru0f.cloudfront.net"),
            HGLine(name: "线路 03 · 备用", url: "https://228ae.ywvqegjre.cc"),
            HGLine(name: "官方网站", url: "https://huangguoai.com"),
        ]
    }

    private func loadCustomLines() -> [HGLine] {
        let raw = UserDefaults.standard.array(forKey: customLinesKey) as? [[String: String]] ?? []
        return raw.compactMap { d in
            guard let name = d["name"], let url = d["url"], Self.normalizeURL(url) != nil else { return nil }
            return HGLine(name: name, url: url)
        }
    }

    private func saveCustomLines() {
        UserDefaults.standard.set(customLines.map { ["name": $0.name, "url": $0.url] }, forKey: customLinesKey)
    }

    var hasCustomLines: Bool { !customLines.isEmpty }

    /// 当前生效线路的 Referer，下载分片与封面时一并携带。
    var activeReferer: String {
        let list = lines
        guard !list.isEmpty else { return "https://91e8b.ynnaguvm.cc/" }
        let idx = min(max(activeLineIndex, 0), list.count - 1)
        return list[idx].url + "/"
    }

    var lines: [HGLine] {
        let custom = customLines
        if !custom.isEmpty { return custom }
        if !catalog.lines.isEmpty { return catalog.lines }
        return defaultLines
    }

    private var preferredLineURL: String {
        get { UserDefaults.standard.string(forKey: preferredURLKey) ?? "" }
        set { UserDefaults.standard.set(newValue, forKey: preferredURLKey) }
    }

    private var session: URLSession = {
        let cfg = URLSessionConfiguration.ephemeral
        cfg.timeoutIntervalForRequest = 10
        cfg.timeoutIntervalForResource = 15
        cfg.httpAdditionalHeaders = [
            "User-Agent": "Mozilla/5.0 (iPhone; CPU iPhone OS 17_0 like Mac OS X) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/17.0 Mobile/15E148 Safari/604.1"
        ]
        return URLSession(configuration: cfg)
    }()

    private init() {
        loadLocalCatalog()
        customLines = loadCustomLines()
        if let idx = lines.firstIndex(where: { $0.url == preferredLineURL }) {
            activeLineIndex = idx
        } else {
            activeLineIndex = 0
            preferredLineURL = lines.first?.url ?? ""
        }
    }

    static func normalizeURL(_ raw: String) -> String? {
        var s = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        if s.isEmpty { return nil }
        if !s.hasPrefix("http://") && !s.hasPrefix("https://") { s = "https://" + s }
        guard let u = URL(string: s), let host = u.host, !host.isEmpty else { return nil }
        let scheme = u.scheme ?? "https"
        let port = u.port.map { ":\($0)" } ?? ""
        return "\(scheme)://\(host)\(port)"
    }

    func loadLocalCatalog() {
        guard let url = Bundle.main.url(forResource: "catalog", withExtension: "json"),
              let data = try? Data(contentsOf: url),
              let cat = try? JSONDecoder().decode(HGCatalog.self, from: data) else {
            statusText = "目录加载失败"
            return
        }
        catalog = cat
        statusText = "已加载 \(cat.videos.count) 部影片"
    }

    func localVideos(for category: String) -> [HGVideo] {
        guard let ids = catalog.feeds[category], !ids.isEmpty else {
            let fallback = catalog.feeds["recommend"] ?? []
            return fallback.compactMap { catalog.videos[$0] }
        }
        return ids.compactMap { catalog.videos[$0] }
    }

    func localVideo(id: String) -> HGVideo? { catalog.videos[id] }

    private func orderedLines() -> [HGLine] {
        let all = lines
        guard let picked = all.firstIndex(where: { $0.url == preferredLineURL }) else { return all }
        return [all[picked]] + all.enumerated().filter { $0.offset != picked }.map { $0.element }
    }

    @MainActor func selectLine(_ index: Int) {
        guard index >= 0 && index < lines.count else { return }
        preferredLineURL = lines[index].url
        activeLineIndex = index
    }

    @MainActor func addLine(name: String, url: String) -> Bool {
        guard let base = Self.normalizeURL(url) else { return false }
        var arr = customLines
        if arr.contains(where: { $0.url == base }) {
            selectLine(arr.firstIndex(where: { $0.url == base }) ?? 0)
            return true
        }
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        arr.append(HGLine(name: trimmed.isEmpty ? "自定义 \(arr.count + 1)" : trimmed, url: base))
        customLines = arr
        saveCustomLines()
        preferredLineURL = base
        activeLineIndex = lines.firstIndex(where: { $0.url == base }) ?? 0
        return true
    }

    @MainActor func removeLine(at index: Int) {
        guard index >= 0 && index < lines.count else { return }
        let removed = lines[index]
        var arr = customLines.filter { $0.url != removed.url }
        if arr.count == lines.count { return } // 内置线路不允许删除
        customLines = arr
        saveCustomLines()
        if arr.isEmpty {
            preferredLineURL = catalog.lines.first?.url ?? defaultLines.first?.url ?? ""
        } else if preferredLineURL == removed.url {
            preferredLineURL = arr[0].url
        }
        activeLineIndex = lines.firstIndex(where: { $0.url == preferredLineURL }) ?? 0
    }

    @MainActor func resetLines() {
        UserDefaults.standard.removeObject(forKey: customLinesKey)
        customLines = []
        preferredLineURL = ""
        activeLineIndex = 0
        statusText = "已恢复内置线路"
    }

    func testLine(_ line: HGLine) async -> String {
        guard let url = URL(string: line.url + "/api/feed/recommend") else { return "地址无效" }
        var req = URLRequest(url: url)
        req.setValue(line.url + "/", forHTTPHeaderField: "Referer")
        do {
            let (data, resp) = try await session.data(for: req)
            guard let http = resp as? HTTPURLResponse, (200..<300).contains(http.statusCode) else { return "连接失败" }
            guard let obj = try JSONSerialization.jsonObject(with: data) as? [String: Any],
                  let status = obj["status"] as? Int, status == 1,
                  let d = obj["data"] as? [String: Any],
                  let items = d["items"] as? [[String: Any]] else { return "接口异常" }
            return "可用 · \(items.count) 条推荐"
        } catch {
            return "不可达"
        }
    }

    @MainActor func syncFromHomePage() async -> Int {
        guard let url = URL(string: "https://huangguoai.com/go-home/") else { return 0 }
        let html: String
        do {
            let (data, _) = try await session.data(from: url)
            html = String(data: data, encoding: .utf8) ?? String(decoding: data, as: UTF8.self)
        } catch {
            return 0
        }
        let pattern = #"https?://[A-Za-z0-9._-]+(?::\d+)?"#
        guard let regex = try? NSRegularExpression(pattern: pattern) else { return 0 }
        let ns = html as NSString
        let matches = regex.matches(in: html, range: NSRange(location: 0, length: ns.length))
        let blocked = ["huangguoai.com", "schema.org", "w3.org", "pic.bnghgs.cn", "bnghgs.cn",
                       "bustvg.cn", "google.com", "baidu.com", "apple.com", "github.com"]
        var found: [HGLine] = []
        for m in matches {
            let raw = ns.substring(with: m.range)
            guard let base = Self.normalizeURL(raw) else { continue }
            let host = (URL(string: base)?.host ?? "").lowercased()
            if blocked.contains(where: { host == $0 || host.hasSuffix("." + $0) }) { continue }
            if found.contains(where: { $0.url == base }) { continue }
            found.append(HGLine(name: "同步线路 \(found.count + 1)", url: base))
        }
        guard !found.isEmpty else { return 0 }
        customLines = Array(found.prefix(10))
        saveCustomLines()
        preferredLineURL = customLines[0].url
        activeLineIndex = 0
        return customLines.count
    }

    @MainActor private func requestJSON(method: String = "GET", path: String, body: [String: Any]? = nil) async -> ([String: Any]?, Int) {
        let ordered = orderedLines()
        for line in ordered {
            guard let url = URL(string: line.url + path) else { continue }
            var req = URLRequest(url: url)
            req.httpMethod = method
            req.setValue("application/json, text/plain, */*", forHTTPHeaderField: "Accept")
            req.setValue(line.url + "/", forHTTPHeaderField: "Referer")
            req.setValue(line.url, forHTTPHeaderField: "Origin")
            if let body = body {
                req.httpBody = try? JSONSerialization.data(withJSONObject: body)
                req.setValue("application/json", forHTTPHeaderField: "Content-Type")
            }
            do {
                let (data, response) = try await session.data(for: req)
                guard let http = response as? HTTPURLResponse, (200..<300).contains(http.statusCode) else { continue }
                guard let obj = try JSONSerialization.jsonObject(with: data) as? [String: Any],
                      let status = obj["status"] as? Int, status == 1 else { continue }
                let globalIndex = lines.firstIndex(where: { $0.url == line.url }) ?? 0
                if line.url != preferredLineURL {
                    preferredLineURL = line.url
                    activeLineIndex = globalIndex
                }
                return (obj, globalIndex)
            } catch {
                continue
            }
        }
        return (nil, activeLineIndex)
    }

    @MainActor func fetchFeed(category: String, page: Int = 1) async -> [HGVideo] {
        let path: String
        if category.hasPrefix("tag:") {
            let tag = String(category.dropFirst(4))
            let encoded = tag.addingPercentEncoding(withAllowedCharacters: .alphanumerics) ?? tag
            path = "/api/videos/tag/\(encoded)"
        } else {
            switch category {
            case "recommend":
                path = "/api/feed/recommend"
            case "rank":
                path = "/api/ranks/hot"
            case "newest":
                path = "/api/videos/sort/new"
            case "popular":
                path = "/api/videos/sort/popular"
            case "watchings":
                path = "/api/videos/sort/watchings"
            default:
                path = "/api/videos/category/\(category)"
            }
        }

        let (obj, _) = await requestJSON(path: path)
        var result: [HGVideo] = []
        if let data = obj?["data"] as? [String: Any], let items = data["items"] as? [[String: Any]] {
            if category == "rank" {
                for x in items {
                    let vid = HGAny.str(x["video_id"])
                    guard !vid.isEmpty else { continue }
                    if let local = localVideo(id: vid) {
                        result.append(local)
                    } else {
                        result.append(HGVideo(
                            id: vid,
                            title: HGAny.str(x["title"]),
                            cover: HGAny.str(x["cover"]),
                            tags: x["tags"] as? [String] ?? [],
                            episodeCount: max(HGAny.int(x["episode_count"]), 1),
                            hot: HGAny.int(x["metric_value"]),
                            score: HGAny.double(x["score"]),
                            isFinished: (x["is_finished"] as? Bool) ?? false,
                            category: "rank"
                        ))
                    }
                }
            } else {
                for x in items {
                    let v = HGVideo.fromAPI(x, category: category)
                    if !v.id.isEmpty { result.append(v) }
                }
            }
        }
        if result.isEmpty {
            result = localVideos(for: category)
        }
        if !result.isEmpty {
            let idx = min(activeLineIndex, max(lines.count - 1, 0))
            let name = lines.isEmpty ? "" : lines[idx].name
            statusText = "在线 · \(name)"
        } else {
            statusText = "离线目录"
        }
        return result
    }

    @MainActor func searchVideos(keyword: String, page: Int) async -> (items: [HGVideo], hasMore: Bool) {
        let trimmed = keyword.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return ([], false) }
        let encoded = trimmed.addingPercentEncoding(withAllowedCharacters: .alphanumerics) ?? trimmed
        let (obj, _) = await requestJSON(path: "/api/search?q=\(encoded)&page=\(page)")
        if let data = obj?["data"] as? [String: Any] {
            let raw = data["items"] as? [[String: Any]] ?? []
            var result: [HGVideo] = []
            for x in raw {
                let v = HGVideo.fromAPI(x, category: "search")
                if !v.id.isEmpty { result.append(v) }
            }
            var hasMore = false
            if let pg = data["pagination"] as? [String: Any] {
                let cur = HGAny.int(pg["page"])
                let pages = HGAny.int(pg["pages"])
                hasMore = cur < pages
            } else {
                hasMore = raw.count >= 20
            }
            if !result.isEmpty || page > 1 {
                return (result, hasMore)
            }
        }
        if page > 1 { return ([], false) }
        // 离线兜底：按标题、标签、作者、简介本地过滤
        let lower = trimmed.lowercased()
        let local = catalog.videos.values.filter { v in
            v.title.lowercased().contains(lower)
                || v.author.lowercased().contains(lower)
                || v.description.lowercased().contains(lower)
                || v.tags.contains(where: { $0.lowercased().contains(lower) })
        }.sorted { $0.hot > $1.hot }
        return (Array(local.prefix(40)), false)
    }

    @MainActor func fetchHotKeywords() async -> [String] {
        var words: [String] = []
        let (obj, _) = await requestJSON(path: "/api/search/hot")
        if let data = obj?["data"] as? [String: Any], let items = data["items"] as? [[String: Any]] {
            for it in items {
                let w = HGAny.str(it["word"])
                if !w.isEmpty { words.append(w) }
            }
        }
        return Array(words.prefix(12))
    }

    @MainActor func fetchDetail(id: String) async -> HGVideo? {
        let (obj, _) = await requestJSON(path: "/api/videos/\(id)")
        if let data = obj?["data"] as? [String: Any] {
            return HGVideo.fromAPI(data, category: localVideo(id: id)?.category ?? "recommend")
        }
        return localVideo(id: id)
    }

    @MainActor func fetchPlayback(id: String, ep: Int) async -> String? {
        let (obj, _) = await requestJSON(method: "POST", path: "/api/videos/\(id)/episodes/\(ep)/playback", body: [:])
        if let data = obj?["data"] as? [String: Any],
           let streams = data["streams"] as? [String: Any] {
            if let main = streams["main"] as? String, !main.isEmpty { return main }
            if let preview = streams["preview"] as? String, !preview.isEmpty { return preview }
            if let hevc = streams["hevc"] as? String, !hevc.isEmpty { return hevc }
        }
        if ep == 1, let snap = localVideo(id: id)?.snapshotStream, !snap.isEmpty {
            return snap
        }
        return nil
    }
}
