import Foundation

struct PlaylistInfo {
    var id: String
    var name: String
    var cover: String
    var count: Int
    var songs: [Song] = []
}

/// NetEase Cloud Music endpoints (public API first, weapi as the fallback), ported from netease.js.
enum NeteaseAPI {
    static let BASE = "https://music.163.com"

    static func search(_ keyword: String, limit: Int = 30) async throws -> [Song] {
        let url = BASE + "/api/cloudsearch/pc?s=" + urlEnc(keyword) + "&type=1&offset=0&limit=\(limit)"
        do {
            let j = try await HTTP.json(url: url)
            let songs = j.dict("result").arr("songs")
            return normList(songs)
        } catch {
            // fall back to the web endpoint through weapi
            if let res = try? await Weapi.post("/weapi/cloudsearch/get/web",
                                                ["s": keyword, "type": 1, "limit": limit, "offset": 0, "total": true],
                                                cookie: nil) {
                let songs = res.json.dict("result").arr("songs")
                return normList(songs)
            }
            throw error
        }
    }

    private static func normList(_ items: [[String: Any]]) -> [Song] {
        var out: [Song] = []
        var seen = Set<String>()
        for it in items {
            let s = Song.netease(it)
            if s.id.isEmpty || s.id == "0" || seen.contains(s.id) { continue }
            seen.insert(s.id)
            out.append(s)
        }
        return out
    }

    static func hotSearch() async -> [String] {
        if let j = try? await HTTP.json(url: BASE + "/api/search/hot?type=1111") {
            let data = j.dict("data").isEmpty ? j.dict("result") : j.dict("data")
            var list = data.arr("hotSearchList")
            if list.isEmpty { list = data.arr("hots") }
            var words: [String] = []
            for x in list {
                var w = x.str("searchWord")
                if w.isEmpty { w = x.str("first") }
                if !w.isEmpty && !words.contains(w) { words.append(w) }
            }
            if !words.isEmpty { return Array(words.prefix(15)) }
        }
        if let res = try? await Weapi.post("/weapi/search/hot", ["type": 1111], cookie: nil) {
            let data = res.json.dict("data")
            let list = data.arr("hotSearchList").isEmpty ? res.json.arr("hots") : data.arr("hotSearchList")
            var words: [String] = []
            for x in list {
                let w = x.str("searchWord").isEmpty ? x.str("first") : x.str("searchWord")
                if !w.isEmpty && !words.contains(w) { words.append(w) }
            }
            return Array(words.prefix(15))
        }
        return []
    }

    static func playlist(id: String) async throws -> PlaylistInfo {
        let j = try await HTTP.json(url: BASE + "/api/playlist/detail?id=" + urlEnc(id))
        var p = j.dict("playlist")
        if p.isEmpty { p = j.dict("result") }
        let name = p.str("name").isEmpty ? "歌单" : p.str("name")
        var cover = p.str("coverImgUrl")
        if cover.isEmpty { cover = p.str("picUrl") }
        if cover.hasPrefix("http://") { cover = "https://" + cover.dropFirst(7) }
        let songs = normList(p.arr("tracks"))
        return PlaylistInfo(id: p.str("id").isEmpty ? id : p.str("id"), name: name, cover: cover, count: songs.count, songs: songs)
    }

    // helper returning songs together with the playlist info
    static func playlistSongs(id: String) async throws -> (info: PlaylistInfo, songs: [Song]) {
        let j = try await HTTP.json(url: BASE + "/api/playlist/detail?id=" + urlEnc(id))
        var p = j.dict("playlist")
        if p.isEmpty { p = j.dict("result") }
        let name = p.str("name").isEmpty ? "歌单" : p.str("name")
        var cover = p.str("coverImgUrl")
        if cover.isEmpty { cover = p.str("picUrl") }
        if cover.hasPrefix("http://") { cover = "https://" + cover.dropFirst(7) }
        let songs = normList(p.arr("tracks"))
        return (PlaylistInfo(id: id, name: name, cover: cover, count: songs.count, songs: songs), songs)
    }

    static func hotChart(limit: Int = 100) async throws -> [Song] {
        let r = try await playlistSongs(id: "3778678")
        return Array(r.songs.prefix(limit))
    }

    static func dailySongs(cookie: String) async throws -> [Song] {
        let res = try await Weapi.post("/weapi/v1/discovery/recommend/songs", [:], cookie: cookie)
        let data = res.json.dict("data")
        var list = data.arr("dailySongs")
        if list.isEmpty { list = res.json.arr("recommend") }
        return normList(list)
    }

    static func songDetail(ids: [String], cookie: String = "") async throws -> [Song] {
        if ids.isEmpty { return [] }
        let jsonIds = "[" + ids.map { "\"\($0)\"" }.joined(separator: ",") + "]"
        // 新版批量详情走 weapi/v3/song/detail（旧版 /api/song/detail 现在经常返回空列表）
        let cItems = ids.map { id -> String in
            return Int64(id) != nil ? "{\"id\":\(id)}" : "{\"id\":\"\(id)\"}"
        }.joined(separator: ",")
        let payload: [String: Any] = ["c": "[" + cItems + "]", "ids": jsonIds]
        if let res = try? await Weapi.post("/weapi/v3/song/detail", payload,
                                            cookie: cookie.isEmpty ? nil : cookie) {
            let songs = res.json.arr("songs")
            if !songs.isEmpty { return normList(songs) }
        }
        let j = try await HTTP.json(url: BASE + "/api/song/detail?ids=" + urlEnc(jsonIds))
        return normList(j.arr("songs"))
    }

