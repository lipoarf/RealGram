import Foundation
import Security

/// A certificate with its private key.
public final class RealGramSigningIdentity {
    /// The certificate itself, DER.
    public let certificate: Data
    let key: SecKey
    let fields: CertificateFields

    public var name: String {
        return self.fields.commonName
    }

    public init(certificate: Data, key: SecKey) throws {
        self.certificate = certificate
        self.key = key
        self.fields = try CertificateFields(certificate: certificate)
        guard SecKeyIsAlgorithmSupported(key, .sign, .rsaSignatureMessagePKCS1v15SHA256) else {
            throw RealGramInstallerError.unreadableCertificate("key is not RSA")
        }
    }

    /// Opens a .p12, or a zip with one in it, which is how certificates are often sent.
    public convenience init(p12: Data, password: String) throws {
        let value = try PKCS12.open(try RealGramSigningIdentity.unpack(p12), password: password)
        try self.init(certificate: value.certificate, key: value.key)
    }

    fileprivate static func unpack(_ file: Data) throws -> Data {
        guard file.starts(with: Data("PK".utf8)) else {
            return file
        }
        let reader = try ZipReader(data: file)
        let found = reader.entries.first(where: { !$0.path.hasPrefix("__MACOSX/") && ($0.path.lowercased().hasSuffix(".p12") || $0.path.lowercased().hasSuffix(".pfx")) })
        guard let found else {
            throw RealGramInstallerError.unreadableCertificate("zip without a .p12")
        }
        return try reader.read(found)
    }

    func sign(_ data: Data) throws -> Data {
        var error: Unmanaged<CFError>?
        guard let signature = SecKeyCreateSignature(self.key, .rsaSignatureMessagePKCS1v15SHA256, data as CFData, &error) else {
            throw RealGramInstallerError.signingFailed(error.map { String(describing: $0.takeRetainedValue()) } ?? "key")
        }
        return signature as Data
    }
}

public extension RealGramSigningIdentity {
    /// Whether a file looks like a .p12, or a zip with one in it, without its password.
    static func isCertificate(_ data: Data) -> Bool {
        guard data.count < 5 * 1024 * 1024 else {
            return false
        }
        if data.starts(with: Data("PK".utf8)) {
            return (try? self.unpack(data)) != nil
        }
        // A version, 3, then what is kept.
        guard let parts = (try? DER.parse(data))?.first?.children, parts.count >= 2 else {
            return false
        }
        return parts[0].tag == 0x02 && parts[0].content == Data([3])
    }
}
