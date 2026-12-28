import Foundation

struct HGLine: Codable, Identifiable {
    let name: String
    let url: String
    var id: String { url }
}

struct HGCategory: Codable, Identifiable {
    let key: String
    let name: String
    let id: Int
}

struct HGEpisode: Codable, Identifiable {
    let ep: Int
    let title: String
    let duration: Int
    let status: Int
    var id: Int { ep }
}

struct HGVideo: Codable, Identifiable {
    let id: String
    let title: String
    var cover: String
    var description: String
    var tags: [String]
    var author: String
    var duration: Int
    var episodeCount: Int
    var hot: Int
    var likeCount: Int
    var collectCount: Int
    var commentCount: Int
    var score: Double
    var isFinished: Bool
    var createdAt: String
    var category: String
    var episodes: [HGEpisode]
    var snapshotStream: String?

    init(id: String, title: String, cover: String = "", description: String = "", tags: [String] = [],
         author: String = "", duration: Int = 0, episodeCount: Int = 1, hot: Int = 0,
         likeCount: Int = 0, collectCount: Int = 0, commentCount: Int = 0, score: Double = 0,
         isFinished: Bool = false, createdAt: String = "", category: String = "recommend",
         episodes: [HGEpisode] = [], snapshotStream: String? = nil) {
        self.id = id
        self.title = title
        self.cover = cover
        self.description = description
        self.tags = tags
        self.author = author
        self.duration = duration
        self.episodeCount = episodeCount
        self.hot = hot
        self.likeCount = likeCount
        self.collectCount = collectCount
        self.commentCount = commentCount
        self.score = score
        self.isFinished = isFinished
        self.createdAt = createdAt
        self.category = category
        self.episodes = episodes
        self.snapshotStream = snapshotStream
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = c.hgString("id")
        title = c.hgString("title")
        cover = c.hgString("cover")
        description = c.hgString("description")
        tags = c.hgStrings("tags")
        author = c.hgString("author")
        duration = c.hgInt("duration")
        episodeCount = c.hgInt("episodeCount")
        hot = c.hgInt("hot")
        likeCount = c.hgInt("likeCount")
        collectCount = c.hgInt("collectCount")
        commentCount = c.hgInt("commentCount")
        score = c.hgDouble("score")
        isFinished = c.hgBool("isFinished")
        createdAt = c.hgString("createdAt")
        category = c.hgString("category")
        episodes = (try? c.decodeIfPresent([HGEpisode].self, forKey: .episodes)) ?? []
        snapshotStream = try? c.decodeIfPresent(String.self, forKey: .snapshotStream)
    }

    var coverURL: URL? {
        guard !cover.isEmpty else { return nil }
        var s = cover.trimmingCharacters(in: .whitespacesAndNewlines)
        if s.hasPrefix("//") {
            s = "https:" + s
        } else if !s.hasPrefix("http") {
            s = "https://pic.bnghgs.cn" + (s.hasPrefix("/") ? s : "/" + s)
        }
        if s.hasPrefix("http://") { s = "https://" + String(s.dropFirst(7)) }
        if let q = s.firstIndex(of: "?") { s = String(s[..<q]) }
        return URL(string: s)
    }

    var hotText: String {
        if hot >= 10000 { return String(format: "%.1f万", Double(hot) / 10000.0) }
        return "\(hot)"
    }

    var durationText: String {
        let m = duration / 60
        let s = duration % 60
        return String(format: "%02d:%02d", m, s)
    }

