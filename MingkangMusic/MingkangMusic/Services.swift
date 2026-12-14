import UIKit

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
        cache.totalCostLimit = 80 * 1024 * 1024
    }

    func load(_ urlString: String, into view: UIImageView) {
        if urlString.isEmpty {
            view.loadKey = nil
            view.image = nil
            return
        }
        view.loadKey = urlString
        if let hit = cache.object(forKey: urlString as NSString) {
            view.image = hit
            return
        }
        guard let url = URL(string: urlString) else { return }
        var req = URLRequest(url: url)
        req.setValue("Mozilla/5.0", forHTTPHeaderField: "User-Agent")
        session.dataTask(with: req) { [weak self] data, _, _ in
            guard let data = data, let raw = UIImage(data: data) else { return }
            // force the decode off the main thread so scrolling stays smooth
            let decoded: UIImage
            if raw.size.width > 0 && raw.size.height > 0 {
                let fmt = UIGraphicsImageRendererFormat()
                fmt.scale = 1
                let renderer = UIGraphicsImageRenderer(size: raw.size, format: fmt)
                decoded = renderer.image { _ in raw.draw(at: .zero) }
            } else {
                decoded = raw
            }
            self?.cache.setObject(decoded, forKey: urlString as NSString, cost: data.count)
            DispatchQueue.main.async {
                if view.loadKey == urlString { view.image = decoded }
            }
        }.resume()
    }

    func loadFile(_ path: String, into view: UIImageView) {
        guard FileManager.default.fileExists(atPath: path) else { return }
        let key = "file:" + path
        view.loadKey = key
        if let hit = cache.object(forKey: key as NSString) {
            view.image = hit
            return
        }
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            guard let raw = UIImage(contentsOfFile: path) else { return }
            if let data = try? Data(contentsOf: URL(fileURLWithPath: path)) {
                self?.cache.setObject(raw, forKey: key as NSString, cost: data.count)
            }
            DispatchQueue.main.async {
                if view.loadKey == key { view.image = raw }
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
            if let twin = await neteaseTwin(for: song) {
                return await NeteaseAPI.songUrl(id: twin.id, cookie: Store.shared.state.cookie, level: quality)
            }
            return try await BodianAPI.audioUrl(song.id, preferHigh: quality != "standard")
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

    static func coverURLString(for song: Song, size: Int) -> String {
        var c = song.pic
        if c.isEmpty { return "" }
        if c.hasPrefix("http://") { c = "https://" + c.dropFirst(7) }
        if c.contains("music.126.net") {
            c += (c.contains("?") ? "&" : "?") + "param=\(size)y\(size)"
        }
        return c
    }

    /// Local cover first, then the network (resolving missing artwork through the twin / detail API).
    static func loadCover(for song: Song, into view: UIImageView, size: Int = 300) {
        if let path = Store.shared.localArtPath(for: song) {
            ImageLoader.shared.loadFile(path, into: view)
            return
        }
        let url = coverURLString(for: song, size: size)
        if !url.isEmpty {
            ImageLoader.shared.load(url, into: view)
            return
        }
        if song.source == 2 {
            view.loadKey = nil
            view.image = nil
            return
        }
        let key = "resolve:" + song.key
        view.loadKey = key
        view.image = nil
        Task {
            let resolved = await coverUrl(for: song)
            await MainActor.run {
                guard view.loadKey == key else { return }
                if resolved.isEmpty {
                    view.image = nil
                } else {
                    ImageLoader.shared.load(resolved, into: view)
                }
            }
        }
    }
}
