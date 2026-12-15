import Foundation

// MARK: - Helpers

extension Dictionary where Key == String, Value == Any {
    func str(_ k: String) -> String {
        if let v = self[k] as? String { return v }
        if let v = self[k] as? NSNumber { return v.stringValue }
        return ""
    }
    func int(_ k: String) -> Int {
        if let v = self[k] as? Int { return v }
        if let v = self[k] as? NSNumber { return v.intValue }
        if let v = self[k] as? String { return Int(v) ?? 0 }
        return 0
    }
    func int64(_ k: String) -> Int64 {
        if let v = self[k] as? Int64 { return v }
        if let v = self[k] as? Int { return Int64(v) }
        if let v = self[k] as? NSNumber { return v.int64Value }
        if let v = self[k] as? String { return Int64(v) ?? 0 }
        return 0
    }
    func dict(_ k: String) -> [String: Any] {
        if let v = self[k] as? [String: Any] { return v }
        return [:]
    }
    func arr(_ k: String) -> [[String: Any]] {
        if let v = self[k] as? [[String: Any]] { return v }
        return []
    }
    func anyArr(_ k: String) -> [Any] {
        if let v = self[k] as? [Any] { return v }
        return []
    }
    func bool(_ k: String) -> Bool {
        if let v = self[k] as? Bool { return v }
        if let v = self[k] as? NSNumber { return v.boolValue }
        return false
    }
}

func sanitize(_ raw: String) -> String {
    let bad = CharacterSet(charactersIn: "\\/:*?\"<>|")
    var s = raw.components(separatedBy: bad).joined(separator: "_")
    s = s.replacingOccurrences(of: "\\s+", with: " ", options: .regularExpression)
    s = s.trimmingCharacters(in: .whitespacesAndNewlines)
    if s.count > 90 { s = String(s.prefix(90)) }
    return s.isEmpty ? "未命名" : s
}

func fmtTime(_ sec: Double) -> String {
    let t = (sec.isFinite && sec > 0) ? sec : 0
    let m = Int(t) / 60
    let s = Int(t) % 60
    return String(format: "%d:%02d", m, s)
}

func formatMB(_ bytes: Int64) -> String {
    String(format: "%.1f MB", Double(bytes) / 1048576.0)
}

// MARK: - Song / Account models

struct Song: Codable, Equatable {
    var id: String
    var name: String
    var artist: String
    var album: String
    var pic: String
    var duration: Int64      // milliseconds
    var fee: Int             // 1 = VIP badge
    var source: Int          // 0 NetEase, 1 Bodian, 2 local file only
    var file: String?        // absolute local audio path (not persisted for downloads)
    var lyric: String?       // absolute local lyric path (not persisted for downloads)

    init(id: String, name: String, artist: String = "", album: String = "", pic: String = "",
         duration: Int64 = 0, fee: Int = 0, source: Int = 0, file: String? = nil, lyric: String? = nil) {
        self.id = id
        self.name = name
        self.artist = artist
        self.album = album
        self.pic = pic
        self.duration = duration
        self.fee = fee
        self.source = source
        self.file = file
        self.lyric = lyric
    }

    var key: String { "\(source):\(id)" }
    var fileStem: String { sanitize(name) + " - " + sanitize(artist.isEmpty ? "未知歌手" : artist) }
    var sourceTag: String { source == 1 ? "波点" : "" }
    var subtitle: String {
        let a = artist.isEmpty ? "未知歌手" : artist
        var s = source == 1 ? "波点 · " + a : a
        if !album.isEmpty { s += " · " + album }
        return s
    }

    var durationMs: Int64 {
        if duration > 0 { return duration }
        return 0
    }

    static func netease(_ o: [String: Any]) -> Song {
        var artist = ""
        let ar = o.arr("ar").isEmpty ? o.arr("artists") : o.arr("ar")
        artist = ar.compactMap { $0.str("name") }.joined(separator: " / ")
        if artist.isEmpty { artist = o.str("artist") }
        let al = o.dict("al").isEmpty ? o.dict("album") : o.dict("al")
        var pic = al.str("picUrl")
        if pic.isEmpty { pic = al.str("pic") }
        if pic.hasPrefix("http://") { pic = "https://" + pic.dropFirst(7) }
        let dur = o.int64("dt") > 0 ? o.int64("dt") : o.int64("duration")
        return Song(id: String(o.int64("id")), name: o.str("name"), artist: artist,
                    album: al.str("name"), pic: pic, duration: dur, fee: o.int("fee"), source: 0)
    }

