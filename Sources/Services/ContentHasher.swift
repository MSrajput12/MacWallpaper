import Foundation
import CryptoKit

enum ContentHasher {
    private static let chunkSize = 4 * 1024 * 1024

    /// Streaming SHA-256 (hex, lowercase). Never loads the whole file into memory.
    static func sha256(of url: URL) throws -> String {
        let handle = try FileHandle(forReadingFrom: url)
        defer { try? handle.close() }
        var hasher = SHA256()
        var reading = true
        while reading {
            let chunk: Data? = try autoreleasepool { try handle.read(upToCount: chunkSize) }
            if let data = chunk, !data.isEmpty {
                hasher.update(data: data)
            } else {
                reading = false
            }
        }
        let digest = hasher.finalize()
        return digest.map { String(format: "%02x", $0) }.joined()
    }
}
