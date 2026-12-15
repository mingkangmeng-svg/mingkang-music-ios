import Foundation

/// Bodian (Kuwo protocol) endpoints, ported from Bodian.java / bodian.js.
enum BodianAPI {
    static let API_HOST = "bd-api.kuwo.cn"
    static let LYRIC_HOST = "mlyric.kuwo.cn"

    struct AuthState {
        var deviceId: String
        var uid: String
        var token: String
    }

    static func currentState() -> AuthState {
        let s = Store.shared.state
        return AuthState(deviceId: s.deviceId, uid: s.bodian.uid, token: s.bodian.token)
    }

    // MARK: encoding / signing

    private static func enc(_ s: String) -> String {
        urlEnc(s).replacingOccurrences(of: "%7E", with: "~").replacingOccurrences(of: "*", with: "%2A")
    }

    private static func queryString(_ pairs: [(String, String)]) -> String {
        pairs.map { enc($0.0) + "=" + enc($0.1) }.joined(separator: "&")
    }

    private static func sign(_ path: String, _ pairs: [(String, String)], _ body: String) -> String {
        let query = queryString(pairs)
        let chars = query.filter { $0.isASCII && ($0.isLetter || $0.isNumber) }.sorted()
        var seed = "kuwotest" + String(chars)
        if !body.isEmpty { seed += md5Hex(body + "kuwotest") }
        return md5Hex(seed + path)
    }

    // MARK: core request

    static func call(_ host: String, _ path: String, params: [(String, String)] = [],
                     body: [String: Any]? = nil, method: String = "GET", signed: Bool,
                     anonymous: Bool = false, state: AuthState? = nil,
                     timeout: TimeInterval = 15) async throws -> [String: Any] {
        let st = state ?? currentState()
        var q = params
        q.append(("uid", anonymous ? "-1" : (st.uid.isEmpty ? "-1" : st.uid)))
        q.append(("token", anonymous ? "" : st.token))
        var bodyText = ""
        if let b = body, let d = try? JSONSerialization.data(withJSONObject: b, options: []),
           let t = String(data: d, encoding: .utf8) {
            bodyText = t
        }
        if signed {
            let ts = String(Int64(Date().timeIntervalSince1970 * 1000))
            q.append(("timestamp", ts))
            let sg = sign(path, q, bodyText)
            q.append(("sign", sg))
        }
        // GET 不带 body（签名仍然按原来的 body 文本计算）：HTTP 规范不允许 GET 有请求体，
        // 安卓端的网络库也不会发，带上反而可能被服务端或网关拒绝
        let url = "https://" + host + path + "?" + queryString(q)
        var headers: [String: String] = [
            "User-Agent": "Dart/3.3 (dart:io)",
            "plat": "win",
            "channel": "W1",
            "ver": "1.1.7",
            "svrver": "13",
            "api-ver": "application/json",
            "brand": "Windows",
            "net": "wifi",
            "devid": st.deviceId,
            "qimei36": st.deviceId,
            "Content-Type": "application/json",
        ]
        if !anonymous && !st.uid.isEmpty && !st.token.isEmpty {
            headers["uid"] = st.uid
            headers["token"] = st.token
        }
        let (d, resp) = try await HTTP.data(url: url, method: method, headers: headers,
                                            body: (bodyText.isEmpty || method == "GET") ? nil : bodyText.data(using: .utf8), timeout: timeout)
        if resp.statusCode >= 400 { throw HTTPError("HTTP \(resp.statusCode)") }
        guard let j = try? JSONSerialization.jsonObject(with: d) as? [String: Any] else {
            throw HTTPError("Bodian 响应无法解析")
        }
        let code = j.int("code")
        if code != 200 {
            let msg = j.str("msg")
            throw HTTPError("Bodian \(code) " + msg)
        }
        return j
    }

    private static func normList(_ items: [[String: Any]]) -> [Song] {
        var out: [Song] = []
        var seen = Set<String>()
        for it in items {
            let s = Song.bodian(it)
            if s.id.isEmpty || s.id == "0" || seen.contains(s.id) { continue }
            seen.insert(s.id)
            out.append(s)
        }
        return out
    }

    // MARK: endpoints

    static func search(_ keyword: String, limit: Int = 30) async throws -> [Song] {
        let j = try await call(API_HOST, "/api/search/music/list",
                               params: [("keyword", keyword), ("correct", "1"), ("pn", "0"), ("rn", String(limit))],
                               method: "GET", signed: false)
        let data = j.dict("data")
        var list = data.arr("resultList")
        if list.isEmpty { list = data.arr("list") }
        return normList(list)
    }