    static func bodian(_ o: [String: Any]) -> Song {
        var idVal = o.str("rid")
        if idVal.isEmpty { idVal = o.str("musicId") }
        if idVal.isEmpty { idVal = o.str("id") }
        var artist = ""
        if let s = o["artist"] as? String { artist = s }
        else if let list = o["artist"] as? [[String: Any]] {
            artist = list.compactMap { $0.str("name") }.joined(separator: " / ")
        } else if let list = o["artists"] as? [[String: Any]] {
            artist = list.compactMap { $0.str("name") }.joined(separator: " / ")
        }
        var name = o.str("name")
        if name.isEmpty { name = o.str("songName") }
        if name.isEmpty { name = o.str("title") }
        var album = o.str("album")
        if album.isEmpty { album = o.str("albumName") }
        var pic = o.str("pic")
        if pic.isEmpty { pic = o.str("albumpic") }
        if pic.isEmpty { pic = o.str("albumPic") }
        if pic.isEmpty { pic = o.str("albumPic120") }
        if pic.hasPrefix("http://") { pic = "https://" + pic.dropFirst(7) }
        var dur = o.int64("duration") > 0 ? o.int64("duration") : o.int64("dt")
        if dur < 10000 { dur *= 1000 }
        var fee = 0
        if let pay = o["payInfo"] as? [String: Any], let ft = pay["feeType"] as? [String: Any] {
            if ft.str("vip") == "1" { fee = 1 }
        }
        return Song(id: idVal, name: name, artist: artist, album: album, pic: pic,
                    duration: dur, fee: fee, source: 1)
    }
}

func songKey(_ s: Song) -> String { s.key }

// MARK: - 去重（跨平台合并同名歌曲，优先保留网易云版本）

private func dedupeFold(_ raw: String) -> String {
    raw.folding(options: [.caseInsensitive, .diacriticInsensitive, .widthInsensitive], locale: nil)
}

private func dedupeAlnum(_ raw: String) -> String {
    let folded = dedupeFold(raw)
    return String(folded.unicodeScalars.filter { CharacterSet.alphanumerics.contains($0) })
}

/// 版本标记：现场 / remix 等属于不同版本，不能互相去重
private func dedupeVersionTags(_ raw: String) -> String {
    let t = dedupeFold(raw)
    let table: [(String, [String])] = [
        ("live", ["live", "现场", "演唱会", "unplugged"]),
        ("remix", ["remix", "混音", "dj", "改编", "串烧"]),
        ("cover", ["cover", "翻唱", "弹唱", "钢琴版", "吉他版"]),
        ("instrumental", ["instrumental", "伴奏", "纯音乐", "karaoke"]),
        ("demo", ["demo"]),
        ("acoustic", ["acoustic", "不插电"]),
    ]
    var tags: [String] = []
    for (name, words) in table where words.contains(where: { t.contains($0) }) {
        tags.append(name)
    }
    return tags.joined(separator: "+")
}

private let dedupeBracketRegexes: [NSRegularExpression] = {
    let patterns = ["（[^）]*）", "\\([^)]*\\)", "\\[[^\\]]*\\]", "【[^】]*】"]
    return patterns.compactMap { try? NSRegularExpression(pattern: $0) }
}()

