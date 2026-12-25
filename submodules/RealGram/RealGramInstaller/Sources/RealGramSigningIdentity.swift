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
            throw RealGramInstallerError.unreadableCertificate
        }
    }

    /// Opens a .p12.
    public convenience init(p12: Data, password: String) throws {
        var items: CFArray?
        let status = SecPKCS12Import(p12 as CFData, [kSecImportExportPassphrase as String: password] as CFDictionary, &items)
        if status == errSecAuthFailed || status == errSecPkcs12VerifyFailure {
            throw RealGramInstallerError.wrongPassword
        }
        guard status == errSecSuccess, let list = items as? [[String: Any]] else {
            throw RealGramInstallerError.unreadableCertificate
        }
        for item in list {
            guard let value = item[kSecImportItemIdentity as String], CFGetTypeID(value as CFTypeRef) == SecIdentityGetTypeID() else {
                continue
            }
            let identity = value as! SecIdentity
            var certificate: SecCertificate?
            var key: SecKey?
            if SecIdentityCopyCertificate(identity, &certificate) == errSecSuccess, SecIdentityCopyPrivateKey(identity, &key) == errSecSuccess, let certificate, let key {
                try self.init(certificate: SecCertificateCopyData(certificate) as Data, key: key)
                return
            }
        }
        throw RealGramInstallerError.unreadableCertificate
    }

    func sign(_ data: Data) throws -> Data {
        var error: Unmanaged<CFError>?
        guard let signature = SecKeyCreateSignature(self.key, .rsaSignatureMessagePKCS1v15SHA256, data as CFData, &error) else {
            throw RealGramInstallerError.signingFailed(error.map { String(describing: $0.takeRetainedValue()) } ?? "key")
        }
        return signature as Data
    }
}
