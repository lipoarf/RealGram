import Foundation
import CommonCrypto
import Security

/// Opens a .p12 without iOS, which refuses some that signing apps take, and says nothing of why. RFC 7292, with every
/// encryption OpenSSL, Windows and macOS give such a file.
enum PKCS12 {
    static func open(_ file: Data, password: String) throws -> (certificate: Data, key: SecKey) {
        guard let root = try? DER.parse(file).first, root.tag == 0x30 else {
            throw RealGramInstallerError.unreadableCertificate(self.kind(of: file))
        }
        let parts = root.children
        guard parts.count >= 2, parts[0].tag == 0x02, parts[0].content == Data([3]), let safe = self.data(in: parts[1]) else {
            throw RealGramInstallerError.unreadableCertificate(self.kind(of: file))
        }
        if parts.count >= 3, self.check(mac: parts[2], of: safe, password: password) == false {
            throw RealGramInstallerError.wrongPassword
        }

        var certificates: [Data] = []
        var keys: [Data] = []
        for info in try DER.parse(safe).first?.children ?? [] {
            let fields = info.children
            guard fields.count == 2 else {
                continue
            }
            var content: Data?
            if fields[0].content == self.identifier("1.2.840.113549.1.7.1") {
                content = self.data(in: info)
            } else if fields[0].content == self.identifier("1.2.840.113549.1.7.6"), let encrypted = fields[1].children.first?.children, encrypted.count >= 2, encrypted[1].children.count >= 3 {
                let encrypted = encrypted[1].children
                content = try self.decrypt(self.octets(encrypted[2]), algorithm: encrypted[1], password: password)
            }
            if let content {
                try self.read(content, password: password, certificates: &certificates, keys: &keys)
            }
        }
        guard !keys.isEmpty else {
            throw RealGramInstallerError.unreadableCertificate("no private key")
        }
        for data in keys {
            let attributes: [String: Any] = [kSecAttrKeyType as String: kSecAttrKeyTypeRSA, kSecAttrKeyClass as String: kSecAttrKeyClassPrivate]
            guard let key = SecKeyCreateWithData(data as CFData, attributes as CFDictionary, nil), let publicKey = SecKeyCopyPublicKey(key).flatMap({ SecKeyCopyExternalRepresentation($0, nil) as Data? }) else {
                continue
            }
            for certificate in certificates {
                if let value = SecCertificateCreateWithData(nil, certificate as CFData).flatMap({ SecCertificateCopyKey($0) }).flatMap({ SecKeyCopyExternalRepresentation($0, nil) as Data? }), value == publicKey {
                    return (certificate, key)
                }
            }
        }
        throw RealGramInstallerError.unreadableCertificate("no certificate for the key: \(certificates.count) and \(keys.count)")
    }

    /// What a file that is not a .p12 is, for the user and the log.
    private static func kind(of file: Data) -> String {
        if file.starts(with: Data("PK".utf8)) {
            return "zip"
        }
        if RealGramInstalledApp.readProfile(file) != nil {
            return "mobileprovision"
        }
        if file.starts(with: Data("-----BEGIN".utf8)) {
            return "pem"
        }
        return "\(file.count) bytes, " + file.prefix(8).map { String(format: "%02x", $0) }.joined()
    }

    // MARK: Structure

    private static func identifier(_ value: String) -> Data {
        return DER.objectIdentifierContent(value)
    }

    /// An octet string's bytes; it may come in pieces.
    private static func octets(_ element: DER.Element) -> Data {
        guard element.tag & 0x20 != 0 else {
            return element.content
        }
        return element.children.reduce(into: Data(), { $0.append(self.octets($1)) })
    }

    /// What a ContentInfo of plain data holds.
    private static func data(in info: DER.Element) -> Data? {
        let fields = info.children
        guard fields.count == 2, fields[0].content == self.identifier("1.2.840.113549.1.7.1"), let value = fields[1].children.first else {
            return nil
        }
        return self.octets(value)
    }

