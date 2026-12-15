import UIKit

struct DownloadOutcome {
    let file: String
    let hasCover: Bool
    let hasLyric: Bool
}

/// Downloads audio + cover + lyric into Documents/Music (visible in the Files app),
/// fills missing artwork for older downloads, and removes local files on request.
final class DownloadManager {
    static let shared = DownloadManager()

    private var inFlight = Set<String>()
    private var downloadingAll = false
    private var repairing = false
    private var repairTried = Set<String>()

    private init() {}

    // MARK: validation

    func validImage(_ path: String) -> Bool {
        guard let attrs = try? FileManager.default.attributesOfItem(atPath: path),
              let size = attrs[.size] as? NSNumber, size.intValue > 1024 else { return false }
        guard let data = try? Data(contentsOf: URL(fileURLWithPath: path)) else { return false }
        return UIImage(data: data) != nil
    }

    func validLyric(_ path: String) -> Bool {
        guard let attrs = try? FileManager.default.attributesOfItem(atPath: path),
              let size = attrs[.size] as? NSNumber, size.intValue > 8 else { return false }
        return true
    }

    // MARK: single download

    func download(song: Song) async throws -> DownloadOutcome {
        let key = song.key
        if inFlight.contains(key) { throw HTTPError("这首正在下载") }
        inFlight.insert(key)
        defer { inFlight.remove(key) }

        let store = Store.shared
        let fm = FileManager.default
        let stem = song.fileStem
        let dir = store.musicDir
        try? fm.createDirectory(at: dir, withIntermediateDirectories: true)
        let coverFile = dir.appendingPathComponent(stem + ".jpg")
        let lyricFile = dir.appendingPathComponent(stem + ".lrc")

        let downloadQuality = store.state.settings.downloadQuality.isEmpty ? "standard" : store.state.settings.downloadQuality
        let url = try await Services.resolveUrl(for: song, level: downloadQuality)
        // 流式落盘：无损 FLAC 动辄 30-60MB，整首读进内存既慢又容易超时失败
        let tmpFile = dir.appendingPathComponent(stem + ".part")
        defer { try? fm.removeItem(at: tmpFile) }
        let resp = try await HTTP.downloadFile(url: url, headers: [:], to: tmpFile, timeout: 300)
        let size = ((try? fm.attributesOfItem(atPath: tmpFile.path))?[.size] as? NSNumber)?.intValue ?? 0
        if size < 10240 { throw HTTPError("音频下载失败") }
        let headData = AudioFormat.head(path: tmpFile.path, length: 64)
        // reject html error pages returned with status 200
        if let head = String(data: headData, encoding: .utf8)?.lowercased(),
           head.contains("<!doctype") || head.contains("<html") {
            throw HTTPError("音频下载失败")
        }
        // 按真实文件头决定扩展名：网易云无损返回的是 FLAC，存成 .mp3 会导致本地播放解析失败
        let contentType = resp.value(forHTTPHeaderField: "Content-Type") ?? ""
        let ext = AudioFormat.extensionFor(data: headData, contentType: contentType, url: url)
        let finalAudio = dir.appendingPathComponent(stem + "." + ext)
        for e in AudioFormat.exts where e != ext {
            let old = dir.appendingPathComponent(stem + "." + e)
            if fm.fileExists(atPath: old.path) { try? fm.removeItem(at: old) }
        }
        try? fm.removeItem(at: finalAudio)
        try fm.moveItem(at: tmpFile, to: finalAudio)
        let audioFile = finalAudio

        let pic = await Services.coverUrl(for: song)
        if !pic.isEmpty {
            var artUrl = pic
            if artUrl.hasPrefix("http://") { artUrl = "https://" + artUrl.dropFirst(7) }
            if artUrl.contains("music.126.net") {
                artUrl += (artUrl.contains("?") ? "&" : "?") + "param=500y500"
            }
            if let data = try? await HTTP.bytes(url: artUrl, headers: ["User-Agent": HTTP.UA], timeout: 25),
               data.count > 1024, UIImage(data: data) != nil {
                try? data.write(to: coverFile, options: .atomic)
            }
        }
        let lrc = await Services.lyricText(for: song)
        if !lrc.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            try? lrc.write(to: lyricFile, atomically: true, encoding: .utf8)
        }

