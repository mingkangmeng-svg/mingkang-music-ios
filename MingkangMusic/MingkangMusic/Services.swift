import UIKit
import ImageIO

// MARK: - Image loading

private let imageAssocKey = NSObject()
private let imageTicketAssocKey = NSObject()
private let imageTokenAssocKey = NSObject()

extension UIImageView {
    var loadKey: String? {
        get { objc_getAssociatedObject(self, UnsafeRawPointer(Unmanaged.passUnretained(imageAssocKey).toOpaque())) as? String }
        set { objc_setAssociatedObject(self, UnsafeRawPointer(Unmanaged.passUnretained(imageAssocKey).toOpaque()), newValue, .OBJC_ASSOCIATION_RETAIN_NONATOMIC) }
    }
    fileprivate var loadTicket: ImageLoader.Ticket? {
        get { objc_getAssociatedObject(self, UnsafeRawPointer(Unmanaged.passUnretained(imageTicketAssocKey).toOpaque())) as? ImageLoader.Ticket }
        set { objc_setAssociatedObject(self, UnsafeRawPointer(Unmanaged.passUnretained(imageTicketAssocKey).toOpaque()), newValue, .OBJC_ASSOCIATION_RETAIN_NONATOMIC) }
    }
    fileprivate var loadToken: String? {
        get { objc_getAssociatedObject(self, UnsafeRawPointer(Unmanaged.passUnretained(imageTokenAssocKey).toOpaque())) as? String }
        set { objc_setAssociatedObject(self, UnsafeRawPointer(Unmanaged.passUnretained(imageTokenAssocKey).toOpaque()), newValue, .OBJC_ASSOCIATION_RETAIN_NONATOMIC) }
    }
}

final class ImageLoader {
    static let shared = ImageLoader()

    /// 一次网络请求可被多个视图 / 预取订阅共享；取消某一个订阅不会误伤其他订阅。
    final class Ticket {
        let id = UUID()
        let key: String
        fileprivate init(key: String) { self.key = key }
    }

    private final class InFlight {
        var task: URLSessionDataTask?
        var observers: [UUID: (UIImage?) -> Void] = [:]
    }

    private let cache = NSCache<NSString, UIImage>()
    private let session: URLSession
    /// 只在主线程增删，网络完成后也切回主线程统一收尾。
    private var inFlight: [String: InFlight] = [:]
    /// 原始字节请求的去重表：同一地址同一时刻只发一个请求。
    /// 播放页封面与锁屏 / AirPlay 封面常在同一刻要同一张图，不去重就会并发下两次。
    /// 调用方可能在任意线程（封面抓取是 nonisolated 的），所以用锁保护。
    private var rawInFlight: [String: Task<Data?, Never>] = [:]
    private let rawLock = NSLock()
    /// 列表快速滚动时关闭封面淡入，避免大量 UIView.transition 叠加掉帧
    var suppressFade = false

