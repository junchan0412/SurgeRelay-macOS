import CryptoKit
import Foundation

extension Data {
    var sha256String: String {
        SHA256.hash(data: self).map { String(format: "%02x", $0) }.joined()
    }

    var gitBlobSHA1: String {
        var hash = Insecure.SHA1()
        hash.update(data: Data("blob \(count)\u{0}".utf8))
        hash.update(data: self)
        return hash.finalize().map { String(format: "%02x", $0) }.joined()
    }
}

extension String {
    var utf8SHA256: String {
        var text = self
        var hash = SHA256()
        text.withUTF8 { hash.update(bufferPointer: UnsafeRawBufferPointer($0)) }
        return hash.finalize().map { String(format: "%02x", $0) }.joined()
    }
}
