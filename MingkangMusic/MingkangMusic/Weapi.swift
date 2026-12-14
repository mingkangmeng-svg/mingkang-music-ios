import Foundation
import CommonCrypto

/// Port of Weapi.java: two AES-CBC passes + textbook RSA (no padding) over a 16-char random key.
enum Weapi {
    static let NONCE = "0CoJUm6Qyw8W8jud"
    static let IV = "0102030405060708"
    static let MODULUS = "00e0b509f6259df8642dbc35662901477df22677ec152b5ff68ace615bb7b725152b3ab17a876aea8a5aa76d2e417629ec4ee341f56135fccf695280104e0312ecbda92557c93870114af6c9d05c4f7f0c3685b7a46bee255932575cce10b424d813cfe4875d3e82047b97ddef52741d546b8e289dc6935b3ece0462db0a22b8e7"
    static let CHARS = Array("abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789")
    static let UA = "Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 Chrome/120 Safari/537.36"
    static let DEFAULT_COOKIE = "os=pc; appver=2.9.7; osver=Microsoft-Windows-10; channel=netease"
    static let BASE = "https://music.163.com"

    // MARK: AES-128-CBC / PKCS7

    static func aes(_ text: String, key: String) -> String {
        let input = Array(text.utf8)
        let keyData = Array(key.utf8)
        let ivData = Array(IV.utf8)
        var out = [UInt8](repeating: 0, count: input.count + kCCBlockSizeAES128 + 16)
        var outLen = 0
        let status = CCCrypt(CCOperation(kCCEncrypt), CCAlgorithm(kCCAlgorithmAES),
                             CCOptions(kCCOptionPKCS7Padding),
                             keyData, kCCKeySizeAES128, ivData,
                             input, input.count, &out, out.count, &outLen)
        guard status == kCCSuccess else { return "" }
        return Data(out.prefix(outLen)).base64EncodedString()
    }

    // MARK: Big integer (base 2^32, little endian limbs)

    private static func biFromBytesLE(_ bytes: [UInt8]) -> [UInt32] {
        var limbs: [UInt32] = []
        var i = 0
        while i < bytes.count {
            var v: UInt32 = 0
            for j in 0..<4 where i + j < bytes.count {
                v |= UInt32(bytes[i + j]) << UInt32(8 * j)
            }
            limbs.append(v)
            i += 4
        }
        while let last = limbs.last, last == 0 { limbs.removeLast() }
        return limbs
    }

    private static func biFromBigEndian(_ bytes: [UInt8]) -> [UInt32] {
        biFromBytesLE(Array(bytes.reversed()))
    }

    private static func biMul(_ a: [UInt32], _ b: [UInt32]) -> [UInt32] {
        if a.isEmpty || b.isEmpty { return [] }
        var res = [UInt64](repeating: 0, count: a.count + b.count)
        for i in 0..<a.count {
            var carry: UInt64 = 0
            let ai = UInt64(a[i])
            for j in 0..<b.count {
                let cur = res[i + j] + ai * UInt64(b[j]) + carry
                res[i + j] = cur & 0xFFFFFFFF
                carry = cur >> 32
            }
            res[i + b.count] += carry
        }
        var out: [UInt32] = []
        for v in res { out.append(UInt32(v & 0xFFFFFFFF)) }
        while let last = out.last, last == 0 { out.removeLast() }
        return out
    }

    private static func biCmp(_ a: [UInt32], _ b: [UInt32]) -> Int {
        if a.count != b.count { return a.count < b.count ? -1 : 1 }
        for i in stride(from: a.count - 1, through: 0, by: -1) {
            if a[i] != b[i] { return a[i] < b[i] ? -1 : 1 }
        }
        return 0
    }

    private static func biSub(_ a: [UInt32], _ b: [UInt32]) -> [UInt32] {
        var out = a
        var borrow: Int64 = 0
        for i in 0..<out.count {
            let bv = i < b.count ? Int64(b[i]) : 0
            var cur = Int64(out[i]) - bv - borrow
            if cur < 0 {
                cur += (1 << 32)
                borrow = 1
            } else {
                borrow = 0
            }
            out[i] = UInt32(cur)
        }
        while let last = out.last, last == 0 { out.removeLast() }
        return out
    }

    private static func biMod(_ a: [UInt32], _ m: [UInt32]) -> [UInt32] {
        if m.isEmpty { return [] }
        var r: [UInt32] = []
        for limb in a.reversed() {
            for bit in stride(from: 31, through: 0, by: -1) {
                var carry: UInt32 = (limb >> UInt32(bit)) & 1
                if !r.isEmpty {
                    for i in 0..<r.count {
                        let next = r[i] >> 31
                        r[i] = (r[i] << 1) | carry
                        carry = next
                    }
                }
                if carry != 0 { r.append(carry) }
                while let last = r.last, last == 0 { r.removeLast() }
                while biCmp(r, m) >= 0 { r = biSub(r, m) }
            }
        }
        return r
    }

