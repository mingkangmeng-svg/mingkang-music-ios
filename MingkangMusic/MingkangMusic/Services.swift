import UIKit
import ImageIO

// MARK: - Image loading

private let imageAssocKey = NSObject()

extension UIImageView {
    var loadKey: String? {
        get { objc_getAssociatedObject(self, UnsafeRawPointer(Unmanaged.passUnretained(imageAssocKey).toOpaque())) as? String }
        set { objc_setAssociatedObject(self, UnsafeRawPointer(Unmanaged.passUnretained(imageAssocKey).toOpaque()), newValue, .OBJC_ASSOCIATION_RETAIN_NONATOMIC) }
    }
}

final class ImageLoader {
    static let shared = ImageLoader()
    private let cache = NSCache<NSString, UIImage>()
    private let session: URLSession

    private init() {
        let cfg = URLSessionConfiguration.default
        cfg.timeoutIntervalForRequest = 15
        cfg.requestCachePolicy = .returnCacheDataElseLoad
        cfg.urlCache = URLCache(memoryCapacity: 40 * 1024 * 1024, diskCapacity: 200 * 1024 * 1024, diskPath: "mkimages")
        session = URLSession(configuration: cfg)
        cache.totalCostLimit = 64 * 1024 * 1024
    }

    /// ImageIO 降采样：只解出需要的尺寸，不把大图完整解到内存。
    static func downsample(data: Data, maxPixel: CGFloat) -> UIImage? {
        let srcOpts = [kCGImageSourceShouldCache: false] as CFDictionary
        guard let src = CGImageSourceCreateWithData(data as CFData, srcOpts) else { return nil }
        let opts = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceShouldCacheImmediately: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceThumbnailMaxPixelSize: maxPixel,
        ] as CFDictionary
        guard let cg = CGImageSourceCreateThumbnailAtIndex(src, 0, opts) else { return nil }
        return UIImage(cgImage: cg)
    }

    func load(_ urlString: String, into view: UIImageView, completion: ((Bool) -> Void)? = nil) {
        if urlString.isEmpty {
            view.loadKey = nil
            view.image = nil
            completion?(false)
            return
        }
        // 换了图片地址（换歌 / 复用 cell）：先清掉上一张，避免继续显示旧封面
        let isNewTarget = view.loadKey != urlString
        view.loadKey = urlString
        if let hit = cache.object(forKey: urlString as NSString) {
            applyImage(hit, to: view, fade: isNewTarget)
            completion?(true)
            return
        }
        if isNewTarget { view.image = nil }
        guard let url = URL(string: urlString) else {
            view.image = nil
            completion?(false)
            return
        }
        var req = URLRequest(url: url)
        req.setValue("Mozilla/5.0", forHTTPHeaderField: "User-Agent")
        session.dataTask(with: req) { [weak self] data, response, _ in
            let okStatus: Bool
            if let http = response as? HTTPURLResponse { okStatus = (200..<300).contains(http.statusCode) } else { okStatus = true }
            guard okStatus, let data = data, data.count > 512, let raw = UIImage(data: data),
                  raw.size.width > 0, raw.size.height > 0 else {
                DispatchQueue.main.async {
                    guard view.loadKey == urlString else { return }
                    view.image = nil
                    completion?(false)
                }
                return
            }
            // 后台线程降采样解码：封面最长边限制在 720px，内存占用和滚动卡顿都明显下降
            let decoded = ImageLoader.downsample(data: data, maxPixel: 720) ?? raw
            let cost = Int(decoded.size.width * decoded.size.height * decoded.scale * decoded.scale * 4)
            self?.cache.setObject(decoded, forKey: urlString as NSString, cost: cost)
            DispatchQueue.main.async {
                guard view.loadKey == urlString else { return }
                self?.applyImage(decoded, to: view, fade: true)
                completion?(true)
            }
        }.resume()
    }

    /// 新封面出现时做一下淡入，减少列表 / 播放页换图时的突兀感。
    private func applyImage(_ image: UIImage, to view: UIImageView, fade: Bool) {
        guard fade, view.window != nil, UIView.areAnimationsEnabled else {
            view.image = image
            return
        }
        UIView.transition(with: view, duration: 0.24, options: [.transitionCrossDissolve, .allowUserInteraction]) {
            view.image = image
        }
    }

    func loadFile(_ path: String, into view: UIImageView, completion: ((Bool) -> Void)? = nil) {
        guard FileManager.default.fileExists(atPath: path) else {
            view.image = nil
            completion?(false)
            return
        }
        let key = "file:" + path
        let isNewTarget = view.loadKey != key
        view.loadKey = key
        if let hit = cache.object(forKey: key as NSString) {
            applyImage(hit, to: view, fade: isNewTarget)
            completion?(true)
            return
        }
        if isNewTarget { view.image = nil }
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            guard let raw = UIImage(contentsOfFile: path), raw.size.width > 0 else {
                DispatchQueue.main.async {
                    guard view.loadKey == key else { return }
                    view.image = nil
                    completion?(false)
                }
                return
            }
            // 同样在后台降采样解码，避免首次显示大图卡顿
            let fileData = try? Data(contentsOf: URL(fileURLWithPath: path), options: .mappedIfSafe)
            let decoded = fileData.flatMap { ImageLoader.downsample(data: $0, maxPixel: 720) } ?? raw
            let cost = Int(decoded.size.width * decoded.size.height * decoded.scale * decoded.scale * 4)
            self?.cache.setObject(decoded, forKey: key as NSString, cost: cost)
            DispatchQueue.main.async {
                guard view.loadKey == key else { return }
                self?.applyImage(decoded, to: view, fade: true)
                completion?(true)
            }
        }
    }
}