    private init() {
        let cfg = URLSessionConfiguration.default
        cfg.timeoutIntervalForRequest = 12
        cfg.timeoutIntervalForResource = 30
        cfg.httpMaximumConnectionsPerHost = 8
        cfg.waitsForConnectivity = false
        cfg.requestCachePolicy = .returnCacheDataElseLoad
        cfg.urlCache = URLCache(memoryCapacity: 40 * 1024 * 1024, diskCapacity: 200 * 1024 * 1024, diskPath: "mkimages")
        session = URLSession(configuration: cfg)
        cache.countLimit = 300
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

    private func cacheKey(_ url: String, maxPixel: CGFloat) -> String {
        "\(Int(maxPixel.rounded()))|\(url)"
    }

    /// 取消视图自己的订阅；同地址仍被其他视图或预取使用时，底层请求继续完成并进入缓存。
    func cancelLoad(for view: UIImageView) {
        cancel(view.loadTicket)
        view.loadTicket = nil
        view.loadToken = nil
    }

    func cancel(_ ticket: Ticket?) {
        guard let ticket = ticket, let running = inFlight[ticket.key] else { return }
        running.observers.removeValue(forKey: ticket.id)
        if running.observers.isEmpty {
            running.task?.cancel()
            inFlight.removeValue(forKey: ticket.key)
        }
    }

    func load(_ urlString: String, into view: UIImageView, maxPixel: CGFloat = 720,
              completion: ((Bool) -> Void)? = nil) {
        cancelLoad(for: view)
        let token = UUID().uuidString
        view.loadToken = token
        if urlString.isEmpty {
            view.loadKey = nil
            view.image = nil
            completion?(false)
            return
        }
        guard URL(string: urlString) != nil else {
            view.loadKey = nil
            view.image = nil
            completion?(false)
            return
        }
        let key = cacheKey(urlString, maxPixel: maxPixel)
        // 换了图片地址 / 尺寸（换歌 / 复用卡片）：先清掉上一张，避免继续显示旧封面
        let isNewTarget = view.loadKey != key
        view.loadKey = key
        if let hit = cache.object(forKey: key as NSString) {
            applyImage(hit, to: view, fade: isNewTarget)
            completion?(true)
            return
        }
        if isNewTarget { view.image = nil }
        view.loadTicket = subscribe(urlString, maxPixel: maxPixel, priority: URLSessionTask.highPriority) {
            [weak self, weak view] image in
            guard let self = self, let view = view,
                  view.loadKey == key, view.loadToken == token else { return }
            view.loadTicket = nil
            guard let image = image else {
                view.image = nil
                completion?(false)
                return
            }
            self.applyImage(image, to: view, fade: true)
            completion?(true)
        }
    }

    /// 相同 URL + 解码尺寸只发起一次网络请求；可视视图会把预取请求提升为高优先级。
    private func subscribe(_ urlString: String, maxPixel: CGFloat, priority: Float,
                           completion: @escaping (UIImage?) -> Void) -> Ticket? {
        let key = cacheKey(urlString, maxPixel: maxPixel)
        if let hit = cache.object(forKey: key as NSString) {
            completion(hit)
            return nil
        }
        guard let url = URL(string: urlString) else {
            completion(nil)
            return nil
        }
        let ticket = Ticket(key: key)
        if let running = inFlight[key] {
            running.observers[ticket.id] = completion
            running.task?.priority = max(running.task?.priority ?? priority, priority)
            return ticket
        }

        let running = InFlight()
        running.observers[ticket.id] = completion
        inFlight[key] = running
        var req = URLRequest(url: url)
        req.setValue("Mozilla/5.0", forHTTPHeaderField: "User-Agent")
        let task = session.dataTask(with: req) { [weak self, weak running] data, response, _ in
            let okStatus: Bool
            if let http = response as? HTTPURLResponse {
                okStatus = (200..<300).contains(http.statusCode)
            } else {
                okStatus = true
            }
            var decoded: UIImage?
            if okStatus, let data = data, data.count > 512 {
                // 直接让 ImageIO 解出目标尺寸，不再先完整解码原图再降采样。
                decoded = ImageLoader.downsample(data: data, maxPixel: maxPixel) ?? UIImage(data: data)
                let width = decoded?.size.width ?? 0
                let height = decoded?.size.height ?? 0
                if width <= 0 || height <= 0 { decoded = nil }
            }
            DispatchQueue.main.async {
                guard let self = self, let running = running else { return }
                self.finish(running, key: key, image: decoded)
            }
        }
        running.task = task
        task.priority = priority
        task.resume()
        return ticket
    }

    private func finish(_ running: InFlight, key: String, image: UIImage?) {
        // 最后一个订阅取消后可能已有同 key 新请求，旧请求的回调不能误收尾新请求。
        guard inFlight[key] === running else { return }
        inFlight.removeValue(forKey: key)
        if let image = image {
            let cost = Int(image.size.width * image.size.height * image.scale * image.scale * 4)
            cache.setObject(image, forKey: key as NSString, cost: cost)
        }
        let observers = running.observers.values
        running.observers.removeAll()
        for observer in observers { observer(image) }
    }

    /// 提前下载并解码即将出现的列表封面；返回的 Ticket 可在滚远后取消预取订阅。
    @discardableResult
    func prefetch(_ urlString: String, maxPixel: CGFloat = 240) -> Ticket? {
        subscribe(urlString, maxPixel: maxPixel, priority: URLSessionTask.lowPriority) { _ in }
    }

    /// 原始字节下载，与图片视图共用同一个会话和磁盘缓存（mkimages）。
    /// 锁屏 / AirPlay 的封面与播放页封面因此只下一次：播放页已经下过的 1024 封面，
    /// 这里直接从磁盘缓存命中，不再走一遍网络。
    /// 同一地址并发调用只发一个请求（播放页与锁屏往往在同一刻要同一张图）。
    func data(for urlString: String) async -> Data? {
        rawLock.lock()
        if let running = rawInFlight[urlString] {
            rawLock.unlock()
            return await running.value
        }
        let task = Task { [session] () -> Data? in
            guard let url = URL(string: urlString) else { return nil }
            var req = URLRequest(url: url)
            req.setValue("Mozilla/5.0", forHTTPHeaderField: "User-Agent")
            guard let (data, resp) = try? await session.data(for: req),
                  let http = resp as? HTTPURLResponse,
                  (200..<300).contains(http.statusCode),
                  data.count > 512 else { return nil }
            return data
        }
        rawInFlight[urlString] = task
        rawLock.unlock()
        let result = await task.value
        rawLock.lock()
        if rawInFlight[urlString] === task { rawInFlight[urlString] = nil }
        rawLock.unlock()
        return result
    }

    /// 新封面出现时做一下淡入，减少列表 / 播放页换图时的突兀感。
    private func applyImage(_ image: UIImage, to view: UIImageView, fade: Bool) {
        guard fade, !suppressFade, view.window != nil, UIView.areAnimationsEnabled else {
            view.image = image
            return
        }
        UIView.transition(with: view, duration: 0.24, options: [.transitionCrossDissolve, .allowUserInteraction]) {
            view.image = image
        }
    }

    /// 网络图片磁盘缓存占用（字节）
    var diskCacheBytes: Int {
        session.configuration.urlCache?.currentDiskUsage ?? 0
    }

    /// 清空内存与磁盘图片缓存
    func clearCache() {
        cache.removeAllObjects()
        session.configuration.urlCache?.removeAllCachedResponses()
    }

    func loadFile(_ path: String, into view: UIImageView, completion: ((Bool) -> Void)? = nil) {
        cancelLoad(for: view)
        let token = UUID().uuidString
        view.loadToken = token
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
                    guard view.loadKey == key, view.loadToken == token else { return }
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
                guard view.loadKey == key, view.loadToken == token else { return }
                self?.applyImage(decoded, to: view, fade: true)
                completion?(true)
            }
        }
    }
}