    static func songUrl(id: String, cookie: String, level: String) async -> String {
        // level 与转码格式要匹配：无损必须让接口返回 flac，否则拿到的还是普通 mp3 或直接为空；
        // 请求的音质没有权限/没有资源时逐级往下降，避免整首歌直接播不了
        let levels = ["lossless", "exhigh", "higher", "standard"]
        let start = levels.firstIndex(of: level) ?? 2
        for lv in levels[start...] {
            let payload: [String: Any] = ["ids": "[\(id)]", "level": lv, "encodeType": lv == "lossless" ? "flac" : "mp3"]
            if let res = try? await Weapi.post("/weapi/song/enhance/player/url/v1", payload,
                                                cookie: cookie.isEmpty ? nil : cookie) {
                let data = res.json.arr("data")
                if let first = data.first {
                    let u = first.str("url")
                    if !u.isEmpty { return u.replacingOccurrences(of: "http://", with: "https://") }
                }
            }
        }
        return "https://music.163.com/song/media/outer/url?id=\(id).mp3"
    }

    /// 合并原词与翻译歌词（同时间戳分组由 parseLrc 处理）
    private static func mergedLyric(_ j: [String: Any]) -> String {
        let lrc = j.dict("lrc").str("lyric")
        let mainText = lrc.trimmingCharacters(in: .whitespacesAndNewlines)
        if mainText.isEmpty { return "" }
        let trans = j.dict("tlyric").str("lyric")
        if trans.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { return lrc }
        return lrc + "\n" + trans
    }

    static func lyric(id: String, cookie: String) async -> String {
        var headers: [String: String] = [:]
        if !cookie.isEmpty { headers["Cookie"] = cookie }
        // 带上 os=pc 与 rv=-1，部分歌曲必须带登录 Cookie 才返回完整歌词
        let url = BASE + "/api/song/lyric?os=pc&id=\(id)&lv=-1&kv=-1&tv=-1&rv=-1"
        if let j = try? await HTTP.json(url: url, headers: headers) {
            let text = mergedLyric(j)
            if !text.isEmpty { return text }
        }
        if let res = try? await Weapi.post("/weapi/song/lyric",
                                           ["id": id, "lv": -1, "kv": -1, "tv": -1, "rv": -1],
                                           cookie: cookie.isEmpty ? nil : cookie) {
            let text = mergedLyric(res.json)
            if !text.isEmpty { return text }
        }
        return ""
    }

    static func account(cookie: String) async -> NeteaseProfile? {
        guard let res = try? await Weapi.post("/weapi/nuser/account/get", [:], cookie: cookie) else { return nil }
        let p = res.json.dict("profile").isEmpty ? res.json.dict("account") : res.json.dict("profile")
        if p.isEmpty { return nil }
        var prof = NeteaseProfile()
        prof.nickname = p.str("nickname")
        prof.avatarUrl = p.str("avatarUrl")
        let uid = p.int64("userId") > 0 ? p.int64("userId") : p.int64("id")
        prof.userId = uid > 0 ? String(uid) : ""
        return prof
    }

    static func likeSong(id: String, like: Bool, cookie: String) async throws -> Bool {
        guard !cookie.isEmpty else { throw HTTPError("需要登录") }
        let res = try await Weapi.post("/weapi/song/like",
                                       ["trackId": id, "songid": id, "alg": "itembased", "time": "3",
                                        "like": like ? "true" : "false"], cookie: cookie)
        return res.json.int("code") == 200
    }