/// 去掉括号里的补充说明（如「(电影主题曲)」「(feat. xxx)」），但保留表示版本的括号内容
private func dedupeStripDecoration(_ raw: String) -> String {
    var text = raw
    for re in dedupeBracketRegexes {
        let ns = text as NSString
        let matches = re.matches(in: text, range: NSRange(location: 0, length: ns.length))
        if matches.isEmpty { continue }
        var out = ""
        var last = 0
        for m in matches {
            let inner = ns.substring(with: m.range)
            let keep = !dedupeVersionTags(inner).isEmpty || inner.lowercased().contains("version")
            if keep { continue }
            out += ns.substring(with: NSRange(location: last, length: m.range.location - last))
            last = m.range.location + m.range.length
        }
        if last < ns.length {
            out += ns.substring(with: NSRange(location: last, length: ns.length - last))
        }
        text = out
    }
    // 去掉 feat. / ft. / with / prod. 之后的合作说明（要求前面有空格，避免误伤 "With You" 这类歌名）
    if let r = text.range(of: "(?i)\\s+(?:feat\\.?|ft\\.?|with|prod\\.?)\\s+.*$", options: .regularExpression) {
        text.removeSubrange(r)
    }
    return text
}

private func dedupeTitleKey(_ raw: String) -> String {
    let base = dedupeAlnum(dedupeStripDecoration(raw))
    let tags = dedupeVersionTags(raw)
    return tags.isEmpty ? base : base + "#" + tags
}

private func dedupeArtistTokens(_ raw: String) -> [String] {
    var s = dedupeFold(raw)
    if let r = s.range(of: "(?i)\\s+(?:feat\\.?|ft\\.?|with)\\s+.*$", options: .regularExpression) {
        s.removeSubrange(r)
    }
    let seps = CharacterSet(charactersIn: "/,、&;；×|")
    return s.components(separatedBy: seps)
        .map { dedupeAlnum($0) }
        .filter { !$0.isEmpty }
}

func seenKey(_ s: Song) -> String {
    dedupeTitleKey(s.name) + "|" + dedupeArtistTokens(s.artist).sorted().joined(separator: "/")
}

/// 宽松键：只取第一歌手（合唱歌曲在不同平台可能只标一个歌手）
func dedupeLooseKey(_ s: Song) -> String {
    dedupeTitleKey(s.name) + "|" + (dedupeArtistTokens(s.artist).first ?? "")
}

/// 同一首歌重复时保留哪一条：网易云优先，其次是本地文件，最后是波点
private func dedupePriority(_ s: Song) -> Int {
    switch s.source {
    case 0: return 0
    case 2: return 1
    default: return 2
    }
}

func dedupeSongs(_ list: [Song]) -> [Song] {
    var out: [Song] = []
    var strictIndex: [String: Int] = [:]
    var looseIndex: [String: Int] = [:]
    for s in list {
        let key = seenKey(s)
        let loose = dedupeLooseKey(s)
        if let idx = strictIndex[key] ?? looseIndex[loose] {
            // 重复项：如果新来的是网易云（或优先级更高），替换掉先出现的那一条；
            // 输出位置仍保持在第一次出现的地方，列表顺序不乱跳。
            if dedupePriority(s) < dedupePriority(out[idx]) {
                out[idx] = s
            }
            strictIndex[key] = idx
            looseIndex[loose] = idx
            continue
        }
        let idx = out.count
        out.append(s)
        strictIndex[key] = idx
        looseIndex[loose] = idx
    }
    return out
}

let NON_ORIGINAL_WORDS = ["cover", "翻唱", "remix", "混音", "改编", "伴奏", "instrumental", "纯音乐",
                          "live", "现场", "演唱会", "dj", "弹唱", "哼唱", "demo", "钢琴版", "吉他版", "dancing"]
func looksOriginal(_ s: Song) -> Bool {
    let t = (s.name + " " + s.album).lowercased()
    return !NON_ORIGINAL_WORDS.contains { t.contains($0) }
}
/// Originals first, then covers; inside each tier the two sources alternate.
func mergeSearch(_ net: [Song], _ bd: [Song]) -> [Song] {
    var out: [Song] = []
    for orig in [true, false] {
        let x = net.filter { looksOriginal($0) == orig }
        let y = bd.filter { looksOriginal($0) == orig }
        let n = max(x.count, y.count)
        for i in 0..<max(n, 0) {
            if i < x.count { out.append(x[i]) }
            if i < y.count { out.append(y[i]) }
        }
    }
    return out
}

// MARK: - Quality / mode

