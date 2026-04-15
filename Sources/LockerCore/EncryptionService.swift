import Foundation
import Crypto

/// AES-256-GCM encryption/decryption for secrets.
/// Format: iv:tag:ciphertext (all base64), compatible with the TypeScript implementation.
public enum EncryptionService {

    /// Encrypt a plaintext string using AES-256-GCM.
    public static func encrypt(_ plaintext: String, secret: String) throws -> String {
        let key = deriveKey(from: secret)
        let nonce = AES.GCM.Nonce()
        let data = Data(plaintext.utf8)

        let sealed = try AES.GCM.seal(data, using: key, nonce: nonce)

        let iv = Data(nonce)
        let tag = sealed.tag
        let ciphertext = sealed.ciphertext

        return "\(iv.base64EncodedString()):\(tag.base64EncodedString()):\(ciphertext.base64EncodedString())"
    }

    /// Decrypt a stored secret (iv:tag:ciphertext format) using AES-256-GCM.
    public static func decrypt(_ stored: String, secret: String) throws -> String {
        let parts = stored.split(separator: ":")
        guard parts.count == 3 else {
            throw EncryptionError.invalidFormat
        }

        guard let iv = Data(base64Encoded: String(parts[0])),
              let tag = Data(base64Encoded: String(parts[1])),
              let ciphertext = Data(base64Encoded: String(parts[2]))
        else {
            throw EncryptionError.invalidBase64
        }

        let key = deriveKey(from: secret)
        let nonce = try AES.GCM.Nonce(data: iv)
        let sealedBox = try AES.GCM.SealedBox(nonce: nonce, ciphertext: ciphertext, tag: tag)
        let decrypted = try AES.GCM.open(sealedBox, using: key)

        guard let result = String(data: decrypted, encoding: .utf8) else {
            throw EncryptionError.decodingFailed
        }
        return result
    }

    /// Derive a 256-bit key from a secret string using SHA-256.
    private static func deriveKey(from secret: String) -> SymmetricKey {
        let hash = SHA256.hash(data: Data(secret.utf8))
        return SymmetricKey(data: hash)
    }
}

public enum EncryptionError: Error {
    case invalidFormat
    case invalidBase64
    case decodingFailed
    case secretNotConfigured
}
