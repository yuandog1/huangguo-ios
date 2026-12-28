import Foundation
import AVFoundation
import CommonCrypto

// MARK: - 错误与格式化

enum HGCacheError: LocalizedError {
    case message(String)

    var errorDescription: String? {
        switch self {
        case .message(let m): return m
        }
    }
}

enum HGFormat {
    static func bytes(_ value: Int64) -> String {
        let v = Double(max(0, value))
        if v >= 1_073_741_824 { return String(format: "%.2f GB", v / 1_073_741_824.0) }
        if v >= 1_048_576 { return String(format: "%.1f MB", v / 1_048_576.0) }
        if v >= 1024 { return String(format: "%.0f KB", v / 1024.0) }
        return "\(Int64(v)) B"
    }
}

// MARK: - 任务模型

enum HGDownloadStatus: String, Codable, Hashable {
    case queued
    case downloading
    case paused
    case completed
    case failed
}

struct HGDownloadTask: Codable, Identifiable {
    let id: String
    let videoID: String
    var ep: Int
    var title: String
    var episodeTitle: String
    var totalEpisodes: Int
    var video: HGVideo
    var status: HGDownloadStatus
    var progress: Double
    var bytesDownloaded: Int64
    var totalBytes: Int64
    var completedSegments: Int
    var totalSegments: Int
    var stage: String
    var errorMessage: String?
    var coverFile: String?
    var createdAt: Date
    var updatedAt: Date

    init(video: HGVideo, ep: Int) {
        self.id = Self.makeID(videoID: video.id, ep: ep)
        self.videoID = video.id
        self.ep = ep
        self.title = video.title
        let rawTitle = video.episodes.first(where: { $0.ep == ep })?.title ?? ""
        self.episodeTitle = rawTitle.isEmpty ? "第\(ep)集" : rawTitle
        self.totalEpisodes = max(video.episodeCount, 1)
        self.video = video
        self.status = .queued
        self.progress = 0
        self.bytesDownloaded = 0
        self.totalBytes = 0
        self.completedSegments = 0
        self.totalSegments = 0
        self.stage = "等待缓存"
        self.errorMessage = nil
        self.coverFile = nil
        self.createdAt = Date()
        self.updatedAt = Date()
    }

    static func makeID(videoID: String, ep: Int) -> String {
        let allowed = CharacterSet.alphanumerics.union(CharacterSet(charactersIn: "-_"))
        let parts = videoID.components(separatedBy: allowed.inverted).filter { !$0.isEmpty }
        let safe = parts.isEmpty ? "video" : parts.joined(separator: "_")
        return safe + "_ep\(ep)"
    }

    var episodeLabel: String { "第\(ep)集" }

    var percentText: String {
        "\(Int((min(max(progress, 0), 1) * 100).rounded()))%"
    }
}

// MARK: - 本地路径

enum HGDownloadPaths {
    static let root: URL = {
        let fm = FileManager.default
        let base = fm.urls(for: .applicationSupportDirectory, in: .userDomainMask).first ?? fm.temporaryDirectory
        var dir = base.appendingPathComponent("HGDownloads", isDirectory: true)
        try? fm.createDirectory(at: dir, withIntermediateDirectories: true)
        var values = URLResourceValues()
        values.isExcludedFromBackup = true
        try? dir.setResourceValues(values)
        return dir
    }()

    static var tasksFile: URL { root.appendingPathComponent("tasks.json") }

    static func taskDirectory(_ taskID: String) -> URL {
        root.appendingPathComponent(taskID, isDirectory: true)
    }

    static func file(taskID: String, name: String) -> URL {
        taskDirectory(taskID).appendingPathComponent(name)
    }

    static func segmentName(_ index: Int) -> String {
        String(format: "seg_%05d.ts", index)
    }

    static func fileSize(_ url: URL) -> Int64 {
        guard let attrs = try? FileManager.default.attributesOfItem(atPath: url.path),
              let number = attrs[.size] as? NSNumber else { return 0 }
        return number.int64Value
    }
}

// MARK: - HLS 解析与下载

struct HLSSegment: Sendable {
    let url: URL
    let duration: Double
    let sequence: Int
    let keyURLString: String?
    let iv: Data
}

