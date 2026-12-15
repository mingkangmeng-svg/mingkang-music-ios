import Foundation

struct HTTPError: LocalizedError {
    let message: String
    init(_ m: String) { self.message = m }
    var errorDescription: String? { message }
}

struct TransientHTTPError: Error { let message: String }

func urlEnc(_ s: String) -> String {
    var cs = CharacterSet.alphanumerics
    cs.insert(charactersIn: "-._~")
    return s.addingPercentEncoding(withAllowedCharacters: cs) ?? s
}

enum HTTP {
    static let UA = "Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/120.0.0.0 Safari/537.36"
    static let mobileUA = "Mozilla/5.0"

    /// 专用会话：复用连接、限制单主机并发、启用磁盘缓存；比 URLSession.shared 更稳。
    static let session: URLSession = {
        let cfg = URLSessionConfiguration.default
        cfg.httpMaximumConnectionsPerHost = 6
        cfg.waitsForConnectivity = false
        cfg.requestCachePolicy = .useProtocolCachePolicy
        cfg.urlCache = URLCache(memoryCapacity: 16 * 1024 * 1024, diskCapacity: 100 * 1024 * 1024, diskPath: "mkhttp")
        return URLSession(configuration: cfg)
    }()

    /// 音频专用会话：不走 URLCache（几十 MB 的音频进缓存容易触发「资源超出最大大小 / 文件过大」），也不等待网络恢复。
    static let audioSession: URLSession = {
        let cfg = URLSessionConfiguration.default
        cfg.urlCache = nil
        cfg.requestCachePolicy = .reloadIgnoringLocalCacheData
        cfg.httpMaximumConnectionsPerHost = 4
        cfg.waitsForConnectivity = false
        cfg.timeoutIntervalForResource = 900
        return URLSession(configuration: cfg)
    }()

    /// 按音频所在域名给请求头：网易云要 Referer，酷我（波点）的 CDN 不要带网易云的 Referer。
    static func audioHeaders(for urlString: String) -> [String: String] {
        let host = (URL(string: urlString)?.host ?? "").lowercased()
        if host.contains("kuwo") || host.contains("kwcdn") || host.contains("sycdn") {
            return ["User-Agent": "Mozilla/5.0 (iPhone; CPU iPhone OS 17_0 like Mac OS X) AppleWebKit/605.1.15 (KHTML, like Gecko) Mobile/15E148"]
        }
        if host.contains("126.net") || host.contains("163.com") {
            return ["User-Agent": UA, "Referer": "https://music.163.com/"]
        }
        return ["User-Agent": UA]
    }

    /// 把系统底层的英文/生硬报错换成人话。
    static func friendlyMessage(_ e: Error) -> String {
        let ns = e as NSError
        if ns.domain == NSURLErrorDomain {
            switch ns.code {
            case NSURLErrorDataLengthExceedsMaximum: return "音频数据异常，请稍后重试"
            case NSURLErrorTimedOut: return "网络超时，请重试"
            case NSURLErrorNotConnectedToInternet: return "网络未连接"
            default: break
            }
        }
        if ns.domain == NSCocoaErrorDomain && ns.code == NSFileReadTooLargeError { return "音频数据异常，请稍后重试" }
        return e.localizedDescription
    }

    private static func isTransient(_ e: Error) -> Bool {
        let code = (e as NSError).code
        return [NSURLErrorTimedOut, NSURLErrorNetworkConnectionLost,
                NSURLErrorCannotConnectToHost, NSURLErrorDNSLookupFailed].contains(code)
    }

    /// GET 遇到瞬时网络错误自动重试一次；POST 不重试，避免重复提交。
    @discardableResult
    static func data(url: String, method: String = "GET", headers: [String: String] = [:],
                     body: Data? = nil, timeout: TimeInterval = 15) async throws -> (Data, HTTPURLResponse) {
        try Task.checkCancellation()
        do {
            return try await dataOnce(url: url, method: method, headers: headers, body: body, timeout: timeout)
        } catch is CancellationError {
            throw CancellationError()
        } catch is TransientHTTPError where method == "GET" {
            try await Task.sleep(nanoseconds: 400_000_000)
            do {
                return try await dataOnce(url: url, method: method, headers: headers, body: body, timeout: timeout)
            } catch is CancellationError {
                throw CancellationError()
            } catch let e2 as TransientHTTPError {
                throw HTTPError(e2.message)
            } catch {
                throw error
            }
        } catch let e as TransientHTTPError {
            throw HTTPError(e.message)
        }
    }

    private static func dataOnce(url: String, method: String, headers: [String: String],
                                 body: Data?, timeout: TimeInterval) async throws -> (Data, HTTPURLResponse) {
        try Task.checkCancellation()
        guard let u = URL(string: url) else { throw HTTPError("地址无效") }
        var req = URLRequest(url: u, timeoutInterval: timeout)
        req.httpMethod = method
        req.httpBody = body
        var h = headers
        if h["User-Agent"] == nil { h["User-Agent"] = UA }
        for (k, v) in h { req.setValue(v, forHTTPHeaderField: k) }
        do {
            // 直接使用 async/await 的 URLSession 接口：Task.cancel() 会自动取消底层请求
            let (data, resp) = try await session.data(for: req)
            guard let http = resp as? HTTPURLResponse else {
                throw HTTPError("网络无响应")
            }
            return (data, http)
        } catch is CancellationError {
            throw CancellationError()
        } catch let e as URLError where e.code == .cancelled {
            throw CancellationError()
        } catch {
            if Task.isCancelled { throw CancellationError() }
            if isTransient(error) { throw TransientHTTPError(message: error.localizedDescription) }
            throw HTTPError(error.localizedDescription)
        }
    }