// MARK: - Lyrics

/// 歌词磁盘缓存：网络拉到的歌词按歌曲落盘，重进播放页 / 再次播放直接读取，弱网也能稳定出词。
enum LyricCache {
    static let dir: URL = {
        let fm = FileManager.default
        let c = fm.urls(for: .cachesDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("MingkangMusic/Lyrics", isDirectory: true)
        try? fm.createDirectory(at: c, withIntermediateDirectories: true)
        return c
    }()

    static func url(for song: Song) -> URL {
        let k = song.key
            .replacingOccurrences(of: ":", with: "_")
            .replacingOccurrences(of: "/", with: "_")
        return dir.appendingPathComponent(k + ".lrc")
    }

    static func read(_ song: Song) -> String {
        let u = url(for: song)
        guard let text = try? String(contentsOf: u, encoding: .utf8),
              !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return "" }
        // 刷新访问时间，供 15 天自动清理参考
        try? FileManager.default.setAttributes([.modificationDate: Date()], ofItemAtPath: u.path)
        return text
    }

    static func write(_ text: String, for song: Song) {
        guard !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return }
        try? text.write(to: url(for: song), atomically: true, encoding: .utf8)
    }
}

struct LyricLine {
    let ms: Int
    let text: String
    /// 同一时间戳下的翻译行（不参与当前行高亮与滚动定位）
    var isTranslation: Bool = false
}