struct HLSPlan: Sendable {
    let segments: [HLSSegment]
    let keys: [String: Data]
    let targetDuration: Int
}

enum HLSHelper {
    static let userAgent = "Mozilla/5.0 (iPhone; CPU iPhone OS 17_0 like Mac OS X) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/17.0 Mobile/15E148 Safari/604.1"

    static let session: URLSession = {
        let cfg = URLSessionConfiguration.ephemeral
        cfg.timeoutIntervalForRequest = 30
        cfg.timeoutIntervalForResource = 180
        cfg.httpMaximumConnectionsPerHost = 6
        cfg.requestCachePolicy = .reloadIgnoringLocalCacheData
        return URLSession(configuration: cfg)
    }()

    static func fetchData(_ url: URL, referer: String) async throws -> Data {
        var req = URLRequest(url: url)
        req.setValue(userAgent, forHTTPHeaderField: "User-Agent")
        req.setValue(referer, forHTTPHeaderField: "Referer")
        req.setValue("*/*", forHTTPHeaderField: "Accept")
        let (data, response) = try await session.data(for: req)
        guard let http = response as? HTTPURLResponse else {
            throw HGCacheError.message("网络响应异常")
        }
        guard (200..<300).contains(http.statusCode) else {
            throw HGCacheError.message("服务器返回 HTTP \(http.statusCode)")
        }
        guard !data.isEmpty else {
            throw HGCacheError.message("服务器返回空内容")
        }
        return data
    }

    static func fetchText(_ url: URL, referer: String) async throws -> String {
        let data = try await fetchData(url, referer: referer)
        return String(data: data, encoding: .utf8) ?? String(decoding: data, as: UTF8.self)
    }

    static func preparePlan(streamURLString: String, referer: String) async throws -> HLSPlan {
        guard let streamURL = URL(string: streamURLString) else {
            throw HGCacheError.message("播放地址无效")
        }
        var url = streamURL
        var text = try await fetchText(url, referer: referer)
        var depth = 0
        while text.contains("#EXT-X-STREAM-INF") {
            guard depth < 3, let variant = pickVariant(text, baseURL: url) else {
                throw HGCacheError.message("无法解析播放列表")
            }
            url = variant
            text = try await fetchText(url, referer: referer)
            depth += 1
        }
        return try await parseMediaPlaylist(text, baseURL: url, referer: referer)
    }

    static func pickVariant(_ text: String, baseURL: URL) -> URL? {
        let lines = text.components(separatedBy: .newlines).map { $0.trimmingCharacters(in: .whitespaces) }
        var best: (bandwidth: Int, url: URL)?
        var i = 0
        while i < lines.count {
            let line = lines[i]
            if line.hasPrefix("#EXT-X-STREAM-INF:") {
                let attrs = attributes(String(line.dropFirst("#EXT-X-STREAM-INF:".count)))
                let bandwidth = Int(attrs["BANDWIDTH"] ?? "") ?? 0
                var j = i + 1
                while j < lines.count && (lines[j].isEmpty || lines[j].hasPrefix("#")) { j += 1 }
                if j < lines.count, let u = URL(string: lines[j], relativeTo: baseURL)?.absoluteURL {
                    if best == nil || bandwidth > best!.bandwidth {
                        best = (bandwidth, u)
                    }
                    i = j
                }
            }
            i += 1
        }
        if let best = best { return best.url }
        for line in lines where !line.isEmpty && !line.hasPrefix("#") {
            if let u = URL(string: line, relativeTo: baseURL)?.absoluteURL { return u }
        }
        return nil
    }