        var meta = song
        if meta.pic.isEmpty { meta.pic = pic }
        meta.file = nil
        meta.lyric = nil
        let finalMeta = meta
        // 本地索引与状态都放在主线程改，避免和界面同时读写 Store 造成崩溃
        await MainActor.run {
            store.setLocalIndex(stem: stem, song: finalMeta)
            store.refreshLocalStems()
        }
        let outcome = DownloadOutcome(file: audioFile.path,
                                      hasCover: validImage(coverFile.path),
                                      hasLyric: validLyric(lyricFile.path))
        postOnMain(.libraryChanged)
        return outcome
    }

    // MARK: fill missing artwork / lyric

    /// Safe to call again: only fills what is missing. Used after download, and to repair
    /// songs that were saved before cover/lyric support existed.
    @discardableResult
    func saveCoverAndLyric(song: Song, stem: String? = nil) async -> Bool {
        let store = Store.shared
        let dir = store.musicDir
        let s = stem ?? store.stem(for: song)
        let coverPath = dir.appendingPathComponent(s + ".jpg").path
        let lyricPath = dir.appendingPathComponent(s + ".lrc").path
        var artOk = validImage(coverPath)
        var lrcOk = validLyric(lyricPath)
        if !artOk {
            let pic = await Services.coverUrl(for: song)
            if !pic.isEmpty {
                var artUrl = pic
                if artUrl.hasPrefix("http://") { artUrl = "https://" + artUrl.dropFirst(7) }
                if artUrl.contains("music.126.net") {
                    artUrl += (artUrl.contains("?") ? "&" : "?") + "param=500y500"
                }
                if let data = try? await HTTP.bytes(url: artUrl, headers: ["User-Agent": HTTP.UA], timeout: 25),
                   data.count > 1024, UIImage(data: data) != nil {
                    try? data.write(to: URL(fileURLWithPath: coverPath), options: .atomic)
                    artOk = true
                    if song.pic.isEmpty {
                        await MainActor.run {
                            if var meta = store.localMeta(stem: s) {
                                meta.pic = pic
                                store.setLocalIndex(stem: s, song: meta)
                            }
                        }
                    }
                }
            }
        }
        if !lrcOk {
            let text = await Services.lyricText(for: song)
            if !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                try? text.write(to: URL(fileURLWithPath: lyricPath), atomically: true, encoding: .utf8)
                lrcOk = validLyric(lyricPath)
            }
        }
        return artOk && lrcOk
    }

    /// Retries once per launch in the background for local songs lacking cover or lyric.
    func repairLocalArt() {
        if repairing { return }
        repairing = true
        Task {
            let songs = Store.shared.scanLocalSongs()
            var fixed = 0
            for s in songs {
                let stem = Store.shared.stem(for: s)
                if repairTried.contains(stem) { continue }
                if s.source == 2 { continue }
                let dir = Store.shared.musicDir
                let artPath = dir.appendingPathComponent(stem + ".jpg").path
                let lrcPath = dir.appendingPathComponent(stem + ".lrc").path
                if validImage(artPath) && validLyric(lrcPath) { continue }
                repairTried.insert(stem)
                if await saveCoverAndLyric(song: s, stem: stem) { fixed += 1 }
            }
            repairing = false
            if fixed > 0 {
                Store.shared.refreshLocalStems()
                Toast.show("已补齐 \(fixed) 首本地歌曲的封面与歌词")
                postOnMain(.libraryChanged)
            }
        }
    }

    // MARK: batch download (favourites)

    func downloadAll(_ list: [Song], progress: @escaping (String) -> Void) async -> (ok: Int, skip: Int, fail: Int) {
        if downloadingAll { progress("正在下载中"); return (0, 0, 0) }
        downloadingAll = true
        defer { downloadingAll = false }
        var ok = 0, skip = 0, fail = 0
        let store = Store.shared
        for (i, song) in list.enumerated() {
            let stem = song.fileStem
            if let existing = store.existingAudioPath(forStem: stem),
               let attrs = try? FileManager.default.attributesOfItem(atPath: existing),
               let size = attrs[.size] as? NSNumber, size.intValue > 100000 {
                let dir = store.musicDir
                if !validImage(dir.appendingPathComponent(stem + ".jpg").path) ||
                    !validLyric(dir.appendingPathComponent(stem + ".lrc").path) {
                    await saveCoverAndLyric(song: song, stem: stem)
                }
                skip += 1
                continue
            }
            do {
                let out = try await download(song: song)
                _ = out
                ok += 1
            } catch {
                fail += 1
            }
            let done = i + 1
            if done % 10 == 0 {
                await MainActor.run { progress("下载进度 \(done)/\(list.count)") }
            }
        }
        return (ok, skip, fail)
    }

    // MARK: delete

    @discardableResult
    func delete(song: Song) -> Int {
        let store = Store.shared
        let fm = FileManager.default
        let stem = store.stem(for: song)
        let dir = store.musicDir
        var paths: [String] = []
        if let f = song.file { paths.append(f) }
        if let existing = store.existingAudioPath(forStem: stem) { paths.append(existing) }
        paths.append(dir.appendingPathComponent(stem + ".jpg").path)
        paths.append(dir.appendingPathComponent(stem + ".lrc").path)
        paths.append(dir.appendingPathComponent(stem + ".mp3").path)
        var removed = 0
        var seen = Set<String>()
        for p in paths where !seen.contains(p) {
            seen.insert(p)
            if fm.fileExists(atPath: p) {
                if (try? fm.removeItem(atPath: p)) != nil { removed += 1 }
            }
        }
        store.removeLocalIndex(stem: stem)
        store.refreshLocalStems()
        postOnMain(.libraryChanged)
        return removed
    }

    func deleteAll() -> Int {
        let songs = Store.shared.scanLocalSongs()
        var count = 0
        for s in songs {
            _ = delete(song: s)
            count += 1
        }
        return count
    }
}

