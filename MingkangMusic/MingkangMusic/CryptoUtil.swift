import Foundation
import CryptoKit

func md5Hex(_ s: String) -> String {
    let digest = Insecure.MD5.hash(data: Data(s.utf8))
    return digest.map { String(format: "%02x", $0) }.joined()
}