    static func parseMediaPlaylist(_ text: String, baseURL: URL, referer: String) async throws -> HLSPlan {
        let rawLines = text.components(separatedBy: .newlines)
        var segments: [HLSSegment] = []
        var keyURLs: [String] = []
        var mediaSequence = 0
        var currentKeyURLString: String?
        var currentIV: Data?
        var pendingDuration: Double?
        var targetDuration = 1
        var hasMap = false

        for raw in rawLines {
            let line = raw.trimmingCharacters(in: .whitespacesAndNewlines)
            if line.isEmpty { continue }
            if line.hasPrefix("#EXT-X-MEDIA-SEQUENCE:") {
                let value = String(line.dropFirst("#EXT-X-MEDIA-SEQUENCE:".count)).trimmingCharacters(in: .whitespaces)
                mediaSequence = Int(value) ?? 0
            } else if line.hasPrefix("#EXT-X-TARGETDURATION:") {
                let value = String(line.dropFirst("#EXT-X-TARGETDURATION:".count)).trimmingCharacters(in: .whitespaces)
                targetDuration = max(1, Int(Double(value) ?? 1))
            } else if line.hasPrefix("#EXT-X-MAP:") {
                hasMap = true
            } else if line.hasPrefix("#EXT-X-KEY:") {
                let attrs = attributes(String(line.dropFirst("#EXT-X-KEY:".count)))
                let method = (attrs["METHOD"] ?? "NONE").uppercased()
                if method == "NONE" {
                    currentKeyURLString = nil
                    currentIV = nil
                } else if method == "AES-128" {
                    guard let uri = attrs["URI"], let resolved = URL(string: uri, relativeTo: baseURL)?.absoluteURL else {
                        throw HGCacheError.message("加密信息无效，无法缓存")
                    }
                    currentKeyURLString = resolved.absoluteString
                    if !keyURLs.contains(resolved.absoluteString) { keyURLs.append(resolved.absoluteString) }
                    if let ivString = attrs["IV"] {
                        currentIV = parseIV(ivString)
                    } else {
                        currentIV = nil
                    }
                } else {
                    throw HGCacheError.message("暂不支持该加密格式（\(method)）")
                }
            } else if line.hasPrefix("#EXTINF:") {
                let body = String(line.dropFirst("#EXTINF:".count))
                let first = body.split(separator: ",", maxSplits: 1, omittingEmptySubsequences: false).first.map(String.init) ?? ""
                pendingDuration = Double(first.trimmingCharacters(in: .whitespaces)) ?? 0
            } else if line.hasPrefix("#") {
                continue
            } else if let duration = pendingDuration {
                guard let segURL = URL(string: line, relativeTo: baseURL)?.absoluteURL else {
                    throw HGCacheError.message("分片地址无效")
                }
                let seq = mediaSequence + segments.count
                segments.append(HLSSegment(
                    url: segURL,
                    duration: max(0.001, duration),
                    sequence: seq,
                    keyURLString: currentKeyURLString,
                    iv: currentIV ?? sequenceIV(seq)
                ))
                pendingDuration = nil
            }
        }

        if hasMap { throw HGCacheError.message("暂不支持 fMP4 格式的缓存") }
        guard !segments.isEmpty else { throw HGCacheError.message("播放列表为空，无法缓存") }

        var keys: [String: Data] = [:]
        for keyString in keyURLs {
            guard let keyURL = URL(string: keyString) else {
                throw HGCacheError.message("解密密钥地址无效")
            }
            let key = try await fetchData(keyURL, referer: referer)
            guard key.count == 16 else { throw HGCacheError.message("解密密钥无效，无法缓存") }
            keys[keyString] = key
        }

        let maxDuration = segments.map { $0.duration }.max() ?? 1
        let target = max(targetDuration, max(1, Int(ceil(maxDuration))))
        return HLSPlan(segments: segments, keys: keys, targetDuration: target)
    }

    static func attributes(_ raw: String) -> [String: String] {
        var parts: [String] = []
        var current = ""
        var inQuotes = false
        for ch in raw {
            if ch == "\"" {
                inQuotes.toggle()
                current.append(ch)
            } else if ch == "," && !inQuotes {
                parts.append(current)
                current = ""
            } else {
                current.append(ch)
            }
        }
        if !current.isEmpty { parts.append(current) }
        var result: [String: String] = [:]
        for part in parts {
            guard let eq = part.firstIndex(of: "=") else { continue }
            let key = String(part[..<eq]).trimmingCharacters(in: .whitespaces).uppercased()
            var value = String(part[part.index(after: eq)...]).trimmingCharacters(in: .whitespaces)
            if value.hasPrefix("\""), value.hasSuffix("\""), value.count >= 2 {
                value = String(value.dropFirst().dropLast())
            }
            if !key.isEmpty { result[key] = value }
        }
        return result
    }