    private static func read(_ contents: Data, password: String, certificates: inout [Data], keys: inout [Data], depth: Int = 0) throws {
        guard depth < 4 else {
            return
        }
        for bag in try DER.parse(contents).first?.children ?? [] {
            let fields = bag.children
            guard fields.count >= 2, let value = fields[1].children.first else {
                continue
            }
            var key: Data?
            if fields[0].content == self.identifier("1.2.840.113549.1.12.10.1.1") {
                key = value.full
            } else if fields[0].content == self.identifier("1.2.840.113549.1.12.10.1.2") {
                let parts = value.children
                if parts.count == 2 {
                    key = try self.decrypt(self.octets(parts[1]), algorithm: parts[0], password: password)
                }
            } else if fields[0].content == self.identifier("1.2.840.113549.1.12.10.1.3") {
                let parts = value.children
                if parts.count == 2, parts[0].content == self.identifier("1.2.840.113549.1.9.22.1"), let certificate = parts[1].children.first {
                    certificates.append(self.octets(certificate))
                }
            } else if fields[0].content == self.identifier("1.2.840.113549.1.12.10.1.6") {
                try self.read(value.full, password: password, certificates: &certificates, keys: &keys, depth: depth + 1)
            }
            // PrivateKeyInfo: a version, the algorithm, the key as the algorithm has it.
            if let key, let parts = try DER.parse(key).first?.children, parts.count >= 3 {
                keys.append(self.octets(parts[2]))
            }
        }
    }

    private static func number(_ element: DER.Element) -> Int {
        return element.content.prefix(8).reduce(0, { $0 << 8 | Int($1) })
    }

    // MARK: Password

    private struct Hash {
        var hmac: Int
        var prf: Int
        var length: Int
        var block: Int
        var digest: (Data) -> Data

        /// By the last number of the identifier of a hash or of a MAC with it.
        static func named(_ content: Data) -> Hash? {
            let sha1 = Hash(hmac: kCCHmacAlgSHA1, prf: kCCPRFHmacAlgSHA1, length: 20, block: 64, digest: { data in
                var result = Data(count: 20)
                result.withUnsafeMutableBytes { target in
                    data.withUnsafeBytes { let _ = CC_SHA1($0.baseAddress, CC_LONG(data.count), target.bindMemory(to: UInt8.self).baseAddress) }
                }
                return result
            })
            let sha256 = Hash(hmac: kCCHmacAlgSHA256, prf: kCCPRFHmacAlgSHA256, length: 32, block: 64, digest: { data in
                var result = Data(count: 32)
                result.withUnsafeMutableBytes { target in
                    data.withUnsafeBytes { let _ = CC_SHA256($0.baseAddress, CC_LONG(data.count), target.bindMemory(to: UInt8.self).baseAddress) }
                }
                return result
            })
            let sha384 = Hash(hmac: kCCHmacAlgSHA384, prf: kCCPRFHmacAlgSHA384, length: 48, block: 128, digest: { data in
                var result = Data(count: 48)
                result.withUnsafeMutableBytes { target in
                    data.withUnsafeBytes { let _ = CC_SHA384($0.baseAddress, CC_LONG(data.count), target.bindMemory(to: UInt8.self).baseAddress) }
                }
                return result
            })
            let sha512 = Hash(hmac: kCCHmacAlgSHA512, prf: kCCPRFHmacAlgSHA512, length: 64, block: 128, digest: { data in
                var result = Data(count: 64)
                result.withUnsafeMutableBytes { target in
                    data.withUnsafeBytes { let _ = CC_SHA512($0.baseAddress, CC_LONG(data.count), target.bindMemory(to: UInt8.self).baseAddress) }
                }
                return result
            })
            let known: [(String, Hash)] = [
                ("1.3.14.3.2.26", sha1), ("1.2.840.113549.2.7", sha1),
                ("2.16.840.1.101.3.4.2.1", sha256), ("1.2.840.113549.2.9", sha256),
                ("2.16.840.1.101.3.4.2.2", sha384), ("1.2.840.113549.2.10", sha384),
                ("2.16.840.1.101.3.4.2.3", sha512), ("1.2.840.113549.2.11", sha512)
            ]
            return known.first(where: { PKCS12.identifier($0.0) == content })?.1
        }
    }