    static func text(url: String, headers: [String: String] = [:], referer: Bool = true) async throws -> String {
        var h = headers
        if referer && h["Referer"] == nil { h["Referer"] = "https://music.163.com/" }
        let (d, r) = try await data(url: url, headers: h)
        if r.statusCode >= 400 { throw HTTPError("HTTP \(r.statusCode)") }
        return String(data: d, encoding: .utf8) ?? ""
    }

    static func json(url: String, headers: [String: String] = [:], referer: Bool = true) async throws -> [String: Any] {
        let t = try await text(url: url, headers: headers, referer: referer)
        guard let d = t.data(using: .utf8),
              let j = try? JSONSerialization.jsonObject(with: d) as? [String: Any] else {
            throw HTTPError("数据解析失败")
        }
        return j
    }

    /// GET raw bytes with optional headers; used for images / audio downloads.
    static func bytes(url: String, headers: [String: String] = [:], timeout: TimeInterval = 20) async throws -> Data {
        let (d, r) = try await data(url: url, headers: headers, timeout: timeout)
        if r.statusCode >= 400 { throw HTTPError("HTTP \(r.statusCode)") }
        return d
    }

    static func postForm(url: String, headers: [String: String] = [:], body: Data) async throws -> (Data, HTTPURLResponse) {
        try await data(url: url, method: "POST", headers: headers, body: body, timeout: 20)
    }

    private static func audioData(_ req: URLRequest) async throws -> (Data, HTTPURLResponse) {
        try Task.checkCancellation()
        do {
            let (data, resp) = try await audioSession.data(for: req)
            guard let http = resp as? HTTPURLResponse else { throw HTTPError("网络无响应") }
            return (data, http)
        } catch is CancellationError {
            throw CancellationError()
        } catch let e as URLError where e.code == .cancelled {
            throw CancellationError()
        } catch {
            if Task.isCancelled { throw CancellationError() }
            throw HTTPError(friendlyMessage(error))
        }
    }

    /// 流式下载到指定文件，不把整首音频读进内存。
    /// 整文件下载连续失败（如 -1103「资源超出最大大小」、CDN 分段响应异常）时，自动改用 1MB 分块 Range 下载兜底。
    static func downloadFile(url: String, headers: [String: String] = [:], to dest: URL,
                             timeout: TimeInterval = 300) async throws -> HTTPURLResponse {
        try Task.checkCancellation()
        guard let u = URL(string: url) else { throw HTTPError("地址无效") }
        var h = audioHeaders(for: url)
        for (k, v) in headers { h[k] = v }
        var req = URLRequest(url: u, timeoutInterval: timeout)
        req.httpMethod = "GET"
        for (k, v) in h { req.setValue(v, forHTTPHeaderField: k) }
        var lastErr: Error?
        for attempt in 0..<2 {
            do {
                try Task.checkCancellation()
                // URLSession 的 async download 接口支持随 Task 取消，切歌时不会把整首无损继续下完
                let (tmp, resp) = try await audioSession.download(for: req)
                guard let http = resp as? HTTPURLResponse else { throw HTTPError("网络无响应") }
                if http.statusCode >= 400 { throw HTTPError("HTTP \(http.statusCode)") }
                let fm = FileManager.default
                try? fm.removeItem(at: dest)
                try fm.moveItem(at: tmp, to: dest)
                return http
            } catch is CancellationError {
                throw CancellationError()
            } catch let e as URLError where e.code == .cancelled {
                throw CancellationError()
            } catch {
                if Task.isCancelled { throw CancellationError() }
                lastErr = error
                if attempt == 0 {
                    do { try await Task.sleep(nanoseconds: 600_000_000) }
                    catch { throw CancellationError() }
                    continue
                }
            }
        }
        do {
            return try await downloadChunked(url: u, headers: h, to: dest)
        } catch is CancellationError {
            throw CancellationError()
        } catch {
            throw lastErr ?? error
        }
    }

    private static func downloadChunked(url: URL, headers: [String: String], to dest: URL) async throws -> HTTPURLResponse {
        let fm = FileManager.default
        try? fm.removeItem(at: dest)
        guard fm.createFile(atPath: dest.path, contents: nil),
              let fh = FileHandle(forWritingAtPath: dest.path) else { throw HTTPError("无法写入临时文件") }
        defer { try? fh.close() }
        let chunk = 1_048_576
        var offset = 0
        var firstResp: HTTPURLResponse?
        while true {
            try Task.checkCancellation()
            var req = URLRequest(url: url, timeoutInterval: 30)
            req.httpMethod = "GET"
            for (k, v) in headers { req.setValue(v, forHTTPHeaderField: k) }
            req.setValue("bytes=\(offset)-\(offset + chunk - 1)", forHTTPHeaderField: "Range")
            let (d, r) = try await audioData(req)
            if r.statusCode == 416 && offset > 0 { break }
            if r.statusCode >= 400 { throw HTTPError("HTTP \(r.statusCode)") }
            if r.statusCode == 200 && offset > 0 { throw HTTPError("服务端不支持分段下载") }
            if firstResp == nil { firstResp = r }
            try fh.write(contentsOf: d)
            offset += d.count
            if r.statusCode == 200 { break }   // 服务端不支持 Range，整份内容已经到手
            var total = -1
            if let cr = r.value(forHTTPHeaderField: "Content-Range"), let slash = cr.lastIndex(of: "/"),
               let t = Int(cr[cr.index(after: slash)...]) { total = t }
            if d.isEmpty || d.count < chunk || (total > 0 && offset >= total) { break }
        }
        guard let resp = firstResp, offset > 0 else { throw HTTPError("下载失败") }
        return resp
    }
}