// MARK: - Lyrics

struct LyricLine {
    let ms: Int
    let text: String
}

func parseLrc(_ text: String) -> [LyricLine] {
    var out: [LyricLine] = []
    let pattern = "\\[(\\d{1,2}):(\\d{2})(?:[.:](\\d{1,3}))?\\]"
    guard let regex = try? NSRegularExpression(pattern: pattern) else { return [] }
    for rawLine in text.components(separatedBy: .newlines) {
        let ns = rawLine as NSString
        let range = NSRange(location: 0, length: ns.length)
        let matches = regex.matches(in: rawLine, range: range)
        if matches.isEmpty { continue }
        let content = regex.stringByReplacingMatches(in: rawLine, range: range, withTemplate: "")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        if content.isEmpty { continue }
        for m in matches {
            let min = Int(ns.substring(with: m.range(at: 1))) ?? 0
            let sec = Int(ns.substring(with: m.range(at: 2))) ?? 0
            var fracMs = 0
            if m.range(at: 3).location != NSNotFound {
                let f = ns.substring(with: m.range(at: 3))
                let padded = String((f + "000").prefix(3))
                fracMs = Int(padded) ?? 0
            }
            out.append(LyricLine(ms: min * 60000 + sec * 1000 + fracMs, text: content))
        }
    }
    return out.sorted { $0.ms < $1.ms }
}

// MARK: - Source resolution

enum Services {
    private static func normTitle(_ t: String) -> String {
        var s = t.lowercased()
        s = s.replacingOccurrences(of: "\\(.*?\\)|（.*?）|\\[.*?\\]", with: "", options: .regularExpression)
        s = s.replacingOccurrences(of: "\\s+|-|·", with: "", options: .regularExpression)
        return s
    }
    private static func firstArtist(_ a: String) -> String {
        let sep = CharacterSet(charactersIn: "/、,&")
        return (a.components(separatedBy: sep).first ?? "").trimmingCharacters(in: .whitespaces).lowercased()
    }

    /// 只有试听片段的歌曲 key，播放时提示用户（版权限制，不是 bug）
    static var trialKeys = Set<String>()

