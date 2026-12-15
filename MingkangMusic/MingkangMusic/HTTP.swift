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

    private static func isTransient(_ e: Error) -> Bool {
        let code = (e as NSError).code
        return [NSURLErrorTimedOut, NSURLErrorNetworkConnectionLost,
                NSURLErrorCannotConnectToHost, NSURLErrorDNSLookupFailed].contains(code)
    }

    /// GET 遇到瞬时网络错误自动重试一次；POST 不重试，避免重复提交。
    @discardableResult
    static func data(url: String, method: String = "GET", headers: [String: String] = [:],
                     body: Data? = nil, timeout: TimeInterval = 15) async throws -> (Data, HTTPURLResponse) {
        do {
            return try await dataOnce(url: url, method: method, headers: headers, body: body, timeout: timeout)
        } catch is TransientHTTPError where method == "GET" {
            try await Task.sleep(nanoseconds: 400_000_000)
            do {
                return try await dataOnce(url: url, method: method, headers: headers, body: body, timeout: timeout)
            } catch let e2 as TransientHTTPError {
                throw HTTPError(e2.message)
            }
        } catch let e as TransientHTTPError {
            throw HTTPError(e.message)
        }
    }

    private static func dataOnce(url: String, method: String, headers: [String: String],
                                 body: Data?, timeout: TimeInterval) async throws -> (Data, HTTPURLResponse) {
        guard let u = URL(string: url) else { throw HTTPError("地址无效") }
        var req = URLRequest(url: u, timeoutInterval: timeout)
        req.httpMethod = method
        req.httpBody = body
        var h = headers
        if h["User-Agent"] == nil { h["User-Agent"] = UA }
        for (k, v) in h { req.setValue(v, forHTTPHeaderField: k) }
        return try await withCheckedThrowingContinuation { (cont: CheckedContinuation<(Data, HTTPURLResponse), Error>) in
            session.dataTask(with: req) { data, resp, err in
                if let err = err {
                    if isTransient(err) { cont.resume(throwing: TransientHTTPError(message: err.localizedDescription)) }
                    else { cont.resume(throwing: HTTPError(err.localizedDescription)) }
                    return
                }
                guard let http = resp as? HTTPURLResponse else {
                    cont.resume(throwing: HTTPError("网络无响应"))
                    return
                }
                cont.resume(returning: (data ?? Data(), http))
            }.resume()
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

    /// 流式下载到指定文件，不把整首音频读进内存；适合无损 FLAC 这类几十 MB 的大文件。
    static func downloadFile(url: String, headers: [String: String] = [:], to dest: URL,
                             timeout: TimeInterval = 300) async throws -> HTTPURLResponse {
        guard let u = URL(string: url) else { throw HTTPError("地址无效") }
        var req = URLRequest(url: u, timeoutInterval: timeout)
        req.httpMethod = "GET"
        var h = headers
        if h["User-Agent"] == nil { h["User-Agent"] = UA }
        for (k, v) in h { req.setValue(v, forHTTPHeaderField: k) }
        var lastErr: Error?
        // 大文件偶发断流时重试一次
        for attempt in 0..<2 {
            do {
                return try await withCheckedThrowingContinuation { (cont: CheckedContinuation<HTTPURLResponse, Error>) in
                    session.downloadTask(with: req) { tmp, resp, err in
                        if let err = err {
                            cont.resume(throwing: HTTPError(err.localizedDescription))
                            return
                        }
                        guard let http = resp as? HTTPURLResponse, let tmp = tmp else {
                            cont.resume(throwing: HTTPError("网络无响应"))
                            return
                        }
                        if http.statusCode >= 400 {
                            cont.resume(throwing: HTTPError("HTTP \(http.statusCode)"))
                            return
                        }
                        do {
                            let fm = FileManager.default
                            try? fm.removeItem(at: dest)
                            try fm.moveItem(at: tmp, to: dest)
                            cont.resume(returning: http)
                        } catch {
                            cont.resume(throwing: error)
                        }
                    }.resume()
                }
            } catch {
                lastErr = error
                if attempt == 0 {
                    try? await Task.sleep(nanoseconds: 600_000_000)
                    continue
                }
            }
        }
        throw lastErr ?? HTTPError("下载失败")
    }
}
