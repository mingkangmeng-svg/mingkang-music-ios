import Foundation

struct Settings: Codable {
    var quality: String = "exhigh"
    var downloadQuality: String = "standard"
    var mode: String = "order"
    var volume: Double = 0.8

    init() {}
    enum CodingKeys: String, CodingKey { case quality, downloadQuality, mode, volume }
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        quality = (try? c.decodeIfPresent(String.self, forKey: .quality)) ?? "exhigh"
        downloadQuality = (try? c.decodeIfPresent(String.self, forKey: .downloadQuality)) ?? "standard"
        mode = (try? c.decodeIfPresent(String.self, forKey: .mode)) ?? "order"
        volume = (try? c.decodeIfPresent(Double.self, forKey: .volume)) ?? 0.8
    }
}

struct BodianAccount: Codable {
    var uid: String = ""
    var token: String = ""
    var nick: String = ""
    var avatar: String = ""

    init() {}
    enum CodingKeys: String, CodingKey { case uid, token, nick, avatar }
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        uid = (try? c.decodeIfPresent(String.self, forKey: .uid)) ?? ""
        token = (try? c.decodeIfPresent(String.self, forKey: .token)) ?? ""
        nick = (try? c.decodeIfPresent(String.self, forKey: .nick)) ?? ""
        avatar = (try? c.decodeIfPresent(String.self, forKey: .avatar)) ?? ""
    }
}

struct NeteaseProfile: Codable {
    var nickname: String = ""
    var avatarUrl: String = ""
    var userId: String = ""

    init() {}
    enum CodingKeys: String, CodingKey { case nickname, avatarUrl, userId }
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        nickname = (try? c.decodeIfPresent(String.self, forKey: .nickname)) ?? ""
        avatarUrl = (try? c.decodeIfPresent(String.self, forKey: .avatarUrl)) ?? ""
        userId = (try? c.decodeIfPresent(String.self, forKey: .userId)) ?? ""
    }
}

struct AppState: Codable {
    var cookie: String = ""
    var profile: NeteaseProfile?
    var bodian: BodianAccount = BodianAccount()
    var settings: Settings = Settings()
    var favorites: [Song] = []
    var recent: [Song] = []
    var deviceId: String = ""
    var hotCache: [Song] = []
    var recentSearch: [String] = []

    init() {}
    enum CodingKeys: String, CodingKey {
        case cookie, profile, bodian, settings, favorites, recent, deviceId, hotCache, recentSearch
    }
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        cookie = (try? c.decodeIfPresent(String.self, forKey: .cookie)) ?? ""
        profile = try? c.decodeIfPresent(NeteaseProfile.self, forKey: .profile)
        bodian = (try? c.decodeIfPresent(BodianAccount.self, forKey: .bodian)) ?? BodianAccount()
        settings = (try? c.decodeIfPresent(Settings.self, forKey: .settings)) ?? Settings()
        favorites = (try? c.decodeIfPresent([Song].self, forKey: .favorites)) ?? []
        recent = (try? c.decodeIfPresent([Song].self, forKey: .recent)) ?? []
        deviceId = (try? c.decodeIfPresent(String.self, forKey: .deviceId)) ?? ""
        hotCache = (try? c.decodeIfPresent([Song].self, forKey: .hotCache)) ?? []
        recentSearch = (try? c.decodeIfPresent([String].self, forKey: .recentSearch)) ?? []
    }
}

final class Store {
    static let shared = Store()

    var state: AppState
    private let stateURL: URL
    let musicDir: URL

    private var localIndex: [String: Song] = [:]
    private(set) var localStems: Set<String> = []
    /// 收藏 key 集合：列表每次渲染都会按行查收藏状态，用集合避免 O(n) 扫描
    private var favKeySet: Set<String> = []

    private init() {
        let fm = FileManager.default
        let docs = fm.urls(for: .documentDirectory, in: .userDomainMask)[0]
        musicDir = docs.appendingPathComponent("Music", isDirectory: true)
        try? fm.createDirectory(at: musicDir, withIntermediateDirectories: true)
        let support = fm.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("MingkangMusic", isDirectory: true)
        try? fm.createDirectory(at: support, withIntermediateDirectories: true)
        stateURL = support.appendingPathComponent("state.json")
        if let d = try? Data(contentsOf: stateURL),
           let s = try? JSONDecoder().decode(AppState.self, from: d) {
            state = s
        } else {
            state = AppState()
        }
        if state.deviceId.isEmpty {
            state.deviceId = Store.randomHex(16)
        }
        repairAudioExtensions()
        loadLocalIndex()
        rebuildFavKeySet()
        refreshLocalStems()
        save()
    }