    /// 同一首歌在波点常有多个版本（不同专辑 / 现场版）：版权状态不同，换一个版本往往能完整播放。
    private static func bodianAlternative(for song: Song, preferHigh: Bool) async -> String? {
        guard let list = try? await BodianAPI.search(song.name + " " + song.artist, limit: 20) else { return nil }
        let target = normTitle(song.name)
        let artist = firstArtist(song.artist)
        for c in list where c.id != song.id && normTitle(c.name) == target {
            if !artist.isEmpty && !c.artist.lowercased().contains(artist) { continue }
            if song.duration > 0 && c.duration > 0 && abs(c.duration - song.duration) > 15000 { continue }
            if let r = try? await BodianAPI.audioUrlInfo(c.id, preferHigh: preferHigh), !r.trial { return r.url }
        }
        return nil
    }

    // bodian id -> netease id ("" = none)
    private static var aliasCache: [String: String] = [:]

    /// A Bodian track that also exists on NetEase: same title, same main artist, close duration.
    static func neteaseTwin(for song: Song) async -> Song? {
        guard song.source == 1 else { return nil }
        if let hit = aliasCache[song.id] {
            if hit.isEmpty { return nil }
            return (try? await NeteaseAPI.songDetail(ids: [hit]))?.first
        }
        let list = (try? await NeteaseAPI.search(song.name, limit: 12)) ?? []
        let target = normTitle(song.name)
        let artist = firstArtist(song.artist)
        var best: Song?
        for c in list {
            if normTitle(c.name) != target { continue }
            if !artist.isEmpty && !c.artist.lowercased().contains(artist) { continue }
            if song.duration > 0 && c.duration > 0 && abs(c.duration - song.duration) > 12000 { continue }
            best = c
            break
        }
        aliasCache[song.id] = best?.id ?? ""
        return best
    }

    static func resolveUrl(for song: Song, level: String? = nil) async throws -> String {
        let quality = level ?? Store.shared.state.settings.quality
        if song.source == 1 {
            // 和安卓版保持一致：波点歌曲优先用网易云「同名同歌手同时长」的版本取地址（已封顶标准音质，
            // 不会再取到几十 MB 的 FLAC）；没有同名版本才用波点自己的地址，再不行换波点的其他版本。
            if let twin = await neteaseTwin(for: song) {
                return await NeteaseAPI.songUrl(id: twin.id, cookie: Store.shared.state.cookie, level: "standard")
            }
            var trialUrl: String?
            var bodianError: Error?
            do {
                let r = try await BodianAPI.audioUrlInfo(song.id, preferHigh: false)
                if !r.trial { return r.url }
                trialUrl = r.url
            } catch {
                bodianError = error
            }
            if let alt = await bodianAlternative(for: song, preferHigh: false) { return alt }
            if let t = trialUrl { trialKeys.insert(song.key); return t }
            throw bodianError ?? HTTPError("波点：没有可播放地址")
        }
        return await NeteaseAPI.songUrl(id: song.id, cookie: Store.shared.state.cookie, level: quality)
    }

    static func coverUrl(for song: Song) async -> String {
        if !song.pic.isEmpty {
            if song.pic.hasPrefix("http://") { return "https://" + song.pic.dropFirst(7) }
            return song.pic
        }
        if song.source == 1 {
            if let twin = await neteaseTwin(for: song) { return twin.pic }
            return ""
        }
        if song.source == 0 {
            if let d = try? await NeteaseAPI.songDetail(ids: [song.id]), let first = d.first {
                return first.pic
            }
        }
        return ""
    }

    static func lyricText(for song: Song) async -> String {
        if song.source == 1 {
            if let l = try? await BodianAPI.lyric(song.id) {
                if !l.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { return l }
            }
            if let twin = await neteaseTwin(for: song) {
                return await NeteaseAPI.lyric(id: twin.id, cookie: Store.shared.state.cookie)
            }
            return ""
        }
        return await NeteaseAPI.lyric(id: song.id, cookie: Store.shared.state.cookie)
    }