    /// 波点推荐接口单次只返回 6 首左右，且每次请求返回的歌曲不同。
    /// 首页一次要推 30 首：小并发分批请求（并发过高时服务端会返回同一批），
    /// 按批次顺序合并去重，凑满 `count` 首即止。
    /// 每收到一批结果就通过 `onProgress` 立刻交给界面先展示，不必等凑满 30 首；
    /// 整体设有总时限（每波最多 4 秒、总共最多 8 秒），超时就用已经拿到的歌。
    static func recommend(count: Int = 30,
                          onProgress: (@MainActor ([Song]) -> Void)? = nil) async throws -> [Song] {
        let batchSize = 4
        let maxWaves = 5
        let deadline = ProcessInfo.processInfo.systemUptime + 8.0
        var collected: [Song] = []
        var seen = Set<String>()
        var anySuccess = false
        var reported = 0

        for wave in 0..<maxWaves {
            if collected.count >= count { break }
            if Task.isCancelled { throw CancellationError() }
            let left = deadline - ProcessInfo.processInfo.systemUptime
            if wave > 0 && left < 1.0 { break }

            let waveBudget = max(1.0, min(4.0, left))
            let requestTimeout = max(1.0, min(3.2, waveBudget - 0.4))
            let waveNs = UInt64(waveBudget * 1_000_000_000)

            var okThisWave = 0
            var addedThisWave = 0

            await withTaskGroup(of: (Int, [Song]?).self) { group in
                for i in 0..<batchSize {
                    group.addTask { () -> (Int, [Song]?) in
                        do {
                            let songs = try await BodianAPI.recommendOnce(timeout: requestTimeout)
                            return (i, songs)
                        } catch {
                            return (i, nil)
                        }
                    }
                }
                // 兜底计时器：到点结束本波并取消还没回来的请求，避免个别慢请求拖住整页
                group.addTask {
                    try? await Task.sleep(nanoseconds: waveNs)
                    return (-1, nil)
                }
                var got = 0
                for await item in group {
                    if item.0 < 0 { break }
                    got += 1
                    if let songs = item.1 {
                        okThisWave += 1
                        anySuccess = true
                        for s in songs {
                            let k = seenKey(s)
                            if seen.contains(k) { continue }
                            seen.insert(k)
                            collected.append(s)
                            addedThisWave += 1
                            if collected.count >= count { break }
                        }
                        // 结果到一批就先推给界面，首屏只等最快的那一个请求
                        if collected.count > reported {
                            reported = collected.count
                            if let cb = onProgress {
                                await cb(Array(collected.prefix(count)))
                            }
                        }
                    }
                    if got >= batchSize || collected.count >= count { break }
                }
            }

            if okThisWave == 0 {
                // 第一波就全部失败说明没网 / 接口不可用，直接抛出交给上层走本地推荐
                if wave == 0 { throw HTTPError("波点推荐获取失败") }
                break
            }
            // 整波都是重复歌曲（短时缓存）：稍等一下再取下一波
            if addedThisWave == 0 {
                try? await Task.sleep(nanoseconds: 200_000_000)
            }
        }
        guard anySuccess, !collected.isEmpty else { throw HTTPError("波点推荐获取失败") }
        return Array(collected.prefix(count))
    }

    private static func recommendOnce(timeout: TimeInterval = 10) async throws -> [Song] {
        let j = try await call(API_HOST, "/api/service/music/recommendList", method: "GET",
                               signed: false, timeout: timeout)
        if let arr = j["data"] as? [[String: Any]] { return normList(arr) }
        let d = j.dict("data")
        var list = d.arr("list")
        if list.isEmpty { list = d.arr("resultList") }
        if list.isEmpty { list = d.arr("musicList") }
        return normList(list)
    }

    static func audioUrl(_ id: String, preferHigh: Bool = true) async throws -> String {
        try await audioUrlInfo(id, preferHigh: preferHigh).url
    }

    /// trial = true 表示只拿到试听片段（status 3），调用方可以优先换别的来源。
    static func audioUrlInfo(_ id: String, preferHigh: Bool = true) async throws -> (url: String, trial: Bool) {
        let right = try await call(API_HOST, "/api/play/music/v2/checkRight",
                                   params: [("musicId", id), ("freeSign", "")],
                                   body: ["musicId": id, "freeSign": ""], method: "GET", signed: true)
        let r = right.dict("data")
        let status = (r["status"] as? NSNumber)?.intValue ?? (r["status"] as? Int ?? -1)
        if status == 3 {
            let aud = r.dict("audition")
            let u = aud.str("https").isEmpty ? aud.str("url") : aud.str("https")
            if !u.isEmpty { return (u, true) }
            throw HTTPError("波点：仅提供试听")
        }
        // status 7 / -1 以前直接放弃；有些歌这个状态下 audioUrl 仍能取到地址，所以照样试一次
        let blocked = status == 7 || status == -1
        let st = currentState()
        var lastErr: Error?
        // 波点音质锁死在最低档（128k mp3），不再请求 320k：文件小、CDN 响应稳定
        _ = preferHigh
        let candidates = [("mp3", "128kmp3")]
        for (format, br) in candidates {
            do {
                let body: [String: Any] = ["devId": st.deviceId, "musicId": id, "format": format, "br": br, "freeSign": ""]
                let j = try await call(API_HOST, "/api/play/music/v2/audioUrl",
                                       params: [("devId", st.deviceId), ("musicId", id), ("format", format),
                                                ("br", br), ("freeSign", "")],
                                       body: body, method: "GET", signed: true)
                let a = j.dict("data")
                let u = a.str("audioHttpsUrl").isEmpty ? a.str("audioUrl") : a.str("audioHttpsUrl")
                if !u.isEmpty { return (u, false) }
            } catch let e as HTTPError {
                lastErr = e
            }
        }
        if blocked { throw HTTPError("波点：这首歌暂无版权或需要会员") }
        throw lastErr ?? HTTPError("波点：没有可播放地址")
    }

