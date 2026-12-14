import Foundation

struct HTTPError: LocalizedError {
    let message: String
    init(_ m: String) { self.message = m }
    var errorDescription: String? { message }
}

func urlEnc(_ s: String) -> String {
    var cs = CharacterSet.alphanumerics
    cs.insert(charactersIn: "-._~")
    return s.addingPercentEncoding(withAllowedCharacters: cs) ?? s
}

enum HTTP {
    static let UA = "Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/120.0.0.0 Safari/537.36"
    static let mobileUA = "Mozilla/5.0"

    @discardableResult
    static func data(url: String, method: String = "GET", headers: [String: String] = [:],
                     body: Data? = nil, timeout: TimeInterval = 15) async throws -> (Data, HTTPURLResponse) {
        guard let u = URL(string: url) else { throw HTTPError("地址无效") }
        var req = URLRequest(url: u, timeoutInterval: timeout)
        req.httpMethod = method
        req.httpBody = body
        var h = headers
        if h["User-Agent"] == nil { h["User-Agent"] = UA }
        for (k, v) in h { req.setValue(v, forHTTPHeaderField: k) }
        return try await withCheckedThrowingContinuation { (cont: CheckedContinuation<(Data, HTTPURLResponse), Error>) in
            URLSession.shared.dataTask(with: req) { data, resp, err in
                if let err = err {
                    cont.resume(throwing: HTTPError(err.localizedDescription))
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
}