    /// Local lyric file first, network second.
    static func lyricForPlayback(_ song: Song) async -> String {
        if let lp = Store.shared.localLyricPath(for: song),
           let text = try? String(contentsOfFile: lp, encoding: .utf8),
           !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            return text
        }
        return await lyricText(for: song)
    }

    static func normalizeCoverURL(_ raw: String, size: Int) -> String {
        var c = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        if c.isEmpty { return "" }
        if c.hasPrefix("//") { c = "https:" + c }
        if c.hasPrefix("http://") { c = "https://" + c.dropFirst(7) }
        if c.contains("music.126.net") || c.contains("126.net") {
            let param = "param=\(size)y\(size)"
            if c.range(of: "param=[0-9]+y[0-9]+", options: .regularExpression) != nil {
                c = c.replacingOccurrences(of: "param=[0-9]+y[0-9]+", with: param, options: .regularExpression)
            } else {
                c += (c.contains("?") ? "&" : "?") + param
            }
        }
        return c
    }

    static func coverURLString(for song: Song, size: Int) -> String {
        normalizeCoverURL(song.pic, size: size)
    }

    /// 绕过 song.pic 重新去接口要一次封面地址（旧缓存里封面地址失效/为空时兜底）。
    private static func freshCoverUrl(for song: Song) async -> String {
        if song.source == 1 {
            return (await neteaseTwin(for: song))?.pic ?? ""
        }
        if song.source == 0 {
            if let d = try? await NeteaseAPI.songDetail(ids: [song.id]), let first = d.first {
                return first.pic
            }
        }
        return ""
    }

    /// Local cover first, then the network (resolving missing artwork through the twin / detail API).
    static func loadCover(for song: Song, into view: UIImageView, size: Int = 300,
                          completion: ((Bool) -> Void)? = nil) {
        if let path = Store.shared.localArtPath(for: song) {
            ImageLoader.shared.loadFile(path, into: view) { ok in
                if ok {
                    completion?(true)
                    return
                }
                // 本地封面文件损坏：退回网络封面
                loadNetworkCover(for: song, into: view, size: size, completion: completion)
            }
            return
        }
        loadNetworkCover(for: song, into: view, size: size, completion: completion)
    }

    private static func loadNetworkCover(for song: Song, into view: UIImageView, size: Int,
                                         completion: ((Bool) -> Void)? = nil) {
        let url = coverURLString(for: song, size: size)
        if !url.isEmpty {
            ImageLoader.shared.load(url, into: view) { ok in
                if ok {
                    completion?(true)
                    return
                }
                // 封面地址失效（403/404 或图片损坏）：重新解析一次地址再试
                let resolveKey = "resolve:" + song.key + ":\(size)"
                view.loadKey = resolveKey
                Task {
                    var fresh = await freshCoverUrl(for: song)
                    if fresh.isEmpty && song.source == 1 { fresh = await coverUrl(for: song) }
                    let alt = normalizeCoverURL(fresh, size: size)
                    await MainActor.run {
                        guard view.loadKey == resolveKey else { return }
                        guard !alt.isEmpty, alt != url else {
                            view.image = nil
                            completion?(false)
                            return
                        }
                        ImageLoader.shared.load(alt, into: view) { ok in completion?(ok) }
                    }
                }
            }
            return
        }
        if song.source == 2 {
            view.loadKey = "none:" + song.key
            view.image = nil
            completion?(false)
            return
        }
        let key = "resolve:" + song.key + ":\(size)"
        view.loadKey = key
        view.image = nil
        Task {
            var resolved = await coverUrl(for: song)
            if resolved.isEmpty { resolved = await freshCoverUrl(for: song) }
            await MainActor.run {
                guard view.loadKey == key else { return }
                let norm = normalizeCoverURL(resolved, size: size)
                if norm.isEmpty {
                    view.image = nil
                    completion?(false)
                } else {
                    ImageLoader.shared.load(norm, into: view) { ok in completion?(ok) }
                }
            }
        }
    }
}