    static func parseIV(_ raw: String) -> Data? {
        var hex = raw.lowercased()
        if hex.hasPrefix("0x") { hex = String(hex.dropFirst(2)) }
        guard hex.count <= 32, !hex.isEmpty else { return nil }
        if hex.count < 32 { hex = String(repeating: "0", count: 32 - hex.count) + hex }
        var data = Data(capacity: 16)
        var index = hex.startIndex
        while index < hex.endIndex {
            let next = hex.index(index, offsetBy: 2)
            guard let byte = UInt8(hex[index..<next], radix: 16) else { return nil }
            data.append(byte)
            index = next
        }
        return data
    }

    static func sequenceIV(_ sequence: Int) -> Data {
        var data = Data(repeating: 0, count: 16)
        let value = UInt64(max(0, sequence))
        for i in 0..<8 {
            let shift = UInt64((7 - i) * 8)
            data[8 + i] = UInt8((value >> shift) & 0xff)
        }
        return data
    }

    static func decryptAES128(_ data: Data, key: Data, iv: Data) -> Data? {
        guard key.count == kCCKeySizeAES128, iv.count == kCCBlockSizeAES128, !data.isEmpty else { return nil }
        let keyBytes = [UInt8](key)
        let ivBytes = [UInt8](iv)
        let input = [UInt8](data)
        let outCapacity = input.count + kCCBlockSizeAES128
        var out = [UInt8](repeating: 0, count: outCapacity)
        var outMoved = 0
        let status = CCCrypt(
            CCOperation(kCCDecrypt),
            CCAlgorithm(kCCAlgorithmAES),
            CCOptions(kCCOptionPKCS7Padding),
            keyBytes,
            kCCKeySizeAES128,
            ivBytes,
            input,
            input.count,
            &out,
            outCapacity,
            &outMoved
        )
        guard status == kCCSuccess, outMoved > 0 else { return nil }
        return Data(out.prefix(outMoved))
    }

    static func downloadAndStore(segment: HLSSegment, index: Int, plan: HLSPlan, destination: URL, referer: String) async throws -> (Int, Int64) {
        try Task.checkCancellation()
        let raw: Data
        do {
            raw = try await fetchData(segment.url, referer: referer)
        } catch {
            if Task.isCancelled || (error as? URLError)?.code == .cancelled {
                throw CancellationError()
            }
            throw HGCacheError.message("第 \(index + 1) 段下载失败：\(describe(error))")
        }
        try Task.checkCancellation()

        let key: Data?
        if let keyString = segment.keyURLString {
            guard let found = plan.keys[keyString] else {
                throw HGCacheError.message("缺少解密密钥，请重试")
            }
            key = found
        } else {
            key = nil
        }

        let plain: Data
        if let key = key {
            guard let decrypted = decryptAES128(raw, key: key, iv: segment.iv) else {
                throw HGCacheError.message("第 \(index + 1) 段解密失败，请重试")
            }
            plain = decrypted
        } else {
            plain = raw
        }
        guard plain.first == 0x47 else {
            throw HGCacheError.message("第 \(index + 1) 段数据校验失败，请重试")
        }
        try Task.checkCancellation()
        do {
            try plain.write(to: destination, options: .atomic)
        } catch {
            throw HGCacheError.message("第 \(index + 1) 段写入失败，请检查存储空间")
        }
        return (index, Int64(plain.count))
    }

    static func cacheCover(coverURLString: String, taskID: String, referer: String) async throws -> String {
        guard let url = URL(string: coverURLString) else {
            throw HGCacheError.message("封面地址无效")
        }
        let data = try await fetchData(url, referer: referer)
        guard let plain = HGCryptoImage.decrypt(data) else {
            throw HGCacheError.message("封面解码失败")
        }
        let name = "cover.img"
        try plain.write(to: HGDownloadPaths.file(taskID: taskID, name: name), options: .atomic)
        return name
    }