    private static func parseIds(_ any: Any?) -> [String] {
        if let arr = any as? [Any] {
            return arr.compactMap { item -> String? in
                if let n = item as? NSNumber { return n.stringValue }
                if let s = item as? String, !s.isEmpty { return s }
                return nil
            }
        }
        if let s = any as? String, !s.isEmpty {
            return s.split(separator: ",").map { String($0).trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
        }
        return []
    }

    /// 兜底：通过「我喜欢的音乐」歌单拿喜欢歌曲 id（部分账号 like/get 会返回空）
    private static func likedIdsViaPlaylist(uid: String, cookie: String) async -> [String] {
        var playlistId = ""
        if let res = try? await Weapi.post("/weapi/user/playlist",
                                            ["uid": uid, "limit": 100, "offset": 0, "includeVideo": true],
                                            cookie: cookie) {
            for p in res.json.arr("playlist") {
                let name = p.str("name")
                if p.int("specialType") == 5 || name == "我喜欢的音乐" || name == "喜欢的音乐" {
                    playlistId = p.str("id")
                    break
                }
            }
        }
        guard !playlistId.isEmpty else { return [] }
        guard let detail = try? await Weapi.post("/weapi/v6/playlist/detail",
                                                  ["id": playlistId, "n": 100000, "s": 8, "offset": 0, "limit": 1000],
                                                  cookie: cookie) else { return [] }
        let pl = detail.json.dict("playlist")
        let trackIds = pl.arr("trackIds")
        var ids = trackIds.compactMap { item -> String? in
            let id = item.str("id")
            return id.isEmpty ? nil : id
        }
        if ids.isEmpty {
            ids = pl.arr("tracks").compactMap { item -> String? in
                let id = item.str("id")
                return id.isEmpty ? nil : id
            }
        }
        return ids
    }

    /// 登录账号「喜欢的音乐」全部歌曲：先取 id 列表，再分批补全歌曲详情（单批 50 首）。
    static func likedSongs(uid: String, cookie: String) async -> [Song] {
        guard !uid.isEmpty, !cookie.isEmpty else { return [] }
        var ids: [String] = []
        if let res = try? await Weapi.post("/weapi/song/like/get", ["uid": uid], cookie: cookie) {
            ids = parseIds(res.json["ids"])
            if ids.isEmpty { ids = parseIds(res.json.dict("data")["ids"]) }
        }
        if ids.isEmpty {
            ids = await likedIdsViaPlaylist(uid: uid, cookie: cookie)
        }
        guard !ids.isEmpty else { return [] }
        var out: [Song] = []
        var idx = 0
        while idx < ids.count {
            let chunk = Array(ids[idx..<min(idx + 50, ids.count)])
            if let songs = try? await songDetail(ids: chunk, cookie: cookie) {
                out.append(contentsOf: songs)
            }
            idx += 50
        }
        return out
    }

    static func userPlaylists(uid: String, cookie: String) async throws -> [PlaylistInfo] {
        let res = try await Weapi.post("/weapi/user/playlist",
                                       ["uid": uid, "limit": 100, "offset": 0, "includeVideo": true], cookie: cookie)
        var out: [PlaylistInfo] = []
        for p in res.json.arr("playlist") {
            var cover = p.str("coverImgUrl")
            if cover.hasPrefix("http://") { cover = "https://" + cover.dropFirst(7) }
            out.append(PlaylistInfo(id: p.str("id"), name: p.str("name"),
                                    cover: cover, count: p.int("trackCount")))
        }
        return out
    }

    static func qrKey() async throws -> String {
        let res = try await Weapi.post("/weapi/login/qrcode/unikey", ["type": 1], cookie: nil)
        let key = res.json.str("unikey")
        if key.isEmpty { throw HTTPError("二维码获取失败") }
        return key
    }

    static func qrCheck(_ key: String) async -> (code: Int, cookie: String, message: String) {
        guard let res = try? await Weapi.post("/weapi/login/qrcode/client/login", ["key": key, "type": 1], cookie: nil) else {
            return (0, "", "")
        }
        var ck = res.setCookie
        if !ck.contains("MUSIC_U") { ck = Weapi.cookiesForMusic() }
        return (res.json.int("code"), ck, res.json.str("message"))
    }

    /// SMS captcha; returns true when the server accepted it.
    static func sendCaptcha(phone: String) async throws -> Bool {
        let res = try await Weapi.post("/weapi/sms/captcha/sent", ["cellphone": phone, "ctcode": "86"], cookie: nil)
        if res.json["data"] is Bool, (res.json["data"] as? Bool) == true { return true }
        if let n = res.json["data"] as? NSNumber, n.boolValue { return true }
        return res.json.int("code") == 200
    }

    /// Login with sms code or password. Stores the cookie jar and returns the profile on success.
    static func cellphoneLogin(phone: String, captcha: String?, password: String?) async throws -> (cookie: String, profile: NeteaseProfile?) {
        var payload: [String: Any] = ["phone": phone, "countrycode": "86", "rememberLogin": "true"]
        if let c = captcha { payload["captcha"] = c; payload["ctcode"] = "86" }
        if let p = password { payload["password"] = md5Hex(p) }
        let res = try await Weapi.post("/weapi/login/cellphone", payload, cookie: nil)
        let code = res.json.int("code")
        var cookie = res.setCookie
        if !cookie.contains("MUSIC_U") { cookie = Weapi.cookiesForMusic() }
        if code == 200 && cookie.contains("MUSIC_U") {
            var prof: NeteaseProfile?
            let pj = res.json.dict("profile")
            if !pj.isEmpty {
                var p = NeteaseProfile()
                p.nickname = pj.str("nickname")
                p.avatarUrl = pj.str("avatarUrl")
                let uid = pj.int64("userId")
                p.userId = uid > 0 ? String(uid) : ""
                prof = p
            }
            let message = res.json.str("message").isEmpty ? res.json.str("msg") : res.json.str("message")
            if prof == nil { prof = await account(cookie: cookie) }
            _ = message
            return (cookie, prof)
        }
        let msg = res.json.str("message").isEmpty ? res.json.str("msg") : res.json.str("message")
        throw HTTPError(msg.isEmpty ? "登录失败" : msg)
    }
}