    /// Whether the password is right, nil when the file has a check this does not know.
    private static func check(mac: DER.Element, of data: Data, password: String) -> Bool? {
        let fields = mac.children
        guard fields.count >= 2, fields[0].children.count == 2, let algorithm = fields[0].children[0].children.first, let hash = Hash.named(algorithm.content) else {
            return nil
        }
        let expected = self.octets(fields[0].children[1])
        let iterations = fields.count >= 3 ? self.number(fields[2]) : 1
        // No password is written in two ways.
        for value in password.isEmpty ? [Data([0, 0]), Data()] : [self.wide(password)] {
            let key = self.derive(purpose: 3, password: value, salt: self.octets(fields[1]), iterations: iterations, count: hash.length, hash: hash)
            var result = Data(count: hash.length)
            result.withUnsafeMutableBytes { target in
                key.withUnsafeBytes { key in
                    data.withUnsafeBytes { data in
                        CCHmac(CCHmacAlgorithm(hash.hmac), key.baseAddress, key.count, data.baseAddress, data.count, target.baseAddress)
                    }
                }
            }
            if result == expected {
                return true
            }
        }
        return false
    }

    /// UTF-16 with a zero at the end, the way this format has passwords.
    private static func wide(_ password: String) -> Data {
        var result = Data()
        for unit in Array(password.utf16) + [0] {
            result.append(UInt8(unit >> 8))
            result.append(UInt8(unit & 0xff))
        }
        return result
    }

    /// The format's own way of making a key of a password (RFC 7292, appendix B.2).
    private static func derive(purpose: UInt8, password: Data, salt: Data, iterations: Int, count: Int, hash: Hash) -> Data {
        func fill(_ value: Data) -> [UInt8] {
            guard !value.isEmpty else {
                return []
            }
            let bytes = [UInt8](value)
            let length = (bytes.count + hash.block - 1) / hash.block * hash.block
            return (0 ..< length).map { bytes[$0 % bytes.count] }
        }
        var input = fill(salt) + fill(password)
        let diversifier = Data(repeating: purpose, count: hash.block)
        var result = Data()
        while result.count < count {
            var value = hash.digest(diversifier + Data(input))
            for _ in 1 ..< max(1, iterations) {
                value = hash.digest(value)
            }
            result.append(value)
            let addend = fill(value).prefix(hash.block).map { Int($0) }
            // Adds the value and one to every block, as big numbers.
            for start in stride(from: 0, to: input.count, by: hash.block) {
                var carry = 1
                for index in stride(from: hash.block - 1, through: 0, by: -1) {
                    let sum = Int(input[start + index]) + addend[index] + carry
                    input[start + index] = UInt8(sum & 0xff)
                    carry = sum >> 8
                }
            }
        }
        return Data(result.prefix(count))
    }

    // MARK: Decryption

    private static func decrypt(_ data: Data, algorithm: DER.Element, password: String) throws -> Data {
        let fields = algorithm.children
        guard fields.count == 2 else {
            throw RealGramInstallerError.unreadableCertificate("algorithm")
        }
        let parameters = fields[1].children
        if fields[0].content == self.identifier("1.2.840.113549.1.5.13") {
            return try self.decryptPBES2(data, parameters: parameters, password: password)
        }

        let known: [(String, algorithm: Int, keyLength: Int)] = [
            ("1.2.840.113549.1.12.1.3", kCCAlgorithm3DES, 24), ("1.2.840.113549.1.12.1.4", kCCAlgorithm3DES, 16),
            ("1.2.840.113549.1.12.1.5", kCCAlgorithmRC2, 16), ("1.2.840.113549.1.12.1.6", kCCAlgorithmRC2, 5)
        ]
        guard parameters.count == 2, let cipher = known.first(where: { self.identifier($0.0) == fields[0].content }), let hash = Hash.named(self.identifier("1.3.14.3.2.26")) else {
            throw RealGramInstallerError.unreadableCertificate("algorithm " + fields[0].content.map { String(format: "%02x", $0) }.joined())
        }
        let salt = self.octets(parameters[0])
        let iterations = self.number(parameters[1])
        for value in password.isEmpty ? [Data([0, 0]), Data()] : [self.wide(password)] {
            var key = self.derive(purpose: 1, password: value, salt: salt, iterations: iterations, count: cipher.keyLength, hash: hash)
            if cipher.algorithm == kCCAlgorithm3DES && cipher.keyLength == 16 {
                key.append(Data(key.prefix(8)))
            }
            let vector = self.derive(purpose: 2, password: value, salt: salt, iterations: iterations, count: 8, hash: hash)
            if let result = self.decrypt(data, algorithm: cipher.algorithm, key: key, vector: vector) {
                return result
            }
        }
        throw RealGramInstallerError.wrongPassword
    }