    static func buildPlaylist(taskID: String, segments: [HLSSegment], targetDuration: Int) -> String {
        var lines: [String] = [
            "#EXTM3U",
            "#EXT-X-VERSION:3",
            "#EXT-X-TARGETDURATION:\(max(1, targetDuration))",
            "#EXT-X-MEDIA-SEQUENCE:0",
            "#EXT-X-PLAYLIST-TYPE:VOD"
        ]
        for (index, seg) in segments.enumerated() {
            lines.append(String(format: "#EXTINF:%.3f,", seg.duration))
            let path = "\(HGOfflineResourceLoader.scheme)://\(HGOfflineResourceLoader.host)/\(taskID)/\(HGDownloadPaths.segmentName(index))"
            lines.append(path)
        }
        lines.append("#EXT-X-ENDLIST")
        return lines.joined(separator: "\n") + "\n"
    }

    static func describe(_ error: Error) -> String {
        if let cacheError = error as? HGCacheError {
            return cacheError.errorDescription ?? "缓存失败"
        }
        if let urlError = error as? URLError {
            switch urlError.code {
            case .notConnectedToInternet: return "网络不可用，请连接网络后重试"
            case .timedOut: return "网络请求超时，请重试"
            case .cannotFindHost, .cannotConnectToHost, .dnsLookupFailed: return "无法连接缓存服务器，请稍后重试"
            case .networkConnectionLost: return "网络连接中断，请重试"
            case .cancelled: return "已取消"
            default: return "网络错误（\(urlError.code.rawValue)）"
            }
        }
        return error.localizedDescription
    }
}

// MARK: - 离线播放资源加载

/// AVPlayer 不能直接播放本地 m3u8（系统会尝试按 http 加载分片），
/// 因此离线播放统一走自定义 scheme `hgcache://`，由 AVAssetResourceLoader 拦截后
/// 从 App 沙盒里读取本地播放列表与已解密的 TS 分片。
final class HGOfflineResourceLoader: NSObject, AVAssetResourceLoaderDelegate {
    static let scheme = "hgcache"
    static let host = "ep"

    let taskID: String
    let queue = DispatchQueue(label: "com.huangguo.video.offline-loader")
    private let directory: URL

    init(taskID: String) {
        self.taskID = taskID
        self.directory = HGDownloadPaths.taskDirectory(taskID)
        super.init()
    }

    static func playlistURLString(taskID: String) -> String {
        "\(scheme)://\(host)/\(taskID)/index.m3u8"
    }

    static func isOfflineURL(_ url: URL) -> Bool {
        url.scheme == scheme
    }

    static func taskID(from url: URL) -> String? {
        let parts = url.pathComponents.filter { $0 != "/" }
        guard parts.count >= 2 else { return nil }
        return parts[0]
    }

    func resourceLoader(_ resourceLoader: AVAssetResourceLoader, shouldWaitForLoadingOfRequestedResource loadingRequest: AVAssetResourceLoadingRequest) -> Bool {
        guard let url = loadingRequest.request.url, url.scheme == Self.scheme else { return false }
        let name = url.lastPathComponent
        guard !name.isEmpty, name != "/", !name.contains("..") else {
            loadingRequest.finishLoading(with: NSError(domain: NSURLErrorDomain, code: NSURLErrorBadURL, userInfo: nil))
            return true
        }
        let fileURL = directory.appendingPathComponent(name)
        guard let data = try? Data(contentsOf: fileURL, options: .mappedIfSafe), !data.isEmpty else {
            loadingRequest.finishLoading(with: NSError(domain: NSURLErrorDomain, code: NSURLErrorFileDoesNotExist, userInfo: nil))
            return true
        }
        let isPlaylist = name.hasSuffix(".m3u8")
        if let info = loadingRequest.contentInformationRequest {
            info.contentType = isPlaylist ? "application/vnd.apple.mpegurl" : "video/mp2t"
            info.contentLength = Int64(data.count)
            info.isByteRangeAccessSupported = true
        }
        if let request = loadingRequest.dataRequest {
            let total = data.count
            let offset = Int(min(Int64(total), max(0, request.requestedOffset)))
            let end: Int
            if request.requestsAllDataToEndOfResource {
                end = total
            } else {
                let requested = max(0, request.requestedLength)
                end = requested > total - offset ? total : offset + requested
            }
            if end > offset {
                request.respond(with: data.subdata(in: offset..<end))
            }
        }
        loadingRequest.finishLoading()
        return true
    }
}