    /// 修复历史版本把无损 FLAC 等格式一律存成 .mp3 的文件：
    /// 扩展名和真实文件头不符时改成正确扩展名（索引是按 stem 存的，改名不影响元数据）。
    private func repairAudioExtensions() {
        let fm = FileManager.default
        guard let names = try? fm.contentsOfDirectory(atPath: musicDir.path) else { return }
        for n in names {
            let ext = (n as NSString).pathExtension.lowercased()
            guard AudioFormat.exts.contains(ext) else { continue }
            let src = musicDir.appendingPathComponent(n)
            guard let real = AudioFormat.sniff(path: src.path), real != ext else { continue }
            let stem = (n as NSString).deletingPathExtension
            let dst = musicDir.appendingPathComponent(stem + "." + real)
            if fm.fileExists(atPath: dst.path) {
                try? fm.removeItem(at: src)
            } else {
                try? fm.moveItem(at: src, to: dst)
            }
        }
    }

    static func randomHex(_ bytes: Int) -> String {
        var out = ""
        for _ in 0..<bytes { out += String(format: "%02x", Int.random(in: 0...255)) }
        return out
    }

    func save() {
        if let d = try? JSONEncoder().encode(state) {
            try? d.write(to: stateURL, options: .atomic)
        }
    }

    // MARK: account shortcuts

    var neteaseLoggedIn: Bool { !state.cookie.isEmpty }
    var bodianLoggedIn: Bool { !state.bodian.uid.isEmpty && !state.bodian.token.isEmpty }

    func logoutNetease() {
        state.cookie = ""
        state.profile = nil
        if let url = URL(string: "https://music.163.com"), let cookies = HTTPCookieStorage.shared.cookies(for: url) {
            for c in cookies { HTTPCookieStorage.shared.deleteCookie(c) }
        }
        save()
    }

    func logoutBodian() {
        state.bodian = BodianAccount()
        save()
    }

    // MARK: favorites / recent

    private func favKey(_ song: Song) -> String { "\(song.source):\(song.id)" }

    private func rebuildFavKeySet() {
        favKeySet = Set(state.favorites.map { favKey($0) })
    }

    func isFav(_ song: Song) -> Bool {
        favKeySet.contains(favKey(song))
    }

    @discardableResult
    func setFavorite(_ song: Song, on: Bool) -> Bool {
        let key = favKey(song)
        if on {
            if !state.favorites.contains(where: { $0.source == song.source && $0.id == song.id }) {
                state.favorites.insert(song, at: 0)
            }
            favKeySet.insert(key)
        } else {
            state.favorites.removeAll { $0.source == song.source && $0.id == song.id }
            favKeySet.remove(key)
        }
        save()
        postOnMain(.libraryChanged)
        postOnMain(.favoritesChanged)
        return on
    }

    func addRecent(_ song: Song) {
        var list = state.recent.filter { !($0.source == song.source && $0.id == song.id) }
        list.insert(song, at: 0)
        if list.count > 80 { list = Array(list.prefix(80)) }
        state.recent = list
        save()
    }

    func mergeFavorites(_ songs: [Song]) {
        var changed = false
        for s in songs {
            let k = favKey(s)
            if !favKeySet.contains(k) {
                state.favorites.append(s)
                favKeySet.insert(k)
                changed = true
            }
        }
        if changed {
            save()
            postOnMain(.libraryChanged)
            postOnMain(.favoritesChanged)
        }
    }

    // MARK: local index (musicDir/index.json)

    private var indexURL: URL { musicDir.appendingPathComponent("index.json") }

    private func loadLocalIndex() {
        if let d = try? Data(contentsOf: indexURL),
           let map = try? JSONDecoder().decode([String: Song].self, from: d) {
            localIndex = map
        }
    }

    private func saveIndex() {
        if let d = try? JSONEncoder().encode(localIndex) {
            try? d.write(to: indexURL, options: .atomic)
        }
    }

    func setLocalIndex(stem: String, song: Song) {
        var meta = song
        meta.file = nil
        meta.lyric = nil
        localIndex[stem] = meta
        saveIndex()
        refreshLocalStems()
    }

    func removeLocalIndex(stem: String) {
        localIndex.removeValue(forKey: stem)
        saveIndex()
        refreshLocalStems()
    }

