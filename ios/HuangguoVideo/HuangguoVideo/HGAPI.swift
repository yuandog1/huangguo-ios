import Foundation

final class HGAPI: ObservableObject {
    static let shared = HGAPI()

    @Published var catalog: HGCatalog = .empty()
    @Published var activeLineIndex: Int = 0
    @Published var statusText: String = "正在连接"

    var lines: [HGLine] {
        if !catalog.lines.isEmpty { return catalog.lines }
        return [
            HGLine(name: "线路 01 · 极速", url: "https://91e8b.ynnaguvm.cc"),
            HGLine(name: "线路 02 · CDN", url: "https://d2f1636icqru0f.cloudfront.net"),
            HGLine(name: "线路 03 · 备用", url: "https://228ae.ywvqegjre.cc"),
            HGLine(name: "官方网站", url: "https://huangguoai.com"),
        ]
    }

    private var preferredLine: Int {
        get { UserDefaults.standard.integer(forKey: "hg_line_index") }
        set { UserDefaults.standard.set(newValue, forKey: "hg_line_index") }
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
        activeLineIndex = preferredLine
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
        guard preferredLine < all.count else { return all }
        return [all[preferredLine]] + all.enumerated().filter { $0.offset != preferredLine }.map { $0.element }
    }

    @MainActor func selectLine(_ index: Int) {
        preferredLine = index
        activeLineIndex = index
    }

    @MainActor private func requestJSON(method: String = "GET", path: String, body: [String: Any]? = nil) async -> ([String: Any]?, Int) {
        let ordered = orderedLines()
        for (idx, line) in ordered.enumerated() {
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
                let globalIndex = lines.firstIndex(where: { $0.url == line.url }) ?? idx
                if globalIndex != preferredLine {
                    preferredLine = globalIndex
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
        switch category {
        case "recommend":
            path = "/api/feed/recommend"
        case "rank":
            path = "/api/ranks/hot"
        case "newest":
            path = "/api/videos/sort/new"
        default:
            path = "/api/videos/category/\(category)"
        }

        let (obj, _) = await requestJSON(path: path)
        var result: [HGVideo] = []
        if let data = obj?["data"] as? [String: Any], let items = data["items"] as? [[String: Any]] {
            if category == "rank" {
                for x in items {
                    let vid = HGAny.str(x["video_id"])
                    if let local = localVideo(id: vid) {
                        result.append(local)
                    } else {
                        result.append(HGVideo.fromAPI(x, category: category))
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
            statusText = "在线 · \(lines[activeLineIndex].name)"
        } else {
            statusText = "离线目录"
        }
        return result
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
