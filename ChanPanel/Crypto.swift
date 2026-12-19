import Foundation
import CryptoKit
import CommonCrypto
import Security

enum Crypto {
    static func hex(_ data: Data) -> String {
        data.map { String(format: "%02x", $0) }.joined()
    }

    static func sha256Hex(_ s: String) -> String {
        hex(Data(SHA256.hash(data: Data(s.utf8))))
    }

    static func hmacSHA256Hex(key: String, data: String) -> String {
        let k = SymmetricKey(data: Data(key.utf8))
        let mac = HMAC<SHA256>.authenticationCode(for: Data(data.utf8), using: k)
        return mac.map { String(format: "%02x", $0) }.joined()
    }

    static func md5Upper(_ s: String) -> String {
        Insecure.MD5.hash(data: Data(s.utf8)).map { String(format: "%02X", $0) }.joined()
    }

    static func urlEncode(_ v: String) -> String {
        var allowed = CharacterSet.alphanumerics
        allowed.insert(charactersIn: "-._~")
        let s = v.addingPercentEncoding(withAllowedCharacters: allowed) ?? v
        return s.replacingOccurrences(of: "%20", with: "+")
    }

    static func queryString(_ pairs: [(String, String)]) -> String {
        pairs.map { "\(urlEncode($0.0))=\(urlEncode($0.1))" }.joined(separator: "&")
    }

    static func aesCBC(encrypt: Bool, data: Data, key: Data, iv: Data) -> Data? {
        guard key.count == kCCKeySizeAES128, iv.count == kCCBlockSizeAES128 else { return nil }
        var out = Data(count: data.count + kCCBlockSizeAES128)
        let outCapacity = out.count
        var outLength = 0
        let status: CCCryptorStatus = out.withUnsafeMutableBytes { outPtr in
            data.withUnsafeBytes { dataPtr in
                key.withUnsafeBytes { keyPtr in
                    iv.withUnsafeBytes { ivPtr in
                        CCCrypt(encrypt ? CCOperation(kCCEncrypt) : CCOperation(kCCDecrypt),
                                CCAlgorithm(kCCAlgorithmAES),
                                CCOptions(kCCOptionPKCS7Padding),
                                keyPtr.baseAddress, key.count,
                                ivPtr.baseAddress,
                                dataPtr.baseAddress, data.count,
                                outPtr.baseAddress, outCapacity,
                                &outLength)
                    }
                }
            }
        }
        guard status == kCCSuccess else { return nil }
        out.removeSubrange(outLength..<out.count)
        return out
    }

    static func aesEncryptToBase64(_ plain: String, key: String) -> String? {
        let kb = Data(key.utf8)
        guard kb.count >= 16 else { return nil }
        let iv = kb.prefix(16)
        guard let enc = aesCBC(encrypt: true, data: Data(plain.utf8), key: kb, iv: Data(iv)) else { return nil }
        return enc.base64EncodedString()
    }

    static func aesDecryptFromBase64(_ b64: String, key: String) -> String? {
        let kb = Data(key.utf8)
        guard kb.count >= 16, let raw = Data(base64Encoded: b64, options: .ignoreUnknownCharacters) else { return nil }
        let iv = kb.prefix(16)
        guard let dec = aesCBC(encrypt: false, data: raw, key: kb, iv: Data(iv)) else { return nil }
        return String(data: dec, encoding: .utf8)
    }
}

/// RSA 加密：SPKI(X.509) 公钥解析 + OAEP(SHA-256) / PKCS#1 v1.5。
enum RSACrypto {
    static func publicKey(from raw: String) -> SecKey? {
        var s = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        for marker in ["-----BEGIN PUBLIC KEY-----", "-----END PUBLIC KEY-----",
                       "-----BEGIN RSA PUBLIC KEY-----", "-----END RSA PUBLIC KEY-----"] {
            s = s.replacingOccurrences(of: marker, with: "")
        }
        s = s.components(separatedBy: .whitespacesAndNewlines).joined()
        guard let der = Data(base64Encoded: s, options: .ignoreUnknownCharacters) else { return nil }
        let attrs: [CFString: Any] = [
            kSecAttrKeyType: kSecAttrKeyTypeRSA,
            kSecAttrKeyClass: kSecAttrKeyClassPublic
        ]
        if let k = SecKeyCreateWithData(der as CFData, attrs as CFDictionary, nil) { return k }
        if let pkcs1 = extractPKCS1(der),
           let k = SecKeyCreateWithData(pkcs1 as CFData, attrs as CFDictionary, nil) { return k }
        return nil
    }

    static func encryptOAEP(_ plaintext: String, publicKeyBase64: String) -> String? {
        guard let key = publicKey(from: publicKeyBase64),
              let data = plaintext.data(using: .utf8) else { return nil }
        var err: Unmanaged<CFError>?
        guard let cipher = SecKeyCreateEncryptedData(key, .rsaEncryptionOAEPSHA256,
                                                     data as CFData, &err) else { return nil }
        return (cipher as Data).base64EncodedString()
    }

    static func encryptPKCS1(_ plaintext: String, publicKeyBase64: String) -> String? {
        guard let key = publicKey(from: publicKeyBase64),
              let data = plaintext.data(using: .utf8) else { return nil }
        var err: Unmanaged<CFError>?
        guard let cipher = SecKeyCreateEncryptedData(key, .rsaEncryptionPKCS1,
                                                     data as CFData, &err) else { return nil }
        return (cipher as Data).base64EncodedString()
    }

    private static func readTLV(_ b: [UInt8], _ i: Int) -> (UInt8, [UInt8], Int)? {
        guard i + 2 <= b.count else { return nil }
        let tag = b[i]
        var idx = i + 1
        var len = Int(b[idx]); idx += 1
        if len & 0x80 != 0 {
            let n = len & 0x7F
            guard n > 0, idx + n <= b.count else { return nil }
            len = 0
            for k in 0..<n { len = (len << 8) | Int(b[idx + k]) }
            idx += n
        }
        guard idx + len <= b.count else { return nil }
        return (tag, Array(b[idx..<(idx + len)]), idx + len)
    }

    private static func extractPKCS1(_ der: Data) -> Data? {
        let b = [UInt8](der)
        guard let (tag0, body0, _) = readTLV(b, 0), tag0 == 0x30 else { return nil }
        guard let (t1, _, next1) = readTLV(body0, 0), t1 == 0x30 else { return nil }
        guard let (t2, bitStr, _) = readTLV(body0, next1), t2 == 0x03, bitStr.count > 1 else { return nil }
        let inner = Array(bitStr.dropFirst())
        guard let (t3, seqBody, _) = readTLV(inner, 0), t3 == 0x30 else { return nil }
        var out: [UInt8] = [0x30]
        let n = seqBody.count
        if n < 0x80 { out.append(UInt8(n)) }
        else if n < 0x100 { out.append(contentsOf: [0x81, UInt8(n)]) }
        else { out.append(contentsOf: [0x82, UInt8((n >> 8) & 0xFF), UInt8(n & 0xFF)]) }
        out.append(contentsOf: seqBody)
        return Data(out)
    }
}
