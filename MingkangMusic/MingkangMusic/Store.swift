import Foundation
import Security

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
    /// 首页「每日推荐」当天缓存：网易云日推每天只换一次，取到后落盘，
    /// 当天重新打开 App / 从后台回来都直接用这一份，不再发请求。
    var dailyCache: [Song] = []
    /// 缓存对应的推荐日（北京时间 6:00 换新），与 dailyCache 配套
    var dailyCacheDay: String = ""
    /// 缓存来源：0 网易云每日推荐 / 1 波点兜底 / 2 本地离线兜底
    var dailyCacheSource: Int = -1
    /// 当天是否已经尝试过网易云每日推荐（无论成功与否）。
    /// 接口失败退回兜底后不再反复重试，保证一天最多只请求一次。
    var dailyNeteaseTriedDay: String = ""

    init() {}
    enum CodingKeys: String, CodingKey {
        case cookie, profile, bodian, settings, favorites, recent, deviceId, hotCache, recentSearch
        case dailyCache, dailyCacheDay, dailyCacheSource, dailyNeteaseTriedDay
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
        dailyCache = (try? c.decodeIfPresent([Song].self, forKey: .dailyCache)) ?? []
        dailyCacheDay = (try? c.decodeIfPresent(String.self, forKey: .dailyCacheDay)) ?? ""
        dailyCacheSource = (try? c.decodeIfPresent(Int.self, forKey: .dailyCacheSource)) ?? -1
        dailyNeteaseTriedDay = (try? c.decodeIfPresent(String.self, forKey: .dailyNeteaseTriedDay)) ?? ""
    }
}

/// 账号凭据只存 Keychain，不写入 state.json 明文。
enum KeychainStore {
    private static let service = "com.mingkang.music.credentials"

    static func set(_ value: String, for key: String) {
        guard let data = value.data(using: .utf8) else { return }
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: key,
        ]
        SecItemDelete(query as CFDictionary)
        var add = query
        add[kSecValueData as String] = data
        add[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
        SecItemAdd(add as CFDictionary, nil)
    }

    static func string(for key: String) -> String? {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: key,
            kSecReturnData as String: true,
            kSecMatchLimit as String: kSecMatchLimitOne,
        ]
        var result: AnyObject?
        let status = SecItemCopyMatching(query as CFDictionary, &result)
        guard status == errSecSuccess, let data = result as? Data else { return nil }
        return String(data: data, encoding: .utf8)
    }

    static func delete(_ key: String) {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: key,
        ]
        SecItemDelete(query as CFDictionary)
    }
}

final class Store {
    static let shared = Store()

    var state: AppState
    private let stateURL: URL
    let musicDir: URL
    private let saveQueue = DispatchQueue(label: "com.mingkang.music.store.save", qos: .utility)
    private let saveLock = NSLock()
    private var pendingSave: DispatchWorkItem?
    private var lastSavedCookie = ""
    private var lastSavedToken = ""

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
        // 旧版本把 cookie / token 明文存在 state.json：启动时读出来迁移到 Keychain，磁盘文件不再保留凭据
        let diskCookie = state.cookie
        let diskToken = state.bodian.token
        let keyCookie = KeychainStore.string(for: "netease_cookie") ?? ""
        let keyToken = KeychainStore.string(for: "bodian_token") ?? ""
        if keyCookie.isEmpty, !diskCookie.isEmpty { KeychainStore.set(diskCookie, for: "netease_cookie") }
        if keyToken.isEmpty, !diskToken.isEmpty { KeychainStore.set(diskToken, for: "bodian_token") }
        state.cookie = keyCookie.isEmpty ? diskCookie : keyCookie
        state.bodian.token = keyToken.isEmpty ? diskToken : keyToken
        lastSavedCookie = state.cookie
        lastSavedToken = state.bodian.token
        if state.deviceId.isEmpty {
            state.deviceId = Store.randomHex(16)
        }
        repairAudioExtensions()
        loadLocalIndex()
        rebuildFavKeySet()
        refreshLocalStems()
        writePersistedState()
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

    // MARK: daily recommendation

    /// 推荐日 key：网易云每日推荐每天早上 6:00（北京时间）换新，
    /// 所以以「北京时间当天 6:00」为分界——6:00 之前仍算前一天的推荐。
    /// 用它判断缓存是否还有效，保证一天只刷新一次。
    static func dailyDayKey(now: Date = Date()) -> String {
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = TimeZone(identifier: "Asia/Shanghai") ?? .current
        let shifted = now.addingTimeInterval(-6 * 3600)
        let c = cal.dateComponents([.year, .month, .day], from: shifted)
        return String(format: "%04d-%02d-%02d", c.year ?? 0, c.month ?? 0, c.day ?? 0)
    }

