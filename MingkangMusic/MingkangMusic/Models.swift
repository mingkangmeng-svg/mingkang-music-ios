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
func seenKey(_ s: Song) -> String {
    (s.name.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()) + "|" +
    (s.artist.trimmingCharacters(in: .whitespacesAndNewlines).lowercased())
}
func dedupeSongs(_ list: [Song]) -> [Song] {
    var seen = Set<String>()
    var out: [Song] = []
    for s in list {
        let k = seenKey(s)
        if seen.contains(k) { continue }
        seen.insert(k)
        out.append(s)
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