    private static func biModPow(_ base: [UInt32], _ exp: UInt32, _ mod: [UInt32]) -> [UInt32] {
        var result: [UInt32] = [1]
        var b = biMod(base, mod)
        var e = exp
        while e > 0 {
            if e & 1 == 1 { result = biMod(biMul(result, b), mod) }
            e >>= 1
            if e > 0 { b = biMod(biMul(b, b), mod) }
        }
        return result
    }

    private static func biToHex(_ limbs: [UInt32]) -> String {
        var bytes: [UInt8] = []
        for limb in limbs {
            for j in 0..<4 { bytes.append(UInt8((limb >> UInt32(8 * j)) & 0xFF)) }
        }
        bytes.reverse()
        while let first = bytes.first, first == 0 { bytes.removeFirst() }
        var hex = bytes.map { String(format: "%02x", $0) }.joined()
        if hex.isEmpty { hex = "0" }
        while hex.count < 256 { hex = "0" + hex }
        return hex
    }

    private static let rsaMod: [UInt32] = {
        let hex = MODULUS.hasPrefix("00") ? String(MODULUS.dropFirst(2)) : MODULUS
        var bytes: [UInt8] = []
        var idx = hex.startIndex
        while idx < hex.endIndex {
            let next = hex.index(idx, offsetBy: 2)
            if let b = UInt8(hex[idx..<next], radix: 16) { bytes.append(b) }
            idx = next
        }
        return biFromBigEndian(bytes)
    }()

    private static func rsa(_ randomKey: String) -> String {
        let reversed = Array(randomKey.utf8.reversed())
        let base = biFromBigEndian(reversed)
        let out = biModPow(base, 0x10001, rsaMod)
        return biToHex(out)
    }

    // MARK: request

    static func randomKey() -> String {
        var out = ""
        for _ in 0..<16 { out.append(CHARS[Int.random(in: 0..<CHARS.count)]) }
        return out
    }

    static func cookiesForMusic() -> String {
        guard let url = URL(string: BASE) else { return "" }
        let cookies = HTTPCookieStorage.shared.cookies(for: url) ?? []
        let wanted = ["MUSIC_U", "__csrf", "NMTID", "MUSIC_A"]
        let pairs = cookies.filter { wanted.contains($0.name) }.map { "\($0.name)=\($0.value)" }
        return pairs.joined(separator: "; ")
    }

    static func post(_ path: String, _ data: [String: Any], cookie: String?) async throws -> (json: [String: Any], setCookie: String) {
        var lastErr: Error?
        for attempt in 0..<3 {
            do {
                return try await postOnce(path, data, cookie)
            } catch let e as HTTPError {
                lastErr = e
                if attempt < 2 {
                    try? await Task.sleep(nanoseconds: UInt64(600_000_000 * (attempt + 1)))
                }
            }
        }
        throw lastErr ?? HTTPError("网易云请求失败")
    }

    private static func postOnce(_ path: String, _ data: [String: Any], _ cookie: String?) async throws -> (json: [String: Any], setCookie: String) {
        var csrf = ""
        if let c = cookie {
            for part in c.split(separator: ";") {
                let t = part.trimmingCharacters(in: .whitespaces)
                if t.hasPrefix("__csrf=") { csrf = String(t.dropFirst(7)) }
            }
        }
        var payload = data
        payload["csrf_token"] = csrf
        guard let jsonData = try? JSONSerialization.data(withJSONObject: payload, options: []),
              let jsonText = String(data: jsonData, encoding: .utf8) else {
            throw HTTPError("请求参数错误")
        }
        let key = randomKey()
        let params = aes(aes(jsonText, key: NONCE), key: key)
        let bodyText = "params=" + urlEnc(params) + "&encSecKey=" + rsa(key)
        var fullCookie = cookie ?? ""
        if !fullCookie.contains("os=") {
            fullCookie += (fullCookie.isEmpty ? "" : "; ") + DEFAULT_COOKIE
        }
        let headers: [String: String] = [
            "User-Agent": UA,
            "Referer": BASE + "/",
            "Content-Type": "application/x-www-form-urlencoded",
            "Cookie": fullCookie,
        ]
        let url = BASE + path + "?csrf_token=" + urlEnc(csrf)
        let (d, resp) = try await HTTP.data(url: url, method: "POST", headers: headers, body: bodyText.data(using: .utf8), timeout: 20)
        guard resp.statusCode < 500 else { throw HTTPError("HTTP \(resp.statusCode)") }
        guard let j = try? JSONSerialization.jsonObject(with: d) as? [String: Any] else {
            throw HTTPError("网易云响应无法解析")
        }
        return (j, cookiesForMusic())
    }
}