    static func fromAPI(_ d: [String: Any], category: String) -> HGVideo {
        let id = HGAny.str(d["id"])
        let title = HGAny.str(d["title"])
        let cover = HGAny.str(d["cover"])
        let desc = HGAny.str(d["description"])
        let tags = d["tags"] as? [String] ?? []
        var author = ""
        if let a = d["author"] as? [String: Any] {
            author = HGAny.str(a["name"])
        } else {
            author = HGAny.str(d["author"])
        }
        let counts = d["counts"] as? [String: Any] ?? [:]
        let eps = (d["episodes"] as? [[String: Any]])?.compactMap { e -> HGEpisode? in
            let ep = HGAny.int(e["ep_num"])
            guard ep > 0 else { return nil }
            return HGEpisode(ep: ep, title: HGAny.str(e["title"]),
                             duration: HGAny.int(e["duration"]), status: HGAny.int(e["status"]))
        } ?? []
        let epCount = max(HGAny.int(d["episode_count"]), HGAny.int(d["total_episodes"]), eps.count, 1)
        return HGVideo(
            id: id, title: title, cover: cover, description: desc, tags: tags, author: author,
            duration: HGAny.int(d["duration"]), episodeCount: epCount,
            hot: HGAny.int(d["hot"]),
            likeCount: HGAny.int(counts["like"]) > 0 ? HGAny.int(counts["like"]) : HGAny.int(d["like_count"]),
            collectCount: HGAny.int(counts["collect"]) > 0 ? HGAny.int(counts["collect"]) : HGAny.int(d["collect_count"]),
            commentCount: HGAny.int(counts["comment"]) > 0 ? HGAny.int(counts["comment"]) : HGAny.int(d["comment_count"]),
            score: HGAny.double(d["score"]),
            isFinished: (d["is_finished"] as? Bool) ?? (d["is_finished"] as? Int == 1),
            createdAt: HGAny.str(d["created_at"]),
            category: category,
            episodes: eps
        )
    }
}

struct HGCatalog: Codable {
    let source: String
    let crawledAt: String
    let lines: [HGLine]
    let categories: [HGCategory]
    let feeds: [String: [String]]
    let videos: [String: HGVideo]

    static func empty() -> HGCatalog {
        HGCatalog(source: "", crawledAt: "", lines: [], categories: [], feeds: [:], videos: [:])
    }
}

enum HGAny {
    static func str(_ v: Any?) -> String {
        if let s = v as? String { return s }
        if let i = v as? Int { return String(i) }
        if let d = v as? Double { return String(Int(d)) }
        return ""
    }
    static func int(_ v: Any?) -> Int {
        if let i = v as? Int { return i }
        if let s = v as? String { return Int(s) ?? 0 }
        if let d = v as? Double { return Int(d) }
        return 0
    }
    static func double(_ v: Any?) -> Double {
        if let d = v as? Double { return d }
        if let i = v as? Int { return Double(i) }
        if let s = v as? String { return Double(s) ?? 0 }
        return 0
    }
}

extension KeyedDecodingContainer {
    func hgString(_ name: String) -> String {
        let key = Key(stringValue: name)!
        if let s = try? decodeIfPresent(String.self, forKey: key) { return s }
        if let i = try? decodeIfPresent(Int.self, forKey: key) { return String(i) }
        return ""
    }
    func hgInt(_ name: String) -> Int {
        let key = Key(stringValue: name)!
        if let i = try? decodeIfPresent(Int.self, forKey: key) { return i }
        if let s = try? decodeIfPresent(String.self, forKey: key) { return Int(s) ?? 0 }
        return 0
    }
    func hgDouble(_ name: String) -> Double {
        let key = Key(stringValue: name)!
        if let d = try? decodeIfPresent(Double.self, forKey: key) { return d }
        if let i = try? decodeIfPresent(Int.self, forKey: key) { return Double(i) }
        return 0
    }
    func hgBool(_ name: String) -> Bool {
        let key = Key(stringValue: name)!
        if let b = try? decodeIfPresent(Bool.self, forKey: key) { return b }
        if let i = try? decodeIfPresent(Int.self, forKey: key) { return i == 1 }
        return false
    }
    func hgStrings(_ name: String) -> [String] {
        let key = Key(stringValue: name)!
        return (try? decodeIfPresent([String].self, forKey: key)) ?? []
    }
}