// MARK: - playback cache

/// 播放缓存管理。
/// - 音频缓存：无损音质 / 流式失败兜底时落盘的整首音频，保存在 Caches/MingkangMusic/PlayCache。
/// - 封面与接口缓存：ImageLoader / HTTP 的磁盘 URLCache 与内存缓存。
/// 已下载的歌曲位于 Documents/Music，不归这里管理，清除缓存与自动清理都不会触碰。
final class CacheManager {
    static let shared = CacheManager()
    /// 超过 15 天没有播放过的歌曲缓存会被自动清理
    static let expireInterval: TimeInterval = 15 * 24 * 3600
    /// 播放缓存总量上限（2GB）：超出后按最近访问时间淘汰最旧的缓存，避免无损歌曲越听越占空间
    static let maxAudioCacheBytes: Int64 = 2 * 1024 * 1024 * 1024
    private let autoCleanKey = "mk.cacheAutoCleanAt"
    private let autoCleanThrottle: TimeInterval = 6 * 3600

    let audioCacheDir: URL
    private let fm = FileManager.default

    private init() {
        let caches = fm.urls(for: .cachesDirectory, in: .userDomainMask)[0]
        audioCacheDir = caches.appendingPathComponent("MingkangMusic/PlayCache", isDirectory: true)
        try? fm.createDirectory(at: audioCacheDir, withIntermediateDirectories: true)
    }

    private var playTmpDir: URL {
        fm.temporaryDirectory.appendingPathComponent("mkplay", isDirectory: true)
    }

    // MARK: 音频缓存文件

    private func stem(for song: Song, level: String) -> String {
        let key = song.key
            .replacingOccurrences(of: ":", with: "_")
            .replacingOccurrences(of: "/", with: "_")
        return "\(key)_\(level)"
    }

    /// 命中缓存：返回缓存文件并刷新访问时间（作为「这首歌最近播放过」的依据）
    func cachedAudio(for song: Song, level: String) -> URL? {
        let prefix = stem(for: song, level: level) + "."
        guard let names = try? fm.contentsOfDirectory(atPath: audioCacheDir.path) else { return nil }
        for name in names where name.hasPrefix(prefix) && !name.hasSuffix(".part") {
            let url = audioCacheDir.appendingPathComponent(name)
            touch(url)
            return url
        }
        return nil
    }

    func cacheDestination(for song: Song, level: String, ext: String) -> URL {
        audioCacheDir.appendingPathComponent(stem(for: song, level: level) + "." + ext)
    }

    /// 同一首歌同音质保存新文件前，清掉扩展名不同的旧缓存，避免重复占用
    func removeOldAudio(for song: Song, level: String, keeping: URL) {
        let prefix = stem(for: song, level: level) + "."
        guard let names = try? fm.contentsOfDirectory(atPath: audioCacheDir.path) else { return }
        for name in names where name.hasPrefix(prefix) {
            let url = audioCacheDir.appendingPathComponent(name)
            if url.lastPathComponent != keeping.lastPathComponent {
                try? fm.removeItem(at: url)
            }
        }
    }

    private func touch(_ url: URL) {
        try? fm.setAttributes([.modificationDate: Date()], ofItemAtPath: url.path)
    }

    // MARK: 大小统计

    private func directoryBytes(_ dir: URL) -> Int64 {
        guard let en = fm.enumerator(at: dir, includingPropertiesForKeys: [.isRegularFileKey, .fileSizeKey],
                                     options: [.skipsHiddenFiles]) else { return 0 }
        var total: Int64 = 0
        for case let url as URL in en {
            let v = try? url.resourceValues(forKeys: [.isRegularFileKey, .fileSizeKey])
            if v?.isRegularFile == true { total += Int64(v?.fileSize ?? 0) }
        }
        return total
    }