enum Quality: String, CaseIterable {
    case standard, higher, exhigh, lossless
    var title: String {
        switch self {
        case .standard: return "标准 128k"
        case .higher: return "较高 192k"
        case .exhigh: return "极高 320k"
        case .lossless: return "无损 FLAC"
        }
    }
    var playDesc: String {
        switch self {
        case .standard: return "标准 128k · 最省流量"
        case .higher: return "较高 192k"
        case .exhigh: return "极高 320k"
        case .lossless: return "无损 FLAC · SVIP"
        }
    }
    var downloadDesc: String {
        switch self {
        case .standard: return "标准 128k · 最省空间"
        case .higher: return "较高 192k"
        case .exhigh: return "极高 320k"
        case .lossless: return "无损 FLAC · 最大"
        }
    }
    static func name(_ raw: String) -> String { (Quality(rawValue: raw) ?? .exhigh).title }
}

enum PlayMode: String, CaseIterable {
    case order, shuffle, one
    var title: String {
        switch self {
        case .order: return "顺序播放"
        case .shuffle: return "随机播放"
        case .one: return "单曲循环"
        }
    }
    var sub: String {
        switch self {
        case .order: return "按列表顺序，播完自动下一首"
        case .shuffle: return "随机挑选下一首"
        case .one: return "一直重复当前这首"
        }
    }
    static func name(_ raw: String) -> String { (PlayMode(rawValue: raw) ?? .order).title }
}

// MARK: - Audio file format

/// 通过文件头判断真实音频格式。
/// 下载接口在「无损」时返回的是 FLAC 流，过去一律存成 .mp3，AVPlayer 按扩展名解析就会失败
/// （表现就是无损/大体积音频点了播不出来），这里统一识别后按正确扩展名落盘。
enum AudioFormat {
    static let exts = ["mp3", "flac", "m4a", "wav", "ogg", "aac"]

    static func head(path: String, length: Int = 16) -> Data {
        guard let fh = FileHandle(forReadingAtPath: path) else { return Data() }
        defer { try? fh.close() }
        return fh.readData(ofLength: length)
    }

    /// 只根据文件头识别；无法判断时返回 nil。
    static func sniff(data: Data) -> String? {
        let b = [UInt8](data)
        func at(_ i: Int) -> UInt8 { i < b.count ? b[i] : 0 }
        guard b.count >= 4 else { return nil }
        if b[0] == 0x66, b[1] == 0x4C, b[2] == 0x61, b[3] == 0x43 { return "flac" } // fLaC
        if b[0] == 0x4F, b[1] == 0x67, b[2] == 0x67, b[3] == 0x53 { return "ogg" }  // OggS
        if b.count >= 12, b[0] == 0x52, b[1] == 0x49, b[2] == 0x46, b[3] == 0x46,
           b[8] == 0x57, b[9] == 0x41, b[10] == 0x56, b[11] == 0x45 { return "wav" } // RIFF..WAVE
        if b.count >= 8, b[4] == 0x66, b[5] == 0x74, b[6] == 0x79, b[7] == 0x70 { return "m4a" } // ....ftyp
        if b[0] == 0x49, b[1] == 0x44, b[2] == 0x33 { return "mp3" } // ID3
        if b[0] == 0xFF, (b[1] & 0xE0) == 0xE0 {
            return (b[1] & 0x06) == 0 ? "aac" : "mp3" // ADTS AAC 的 layer 位为 00
        }
        return nil
    }

    static func sniff(path: String) -> String? {
        sniff(data: head(path: path))
    }

    static func extensionFor(data: Data, contentType: String = "", url: String = "") -> String {
        if let s = sniff(data: data) { return s }
        let ct = contentType.lowercased()
        if ct.contains("flac") { return "flac" }
        if ct.contains("mpeg") || ct.contains("mp3") { return "mp3" }
        if ct.contains("mp4") || ct.contains("m4a") || ct.contains("aac") { return "m4a" }
        if ct.contains("ogg") { return "ogg" }
        if ct.contains("wav") { return "wav" }
        let ext = URL(string: url)?.pathExtension.lowercased() ?? ""
        if exts.contains(ext) { return ext }
        return "mp3"
    }
}
