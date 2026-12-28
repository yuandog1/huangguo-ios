import SwiftUI
import UIKit
import CommonCrypto

/// 站点封面图走的是客户端解密协议（AES-128-CBC + PKCS7），密钥/IV 来自站点
/// `/static/web/js/plugins/crypto-image-protocol.js`。CDN 返回的是密文字节，
/// 必须先解密得到原始 JPEG/PNG/WebP 再交给 UIImage 解码。
enum HGCryptoImage {
    private static let keyBytes: [UInt8] = Array("f5d965df75336270".utf8)
    private static let ivBytes: [UInt8] = Array("97b60394abc2fbe1".utf8)

    static func isKnownImage(_ data: Data) -> Bool {
        guard data.count >= 12 else { return false }
        let b = [UInt8](data.prefix(12))
        if b[0] == 0xFF && b[1] == 0xD8 && b[2] == 0xFF { return true } // JPEG
        if b[0] == 0x89 && b[1] == 0x50 && b[2] == 0x4E && b[3] == 0x47 { return true } // PNG
        if b[0] == 0x47 && b[1] == 0x49 && b[2] == 0x46 { return true } // GIF
        if b[0] == 0x52 && b[1] == 0x49 && b[2] == 0x46 && b[3] == 0x46
            && b[8] == 0x57 && b[9] == 0x45 && b[10] == 0x42 && b[11] == 0x50 { return true } // WebP
        return false
    }

    static func decrypt(_ data: Data) -> Data? {
        if isKnownImage(data) { return data }
        guard data.count > 16, data.count % 16 == 0 else { return nil }
        let input = [UInt8](data)
        let outCapacity = input.count + kCCBlockSizeAES128
        var out = [UInt8](repeating: 0, count: outCapacity)
        var outMoved = 0
        let status = CCCrypt(
            CCOperation(kCCDecrypt),
            CCAlgorithm(kCCAlgorithmAES),
            CCOptions(kCCOptionPKCS7Padding),
            keyBytes,
            keyBytes.count,
            ivBytes,
            input,
            input.count,
            &out,
            outCapacity,
            &outMoved
        )
        guard status == kCCSuccess, outMoved > 0 else { return nil }
        let plain = Data(out.prefix(outMoved))
        return isKnownImage(plain) ? plain : nil
    }
}

final class HGImageLoader {
    static let shared = HGImageLoader()

    private let cache = NSCache<NSURL, UIImage>()
    private let session: URLSession = {
        let cfg = URLSessionConfiguration.default
        cfg.timeoutIntervalForRequest = 15
        cfg.timeoutIntervalForResource = 25
        return URLSession(configuration: cfg)
    }()

    private init() {
        cache.countLimit = 400
    }

    func cached(_ url: URL?) -> UIImage? {
        guard let url = url else { return nil }
        return cache.object(forKey: url as NSURL)
    }

    func load(_ url: URL?) async -> UIImage? {
        guard let url = url else { return nil }
        if let hit = cache.object(forKey: url as NSURL) { return hit }
        guard let image = await Self.fetch(url, session: session) else { return nil }
        cache.setObject(image, forKey: url as NSURL)
        return image
    }

    private static func fetch(_ url: URL, session: URLSession) async -> UIImage? {
        var candidates: [URL] = [url]
        if var comps = URLComponents(url: url, resolvingAgainstBaseURL: false), comps.query != nil {
            comps.query = nil
            if let plain = comps.url, plain != url { candidates.append(plain) }
        }
        if url.scheme == "https",
           var comps = URLComponents(url: url, resolvingAgainstBaseURL: false) {
            comps.scheme = "http"
            comps.query = nil
            if let httpURL = comps.url { candidates.append(httpURL) }
        }
        for candidate in candidates {
            var req = URLRequest(url: candidate)
            req.setValue("https://91e8b.ynnaguvm.cc/", forHTTPHeaderField: "Referer")
            req.setValue("Mozilla/5.0 (iPhone; CPU iPhone OS 17_0 like Mac OS X) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/17.0 Mobile/15E148 Safari/604.1", forHTTPHeaderField: "User-Agent")
            guard let (data, resp) = try? await session.data(for: req),
                  let http = resp as? HTTPURLResponse,
                  (200..<300).contains(http.statusCode),
                  !data.isEmpty else { continue }
            if let plain = HGCryptoImage.decrypt(data), let img = UIImage(data: plain) {
                return img
            }
            if let img = UIImage(data: data) {
                return img
            }
        }
        return nil
    }
}

struct HGCoverImage: View {
    let url: URL?
    var contentMode: ContentMode = .fill
    var icon: String = "film"

    @State private var image: UIImage?

    var body: some View {
        ZStack {
            if let image = image {
                Image(uiImage: image)
                    .resizable()
                    .aspectRatio(contentMode: contentMode)
            } else {
                LinearGradient(
                    colors: [Color.purple.opacity(0.30), Color.pink.opacity(0.24)],
                    startPoint: .topLeading,
                    endPoint: .bottomTrailing
                )
                .overlay(
                    Image(systemName: icon)
                        .font(.system(size: 24, weight: .medium))
                        .foregroundColor(.white.opacity(0.7))
                )
            }
        }
        .task(id: url?.absoluteString ?? "") {
            if let hit = HGImageLoader.shared.cached(url) {
                image = hit
                return
            }
            image = nil
            let loaded = await HGImageLoader.shared.load(url)
            if !Task.isCancelled { image = loaded }
        }
    }
}