    /// 可清理缓存总大小：音频缓存 + 播放临时文件 + 图片 / 接口磁盘缓存
    func totalCacheBytes() -> Int64 {
        var total = directoryBytes(audioCacheDir)
        total += directoryBytes(playTmpDir)
        total += directoryBytes(LyricCache.dir)
        total += Int64(HTTP.session.configuration.urlCache?.currentDiskUsage ?? 0)
        total += Int64(ImageLoader.shared.diskCacheBytes)
        return total
    }

    // MARK: 清除缓存

    private func removeFiles(in dir: URL, keeping keep: Set<String>) -> Int64 {
        guard let names = try? fm.contentsOfDirectory(atPath: dir.path) else { return 0 }
        var freed: Int64 = 0
        for name in names {
            let url = dir.appendingPathComponent(name)
            if keep.contains(url.path) { continue }
            let size = ((try? fm.attributesOfItem(atPath: url.path))?[.size] as? NSNumber)?.int64Value ?? 0
            if (try? fm.removeItem(at: url)) != nil { freed += size }
        }
        return freed
    }

    /// 清除全部缓存（跳过正在播放的缓存文件；已下载歌曲不受影响），返回释放的字节数。
    @discardableResult
    func clearAll(keeping playingPath: String? = nil) -> Int64 {
        let keep: Set<String> = playingPath.map { Set([$0]) } ?? []
        var freed = removeFiles(in: audioCacheDir, keeping: keep)
        freed += removeFiles(in: playTmpDir, keeping: keep)
        freed += removeFiles(in: LyricCache.dir, keeping: keep)
        let usage = Int64(HTTP.session.configuration.urlCache?.currentDiskUsage ?? 0)
            + Int64(ImageLoader.shared.diskCacheBytes)
        HTTP.session.configuration.urlCache?.removeAllCachedResponses()
        ImageLoader.shared.clearCache()
        freed += usage
        return freed
    }

    // MARK: 自动清理

    /// 自动清理超过 15 天没有播放过的歌曲缓存（按缓存文件最近访问时间判断），不清理已下载的歌曲。
    /// 清理完再按 2GB 上限淘汰最旧的整首音频缓存；启动 / 回到前台时调用，6 小时内只执行一次。
    func autoCleanExpiredIfNeeded(playingPath: String? = nil) {
        let defaults = UserDefaults.standard
        let now = Date()
        if let last = defaults.object(forKey: autoCleanKey) as? Date,
           now.timeIntervalSince(last) < autoCleanThrottle { return }
        defaults.set(now, forKey: autoCleanKey)
        let cutoff = now.addingTimeInterval(-CacheManager.expireInterval)
        let dirs = [audioCacheDir, playTmpDir, LyricCache.dir]
        let keepPath = playingPath
        DispatchQueue.global(qos: .utility).async { [weak self] in
            let fm = FileManager.default
            for dir in dirs {
                guard let names = try? fm.contentsOfDirectory(atPath: dir.path) else { continue }
                for name in names {
                    let url = dir.appendingPathComponent(name)
                    if let keepPath = keepPath, url.path == keepPath { continue }
                    guard let attrs = try? fm.attributesOfItem(atPath: url.path),
                          let modified = attrs[.modificationDate] as? Date else { continue }
                    if modified < cutoff {
                        try? fm.removeItem(at: url)
                    }
                }
            }
            self?.trimAudioCache(playingPath: playingPath)
        }
    }

    /// 新缓存落盘后调用：后台检查并淘汰超出上限的旧缓存。
    func trimAudioCacheIfNeeded(playingPath: String? = nil) {
        DispatchQueue.global(qos: .utility).async { [weak self] in
            self?.trimAudioCache(playingPath: playingPath)
        }
    }

    private func trimAudioCache(playingPath: String?) {
        guard let names = try? fm.contentsOfDirectory(atPath: audioCacheDir.path) else { return }
        var files: [(url: URL, size: Int64, date: Date)] = []
        var total: Int64 = 0
        for name in names where !name.hasSuffix(".part") {
            let url = audioCacheDir.appendingPathComponent(name)
            guard let attrs = try? fm.attributesOfItem(atPath: url.path) else { continue }
            let size = (attrs[.size] as? NSNumber)?.int64Value ?? 0
            let date = (attrs[.modificationDate] as? Date) ?? .distantPast
            files.append((url, size, date))
            total += size
        }
        guard total > CacheManager.maxAudioCacheBytes else { return }
        files.sort { $0.date < $1.date }
        for f in files {
            if total <= CacheManager.maxAudioCacheBytes { break }
            if let p = playingPath, f.url.path == p { continue }
            if (try? fm.removeItem(at: f.url)) != nil {
                total -= f.size
            }
        }
    }
}