    private static func decryptPBES2(_ data: Data, parameters: [DER.Element], password: String) throws -> Data {
        guard parameters.count == 2, parameters[0].children.count == 2, parameters[1].children.count == 2, parameters[0].children[0].content == self.identifier("1.2.840.113549.1.5.12") else {
            throw RealGramInstallerError.unreadableCertificate("pbes2")
        }
        let known: [(String, algorithm: Int, keyLength: Int)] = [
            ("2.16.840.1.101.3.4.1.2", kCCAlgorithmAES, 16), ("2.16.840.1.101.3.4.1.22", kCCAlgorithmAES, 24),
            ("2.16.840.1.101.3.4.1.42", kCCAlgorithmAES, 32), ("1.2.840.113549.3.7", kCCAlgorithm3DES, 24)
        ]
        let cipherFields = parameters[1].children
        let derivation = parameters[0].children[1].children
        guard derivation.count >= 2, let cipher = known.first(where: { self.identifier($0.0) == cipherFields[0].content }) else {
            throw RealGramInstallerError.unreadableCertificate("cipher " + cipherFields[0].content.map { String(format: "%02x", $0) }.joined())
        }
        var hash = Hash.named(self.identifier("1.3.14.3.2.26"))
        if let field = derivation.dropFirst(2).first(where: { $0.tag == 0x30 }), let name = field.children.first {
            hash = Hash.named(name.content)
        }
        guard let hash else {
            throw RealGramInstallerError.unreadableCertificate("prf")
        }
        let salt = [UInt8](self.octets(derivation[0]))
        let secret = Array(password.utf8).map { Int8(bitPattern: $0) }
        var key = Data(count: cipher.keyLength)
        let status = key.withUnsafeMutableBytes { target in
            return CCKeyDerivationPBKDF(CCPBKDFAlgorithm(kCCPBKDF2), secret, secret.count, salt, salt.count, CCPseudoRandomAlgorithm(hash.prf), UInt32(clamping: self.number(derivation[1])), target.bindMemory(to: UInt8.self).baseAddress, cipher.keyLength)
        }
        guard status == kCCSuccess else {
            throw RealGramInstallerError.unreadableCertificate("pbkdf2 \(status)")
        }
        guard let result = self.decrypt(data, algorithm: cipher.algorithm, key: key, vector: self.octets(cipherFields[1])) else {
            throw RealGramInstallerError.wrongPassword
        }
        return result
    }

    /// nil when the result is no ASN.1: the password was wrong.
    private static func decrypt(_ data: Data, algorithm: Int, key: Data, vector: Data) -> Data? {
        var result = Data(count: data.count + 16)
        let capacity = result.count
        var count = 0
        let status = result.withUnsafeMutableBytes { target in
            return data.withUnsafeBytes { source in
                return key.withUnsafeBytes { key in
                    return vector.withUnsafeBytes { vector in
                        return CCCrypt(CCOperation(kCCDecrypt), CCAlgorithm(algorithm), CCOptions(kCCOptionPKCS7Padding), key.baseAddress, key.count, vector.baseAddress, source.baseAddress, source.count, target.baseAddress, capacity, &count)
                    }
                }
            }
        }
        guard status == kCCSuccess else {
            return nil
        }
        let value = Data(result.prefix(count))
        guard value.first == 0x30, (try? DER.parse(value)) != nil else {
            return nil
        }
        return value
    }
}