// MARK: - 下载管理器

@MainActor
final class DownloadManager: ObservableObject {
    static let shared = DownloadManager()

    @Published private(set) var tasks: [HGDownloadTask] = []

    private let maxConcurrentTasks = 2
    private let segmentConcurrency = 4
    private var runningIDs: Set<String> = []
    private var workers: [String: Task<Void, Never>] = [:]
    private var tokens: [String: UUID] = [:]

    private init() {
        load()
        pump()
    }

    // MARK: 查询

    var activeTasks: [HGDownloadTask] {
        let order: [HGDownloadStatus: Int] = [.downloading: 0, .queued: 1, .paused: 2, .failed: 3]
        return tasks.filter { $0.status != .completed }.sorted { a, b in
            let oa = order[a.status] ?? 9
            let ob = order[b.status] ?? 9
            if oa != ob { return oa < ob }
            return a.createdAt > b.createdAt
        }
    }

    var completedTasks: [HGDownloadTask] {
        tasks.filter { $0.status == .completed }.sorted { $0.updatedAt > $1.updatedAt }
    }

    var totalDiskBytes: Int64 {
        tasks.reduce(Int64(0)) { $0 + ($1.status == .completed ? $1.totalBytes : $1.bytesDownloaded) }
    }

    func task(videoID: String, ep: Int) -> HGDownloadTask? {
        let id = HGDownloadTask.makeID(videoID: videoID, ep: ep)
        return tasks.first(where: { $0.id == id })
    }

    func task(id: String) -> HGDownloadTask? {
        tasks.first(where: { $0.id == id })
    }

    func localPlaybackURLString(videoID: String, ep: Int) -> String? {
        guard let t = task(videoID: videoID, ep: ep), t.status == .completed else { return nil }
        let playlist = HGDownloadPaths.taskDirectory(t.id).appendingPathComponent("index.m3u8")
        guard FileManager.default.fileExists(atPath: playlist.path) else { return nil }
        return HGOfflineResourceLoader.playlistURLString(taskID: t.id)
    }

    // MARK: 操作

    func enqueue(video: HGVideo, ep: Int) {
        let id = HGDownloadTask.makeID(videoID: video.id, ep: ep)
        if let idx = tasks.firstIndex(where: { $0.id == id }) {
            if tasks[idx].status == .paused || tasks[idx].status == .failed {
                tasks[idx].status = .queued
                tasks[idx].errorMessage = nil
                tasks[idx].stage = "等待缓存"
                tasks[idx].updatedAt = Date()
                persist()
            }
            pump()
            return
        }
        tasks.insert(HGDownloadTask(video: video, ep: ep), at: 0)
        persist()
        pump()
    }

    func pause(_ task: HGDownloadTask) {
        let id = task.id
        guard let idx = tasks.firstIndex(where: { $0.id == id }) else { return }
        guard tasks[idx].status == .queued || tasks[idx].status == .downloading else { return }
        tasks[idx].status = .paused
        tasks[idx].stage = "已暂停"
        tasks[idx].updatedAt = Date()
        persist()
        workers[id]?.cancel()
    }

    func resume(_ task: HGDownloadTask) {
        let id = task.id
        guard let idx = tasks.firstIndex(where: { $0.id == id }) else { return }
        guard tasks[idx].status == .paused || tasks[idx].status == .failed else { return }
        tasks[idx].status = .queued
        tasks[idx].errorMessage = nil
        tasks[idx].stage = "等待缓存"
        tasks[idx].updatedAt = Date()
        persist()
        pump()
    }

    func remove(_ task: HGDownloadTask) {
        let id = task.id
        workers[id]?.cancel()
        workers[id] = nil
        tokens[id] = nil
        runningIDs.remove(id)
        tasks.removeAll { $0.id == id }
        try? FileManager.default.removeItem(at: HGDownloadPaths.taskDirectory(id))
        persist()
        pump()
    }

    // MARK: 队列调度

    private func pump() {
        while runningIDs.count < maxConcurrentTasks {
            guard let next = tasks.first(where: { $0.status == .queued && !runningIDs.contains($0.id) }) else { break }
            let id = next.id
            let token = UUID()
            runningIDs.insert(id)
            tokens[id] = token
            workers[id] = Task { [weak self] in
                guard let self = self else { return }
                await self.run(id: id, token: token)
            }
        }
    }