    static func lyric(_ id: String) async throws -> String {
        let query = "type=lyric&req=2&lrcx=1&rid=\(id)&songname=&artist=&corp=kuwo&fromchannel=bodian"
        let q = Data(query.utf8).base64EncodedString()
        var lastError: Error?
        for attempt in 0..<2 {
            do {
                let j = try await call(LYRIC_HOST, "/mobi.s", params: [("f", "bodian"), ("q", q)],
                                       method: "GET", signed: false)
                let content = j.dict("data").str("content")
                if content.isEmpty { return "" }
                guard let data = Data(base64Encoded: content), let text = String(data: data, encoding: .utf8) else { return "" }
                let stripped = text.replacingOccurrences(of: "<-?\\d+,-?\\d+>", with: "", options: .regularExpression)
                let out = stripped.replacingOccurrences(of: "\\[kuwo:[^\\]]*\\]", with: "", options: .regularExpression)
                if !out.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { return out }
                if attempt == 0 { try? await Task.sleep(nanoseconds: 320_000_000) }
            } catch {
                lastError = error
                if attempt == 0 { try? await Task.sleep(nanoseconds: 320_000_000) }
            }
        }
        if let e = lastError { throw e }
        return ""
    }

    static func qrKey() async throws -> String {
        let j = try await call(API_HOST, "/api/ucenter/login/qrCode", method: "GET", signed: true, anonymous: true)
        let key = j.dict("data").str("qrCode")
        if key.isEmpty { throw HTTPError("波点二维码获取失败") }
        return key
    }

    static func qrStatus(_ key: String) async throws -> Int {
        let j = try await call(API_HOST, "/api/ucenter/login/qrCodeStatus", params: [("qrCode", key)],
                               method: "GET", signed: true, anonymous: true)
        let d = j.dict("data")
        if let n = d["status"] as? NSNumber { return n.intValue }
        if let n = d["status"] as? Int { return n }
        return -1
    }

    static func loginWithQr(_ key: String) async throws -> BodianAccount {
        let j = try await call(API_HOST, "/api/ucenter/users/login", body: ["authType": 10, "qrCode": key],
                               method: "POST", signed: true, anonymous: true)
        let data = j.dict("data")
        let user = data.dict("userInfo").isEmpty ? data.dict("user") : data.dict("userInfo")
        var uid = data.str("uid").isEmpty ? data.str("id") : data.str("uid")
        if uid.isEmpty || uid == "0" {
            uid = user.str("uid").isEmpty ? user.str("id") : user.str("uid")
        }
        let token = data.str("token")
        if uid.isEmpty || uid == "0" || token.isEmpty { throw HTTPError("波点登录信息不完整") }
        return BodianAccount(uid: uid, token: token, nick: user.str("nickname"), avatar: user.str("headImg"))
    }

    static func likedSongs() async throws -> [Song] {
        let st = currentState()
        if st.uid.isEmpty || st.token.isEmpty { return [] }
        let fond = try await call(API_HOST, "/api/service/playlist/fond",
                                  params: [("userId", st.uid), ("fromUid", st.uid)],
                                  method: "GET", signed: false)
        let pid = fond.dict("data").str("id")
        if pid.isEmpty || pid == "0" { return [] }
        var all: [[String: Any]] = []
        for pn in 1...20 {
            let j = try await call(API_HOST, "/api/service/playlist/\(pid)/musicList",
                                   params: [("source", "5"), ("pn", String(pn)), ("rn", "100")],
                                   method: "GET", signed: false)
            let list = j.dict("data").arr("list")
            if list.isEmpty { break }
            all.append(contentsOf: list)
            if list.count < 100 { break }
        }
        return normList(all)
    }
}

// convenience initialiser for BodianAccount with memberwise arguments
extension BodianAccount {
    init(uid: String, token: String, nick: String, avatar: String) {
        self.init()
        self.uid = uid
        self.token = token
        self.nick = nick
        self.avatar = avatar
    }
}
