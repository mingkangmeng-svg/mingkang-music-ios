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
        let resp = try await HTTP.downloadFile(url: url, headers: ["User-Agent": HTTP.UA], to: tmpFile, timeout: 300)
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