/// 字符更偏中文（汉字 / 假名 / 谚文）还是拉丁字母
private func lyricLineScript(_ text: String) -> (cjk: Int, latin: Int) {
    var cjk = 0, latin = 0
    for scalar in text.unicodeScalars {
        let v = scalar.value
        if (0x4E00...0x9FFF).contains(v) || (0x3400...0x4DBF).contains(v)
            || (0x3040...0x30FF).contains(v) || (0xAC00...0xD7AF).contains(v) {
            cjk += 1
        } else if (0x41...0x5A).contains(v) || (0x61...0x7A).contains(v) {
            latin += 1
        }
    }
    return (cjk, latin)
}

func parseLrc(_ text: String, preferredCJK: Bool? = nil) -> [LyricLine] {
    var raw: [(ms: Int, text: String, order: Int)] = []
    let pattern = "\\[(\\d{1,2}):(\\d{2})(?:[.:](\\d{1,3}))?\\]"
    guard let regex = try? NSRegularExpression(pattern: pattern) else { return [] }
    var order = 0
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
            raw.append((min * 60000 + sec * 1000 + fracMs, content, order))
            order += 1
        }
    }
    // 稳定排序：同一时间戳下保持原文件顺序（原词在前、翻译在后）
    raw.sort { $0.ms != $1.ms ? $0.ms < $1.ms : $0.order < $1.order }
    if raw.isEmpty { return [] }

    // 按时间戳分组，识别双语歌词：一组多行时，与整首歌主语言一致的那行是原词，其余是翻译
    var groups: [[(ms: Int, text: String, order: Int)]] = []
    for item in raw {
        var merge = false
        if let last = groups.last, let first = last.first {
            if first.ms == item.ms {
                merge = true
            } else {
                // 极少数歌词源翻译行时间戳差几十毫秒：中英文字符集不同且时间很近也归为一组
                let d = abs(item.ms - first.ms)
                if d > 0 && d <= 60 {
                    let a = lyricLineScript(first.text), b = lyricLineScript(item.text)
                    let aCJK = a.cjk > a.latin, bCJK = b.cjk > b.latin
                    if aCJK != bCJK { merge = true }
                }
            }
        }
        if merge {
            var last = groups.removeLast()
            last.append(item)
            groups.append(last)
        } else {
            groups.append([item])
        }
    }
    // 原词语言：优先使用歌曲本身的标题 / 歌手判断（英文歌即使翻译行排在前面或时间戳更早，也仍然追踪英文原词）；
    // 无法判断时再退回按歌词首行语言统计。
    let preferCJK: Bool
    if let p = preferredCJK {
        preferCJK = p
    } else {
        var cjkFirst = 0, latinFirst = 0
        for g in groups {
            let head = g[0].text
            let sc = lyricLineScript(head)
            if sc.cjk > sc.latin { cjkFirst += 1 } else if sc.latin > 0 { latinFirst += 1 }
        }
        preferCJK = cjkFirst >= latinFirst && cjkFirst > 0
    }

    var out: [LyricLine] = []
    out.reserveCapacity(raw.count)
    for g in groups {
        if g.count == 1 {
            out.append(LyricLine(ms: g[0].ms, text: g[0].text))
            continue
        }
        // 选出原词：优先与整首歌主语言一致的那一行，否则取组内第一行
        var mainIdx = 0
        if preferCJK {
            if let i = g.firstIndex(where: { let s = lyricLineScript($0.text); return s.cjk > s.latin }) {
                mainIdx = i
            }
        } else {
            // 英文原词：选拉丁字母最多的一行（避免翻译行里混入英文单词时被误判）
            var bestLatin = -1
            for (i, item) in g.enumerated() {
                let s = lyricLineScript(item.text)
                let score = s.latin - s.cjk
                if score > bestLatin {
                    bestLatin = score
                    mainIdx = i
                }
            }
        }
        let mainMs = g[mainIdx].ms
        out.append(LyricLine(ms: mainMs, text: g[mainIdx].text))
        for (i, item) in g.enumerated() where i != mainIdx {
            // 同一组统一时间戳，保证输出按时间单调递增，光标定位不会落到翻译行
            out.append(LyricLine(ms: mainMs, text: item.text, isTranslation: true))
        }
    }
    return out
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
            // 波点接口内部已带重试；拿不到时换网易云同名版本
            if let l = try? await BodianAPI.lyric(song.id),
               !l.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                return l
            }
            if let twin = await neteaseTwin(for: song) {
                return await NeteaseAPI.lyric(id: twin.id, cookie: Store.shared.state.cookie)
            }
            return ""
        }
        return await NeteaseAPI.lyric(id: song.id, cookie: Store.shared.state.cookie)
    }

    /// 本地歌词文件 > 磁盘歌词缓存 > 网络；网络拿到的歌词顺手写进磁盘缓存。
    static func lyricForPlayback(_ song: Song) async -> String {
        if let lp = Store.shared.localLyricPath(for: song),
           let text = try? String(contentsOfFile: lp, encoding: .utf8),
           !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            return text
        }
        let cached = LyricCache.read(song)
        if !cached.isEmpty { return cached }
        let text = await lyricText(for: song)
        if !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            LyricCache.write(text, for: song)
            return text
        }
        return ""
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
        } else if size <= 240,
                  URL(string: c)?.host?.lowercased().contains("kuwo.cn") == true,
                  c.range(of: "/star/albumcover/[0-9]+/", options: .regularExpression) != nil {
            // 波点推荐接口同时提供 800px 与 240px：列表 / 迷你播放器只取 240px，
            // 避免为了 56pt 的显示尺寸下载约 6 倍体积的大图；播放页仍使用原始 800px。
            c = c.replacingOccurrences(of: "/star/albumcover/[0-9]+/", with: "/star/albumcover/240/",
                                       options: .regularExpression)
        }
        return c
    }

    static func coverURLString(for song: Song, size: Int) -> String {
        normalizeCoverURL(song.pic, size: size)
    }

    /// 56pt 列表封面在 3x 屏只需 168px；240px 已留有余量，避免按 720px 解码拖慢首屏。
    private static func imageDecodeSize(for coverSize: Int) -> CGFloat {
        CGFloat(max(240, min(720, coverSize * 2)))
    }

    /// 预取已有直链的封面；无直链的歌曲仍在进入列表时走原有解析与失败兜底流程。
    @discardableResult
    static func prefetchCover(for song: Song, size: Int = 120) -> ImageLoader.Ticket? {
        guard Store.shared.localArtPath(for: song) == nil else { return nil }
        let url = coverURLString(for: song, size: size)
        guard !url.isEmpty else { return nil }
        return ImageLoader.shared.prefetch(url, maxPixel: imageDecodeSize(for: size))
    }

    static func prefetchCovers(for songs: [Song], size: Int = 120) {
        for song in songs { prefetchCover(for: song, size: size) }
    }

    /// 绕过 song.pic 重新去接口要一次封面地址（旧缓存里封面地址失效/为空时兜底）。
    static func freshCoverUrl(for song: Song) async -> String {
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
        let decodeSize = imageDecodeSize(for: size)
        if !url.isEmpty {
            ImageLoader.shared.load(url, into: view, maxPixel: decodeSize) { ok in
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
                        ImageLoader.shared.load(alt, into: view, maxPixel: decodeSize) { ok in completion?(ok) }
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
                    ImageLoader.shared.load(norm, into: view, maxPixel: decodeSize) { ok in completion?(ok) }
                }
            }
        }
    }
}