    /// 写入磁盘的状态副本不包含 cookie / token（它们保存在 Keychain）。
    private func persistedState() -> AppState {
        var copy = state
        copy.cookie = ""
        copy.bodian.token = ""
        return copy
    }

    private func encodedPersistedState() -> Data? {
        try? JSONEncoder().encode(persistedState())
    }

    private func writePersistedState() {
        guard let d = encodedPersistedState() else { return }
        try? d.write(to: stateURL, options: .atomic)
    }

    /// 凭据有变化时才访问 Keychain；退出登录会清空对应条目。
    private func syncSecrets() {
        let cookie = state.cookie
        if cookie != lastSavedCookie {
            if cookie.isEmpty { KeychainStore.delete("netease_cookie") }
            else { KeychainStore.set(cookie, for: "netease_cookie") }
            lastSavedCookie = cookie
        }
        let token = state.bodian.token
        if token != lastSavedToken {
            if token.isEmpty { KeychainStore.delete("bodian_token") }
            else { KeychainStore.set(token, for: "bodian_token") }
            lastSavedToken = token
        }
    }

    /// 防抖合并写：连续收藏 / 最近播放只编码一次，并在后台串行队列落盘，不阻塞主线程。
    func save() {
        syncSecrets()
        guard let d = encodedPersistedState() else { return }
        let url = stateURL
        let work = DispatchWorkItem { try? d.write(to: url, options: .atomic) }
        saveLock.lock()
        pendingSave?.cancel()
        pendingSave = work
        saveLock.unlock()
        saveQueue.asyncAfter(deadline: .now() + 0.35, execute: work)
    }

    /// 退到后台时立刻把待写入状态落盘，避免 0.35 秒防抖窗口内被系统挂起。
    func flush() {
        syncSecrets()
        let data = encodedPersistedState()
        saveLock.lock()
        pendingSave?.cancel()
        pendingSave = nil
        saveLock.unlock()
        saveQueue.sync {
            guard let d = data else { return }
            try? d.write(to: stateURL, options: .atomic)
        }
    }

    // MARK: account shortcuts

    var neteaseLoggedIn: Bool { !state.cookie.isEmpty }
    var bodianLoggedIn: Bool { !state.bodian.uid.isEmpty && !state.bodian.token.isEmpty }

    /// 当天是否已经取过推荐：缓存非空且推荐日没变（跨过北京时间 6:00 才算换新）。
    var dailyCacheIsFresh: Bool {
        !state.dailyCache.isEmpty && state.dailyCacheDay == Store.dailyDayKey()
    }

    /// 当天是否已经尝试过网易云每日推荐（成功或失败都算）。
    /// 接口失败退回兜底后当天不再重试，保证一天最多只请求一次网易云日推。
    var dailyNeteaseTriedToday: Bool {
        state.dailyNeteaseTriedDay == Store.dailyDayKey()
    }

    /// 是否需要重新取一次每日推荐：缓存过期 / 为空才重取。
    /// 缓存有效时一律沿用——网易云日推一天只换一次，兜底结果当天也不再重试。
    var dailyNeedsRefresh: Bool {
        !dailyCacheIsFresh
    }

    /// 缓存本身有效、但来源是兜底（波点 / 本地）、现在已登录网易云，
    /// 且当天还没试过网易云日推：该把兜底结果升级成网易云当天的每日推荐。
    var dailyNeedsUpgrade: Bool {
        dailyCacheIsFresh && state.dailyCacheSource != 0
            && neteaseLoggedIn && !dailyNeteaseTriedToday
    }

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
            let identity = seenKey(song)
            if let idx = state.favorites.firstIndex(where: { seenKey($0) == identity }) {
                // 同一首歌已经收藏过（另一个平台的版本）：如果新的是网易云而旧的是波点，换成网易云版本
                let existing = state.favorites[idx]
                if existing.source != 0 && song.source == 0 {
                    state.favorites[idx] = song
                    rebuildFavKeySet()
                }
            } else {
                state.favorites.insert(song, at: 0)
                favKeySet.insert(key)
            }
        } else {
            let identity = seenKey(song)
            // 取消收藏时把两个平台里的同一首歌一起移除，避免取消后另一个平台的副本又出现
            state.favorites.removeAll {
                ($0.source == song.source && $0.id == song.id) || seenKey($0) == identity
            }
            rebuildFavKeySet()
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
            if favKeySet.contains(k) { continue }
            let identity = seenKey(s)
            if let idx = state.favorites.firstIndex(where: { seenKey($0) == identity }) {
                // 网易云和波点有同一首歌时只留一首，且优先网易云版本
                if state.favorites[idx].source != 0 && s.source == 0 {
                    state.favorites[idx] = s
                    rebuildFavKeySet()
                    changed = true
                }
                continue
            }
            state.favorites.append(s)
            favKeySet.insert(k)
            changed = true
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