    private func finishWorker(id: String, token: UUID) {
        guard tokens[id] == token else { return }
        tokens[id] = nil
        workers[id] = nil
        runningIDs.remove(id)
        pump()
    }

    private func run(id: String, token: UUID) async {
        defer { finishWorker(id: id, token: token) }
        guard !Task.isCancelled,
              let idx = tasks.firstIndex(where: { $0.id == id }),
              tasks[idx].status == .queued else { return }
        tasks[idx].status = .downloading
        tasks[idx].stage = "准备缓存…"
        tasks[idx].errorMessage = nil
        tasks[idx].updatedAt = Date()
        persist()
        do {
            try await performDownload(id: id)
        } catch is CancellationError {
            return
        } catch {
            if Task.isCancelled { return }
            let message = HLSHelper.describe(error)
            mutate(id) { t in
                if t.status != .completed {
                    t.status = .failed
                    t.stage = "缓存失败"
                    t.errorMessage = message
                    t.updatedAt = Date()
                }
            }
        }
    }

    // MARK: 单个任务下载流程

    private func performDownload(id: String) async throws {
        guard let initial = task(id: id) else { throw CancellationError() }
        let api = HGAPI.shared
        let referer = api.activeReferer

        mutate(id) { t in
            t.stage = "获取播放地址…"
            t.updatedAt = Date()
        }
        guard let stream = await api.fetchPlayback(id: initial.videoID, ep: initial.ep), !stream.isEmpty else {
            throw HGCacheError.message("获取播放地址失败，请检查网络或切换视频源后重试")
        }
        try Task.checkCancellation()

        mutate(id) { t in
            t.stage = "解析播放列表…"
            t.updatedAt = Date()
        }
        let plan = try await HLSHelper.preparePlan(streamURLString: stream, referer: referer)
        try Task.checkCancellation()
        guard let current = task(id: id) else { throw CancellationError() }

        let fm = FileManager.default
        let dir = HGDownloadPaths.taskDirectory(id)
        try fm.createDirectory(at: dir, withIntermediateDirectories: true)

        let total = plan.segments.count
        var existingDone = 0
        var existingBytes: Int64 = 0
        for i in 0..<total {
            let file = dir.appendingPathComponent(HGDownloadPaths.segmentName(i))
            let size = HGDownloadPaths.fileSize(file)
            if size > 0 {
                existingDone += 1
                existingBytes += size
            } else {
                try? fm.removeItem(at: file)
            }
        }
        if let names = try? fm.contentsOfDirectory(atPath: dir.path) {
            for name in names where name.hasPrefix("seg_") && name.hasSuffix(".ts") {
                let digits = name.dropFirst(4).dropLast(3)
                if let index = Int(digits), index >= total || index < 0 {
                    try? fm.removeItem(at: dir.appendingPathComponent(name))
                }
            }
        }

        mutate(id) { t in
            t.totalSegments = total
            t.completedSegments = existingDone
            t.bytesDownloaded = existingBytes
            t.progress = total > 0 ? min(1.0, Double(existingDone) / Double(total)) : 0
            t.stage = existingDone > 0 ? "继续缓存 \(existingDone)/\(total)" : "下载中 0/\(total)"
            t.updatedAt = Date()
        }
        try Task.checkCancellation()

        let pending: [(Int, HLSSegment)] = (0..<total).compactMap { i in
            let file = dir.appendingPathComponent(HGDownloadPaths.segmentName(i))
            return HGDownloadPaths.fileSize(file) > 0 ? nil : (i, plan.segments[i])
        }
        if !pending.isEmpty {
            let refererValue = referer
            let concurrency = min(segmentConcurrency, pending.count)
            try await withThrowingTaskGroup(of: (Int, Int64).self) { group in
                var next = 0
                while next < concurrency {
                    let item = pending[next]
                    next += 1
                    group.addTask {
                        try await HLSHelper.downloadAndStore(
                            segment: item.1,
                            index: item.0,
                            plan: plan,
                            destination: dir.appendingPathComponent(HGDownloadPaths.segmentName(item.0)),
                            referer: refererValue
                        )
                    }
                }
                while let result = try await group.next() {
                    try Task.checkCancellation()
                    let storedBytes = result.1
                    mutate(id) { t in
                        t.completedSegments = min(t.totalSegments, t.completedSegments + 1)
                        t.bytesDownloaded += storedBytes
                        let denom = max(t.totalSegments, 1)
                        t.progress = min(1.0, Double(t.completedSegments) / Double(denom))
                        t.stage = "下载中 \(t.completedSegments)/\(t.totalSegments)"
                        t.updatedAt = Date()
                    }
                    if next < pending.count {
                        let item = pending[next]
                        next += 1
                        group.addTask {
                            try await HLSHelper.downloadAndStore(
                                segment: item.1,
                                index: item.0,
                                plan: plan,
                                destination: dir.appendingPathComponent(HGDownloadPaths.segmentName(item.0)),
                                referer: refererValue
                            )
                        }
                    }
                }
            }
        }
        try Task.checkCancellation()

        var totalBytes: Int64 = 0
        for i in 0..<total {
            let size = HGDownloadPaths.fileSize(dir.appendingPathComponent(HGDownloadPaths.segmentName(i)))
            guard size > 0 else {
                throw HGCacheError.message("第 \(i + 1) 段下载缺失，请点击重试")
            }
            totalBytes += size
        }

        mutate(id) { t in
            t.stage = "生成离线播放列表…"
            t.updatedAt = Date()
        }
        let playlist = HLSHelper.buildPlaylist(taskID: id, segments: plan.segments, targetDuration: plan.targetDuration)
        try playlist.write(to: dir.appendingPathComponent("index.m3u8"), atomically: true, encoding: .utf8)
        try Task.checkCancellation()

        var coverFile = current.coverFile
        if coverFile == nil {
            let coverString = current.video.coverURL?.absoluteString ?? current.video.cover
            if !coverString.isEmpty {
                mutate(id) { t in
                    t.stage = "缓存封面…"
                    t.updatedAt = Date()
                }
                coverFile = try? await HLSHelper.cacheCover(coverURLString: coverString, taskID: id, referer: referer)
            }
        }
        try Task.checkCancellation()

        mutate(id) { t in
            t.status = .completed
            t.progress = 1.0
            t.completedSegments = total
            t.totalSegments = total
            t.bytesDownloaded = totalBytes
            t.totalBytes = totalBytes
            t.stage = "已缓存"
            t.errorMessage = nil
            t.coverFile = coverFile
            t.updatedAt = Date()
        }
    }