    func refreshLocalStems() {
        let fm = FileManager.default
        guard let names = try? fm.contentsOfDirectory(atPath: musicDir.path) else {
            localStems = []
            return
        }
        let exts = ["mp3", "flac", "m4a", "wav", "ogg", "aac"]
        var stems = Set<String>()
        for n in names {
            let url = URL(fileURLWithPath: n)
            if exts.contains(url.pathExtension.lowercased()) && n != "index.json" {
                stems.insert(url.deletingPathExtension().lastPathComponent)
            }
        }
        localStems = stems
    }

    func artPath(forStem stem: String) -> String {
        musicDir.appendingPathComponent(stem + ".jpg").path
    }
    func lyricPath(forStem stem: String) -> String {
        musicDir.appendingPathComponent(stem + ".lrc").path
    }
    func audioPath(forStem stem: String) -> String {
        musicDir.appendingPathComponent(stem + ".mp3").path
    }
    func existingAudioPath(forStem stem: String) -> String? {
        let exts = ["mp3", "flac", "m4a", "wav", "ogg", "aac"]
        for e in exts {
            let p = musicDir.appendingPathComponent(stem + "." + e).path
            if FileManager.default.fileExists(atPath: p) { return p }
        }
        return nil
    }

    func isDownloaded(_ song: Song) -> Bool {
        if song.source == 2 { return true }
        return localStems.contains(song.fileStem)
    }

    func stem(for song: Song) -> String {
        if let f = song.file, !f.isEmpty {
            return URL(fileURLWithPath: f).deletingPathExtension().lastPathComponent
        }
        return song.fileStem
    }

    func localMeta(stem: String) -> Song? {
        localIndex[stem]
    }

    /// Local audio file path for any song whose stem exists on disk.
    func localAudioPath(for song: Song) -> String? {
        if let f = song.file, FileManager.default.fileExists(atPath: f) { return f }
        if song.source == 2 { return nil }
        return existingAudioPath(forStem: song.fileStem)
    }

    /// Cover path on disk if present (works for search results too, keyed by stem).
    func localArtPath(for song: Song) -> String? {
        let stem = song.fileStem
        if FileManager.default.fileExists(atPath: artPath(forStem: stem)) { return artPath(forStem: stem) }
        if let f = song.file {
            let s = URL(fileURLWithPath: f).deletingPathExtension().lastPathComponent
            let p = artPath(forStem: s)
            if FileManager.default.fileExists(atPath: p) { return p }
        }
        return nil
    }

    func localLyricPath(for song: Song) -> String? {
        if let l = song.lyric, FileManager.default.fileExists(atPath: l) { return l }
        let stem = song.fileStem
        if FileManager.default.fileExists(atPath: lyricPath(forStem: stem)) { return lyricPath(forStem: stem) }
        if let f = song.file {
            let s = URL(fileURLWithPath: f).deletingPathExtension().lastPathComponent
            let p = lyricPath(forStem: s)
            if FileManager.default.fileExists(atPath: p) { return p }
        }
        return nil
    }

    /// Scan the Music folder: files we have metadata for keep their original source/id,
    /// unknown files fall back to "title - artist" in the filename.
    func scanLocalSongs() -> [Song] {
        let fm = FileManager.default
        guard let names = try? fm.contentsOfDirectory(atPath: musicDir.path) else { return [] }
        let exts = ["mp3", "flac", "m4a", "wav", "ogg", "aac"]
        let audios = names.filter { exts.contains(URL(fileURLWithPath: $0).pathExtension.lowercased()) }.sorted()
        var out: [Song] = []
        for f in audios {
            let stem = (f as NSString).deletingPathExtension
            let full = musicDir.appendingPathComponent(f).path
            if var s = localIndex[stem] {
                s.file = full
                s.lyric = fm.fileExists(atPath: lyricPath(forStem: stem)) ? lyricPath(forStem: stem) : nil
                out.append(s)
            } else {
                let parts = stem.components(separatedBy: " - ")
                let name = parts.first ?? stem
                let artist = parts.count > 1 ? parts.dropFirst().joined(separator: " - ") : "未知歌手"
                out.append(Song(id: "local:" + stem, name: name.isEmpty ? stem : name, artist: artist,
                                album: "", pic: "", duration: 0, fee: 0, source: 2, file: full,
                                lyric: fm.fileExists(atPath: lyricPath(forStem: stem)) ? lyricPath(forStem: stem) : nil))
            }
        }
        return out
    }

    func totalLocalBytes(_ songs: [Song]) -> Int64 {
        var total: Int64 = 0
        for s in songs {
            if let f = s.file, let attrs = try? FileManager.default.attributesOfItem(atPath: f),
               let size = attrs[.size] as? NSNumber {
                total += size.int64Value
            }
        }
        return total
    }
}