    // MARK: 持久化

    private func mutate(_ id: String, _ body: (inout HGDownloadTask) -> Void) {
        guard let idx = tasks.firstIndex(where: { $0.id == id }) else { return }
        body(&tasks[idx])
        persist()
    }

    private func persist() {
        do {
            let data = try JSONEncoder().encode(tasks)
            try data.write(to: HGDownloadPaths.tasksFile, options: .atomic)
        } catch {
            // 持久化失败不影响当前会话内的任务状态
        }
    }

    private func load() {
        guard let data = try? Data(contentsOf: HGDownloadPaths.tasksFile),
              let decoded = try? JSONDecoder().decode([HGDownloadTask].self, from: data) else { return }
        let fm = FileManager.default
        var changed = false
        var restored: [HGDownloadTask] = []
        for var t in decoded {
            let playlist = HGDownloadPaths.taskDirectory(t.id).appendingPathComponent("index.m3u8")
            switch t.status {
            case .completed:
                if !fm.fileExists(atPath: playlist.path) {
                    t.status = .failed
                    t.stage = "缓存文件丢失"
                    t.errorMessage = "缓存文件已丢失，请重新缓存"
                    t.updatedAt = Date()
                    changed = true
                }
                restored.append(t)
            case .downloading, .queued:
                t.status = .queued
                t.stage = t.completedSegments > 0 ? "等待继续缓存" : "等待缓存"
                t.updatedAt = Date()
                changed = true
                restored.append(t)
            case .paused, .failed:
                restored.append(t)
            }
        }
        tasks = restored
        if changed { persist() }
    }
}
