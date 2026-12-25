import Foundation

/// Why an update could not be signed or installed.
public enum RealGramInstallerError: Error, Equatable {
    /// The file is not an app RealGram can sign; the text names the part that is wrong, for the log.
    case damagedPackage(String)
    /// The installed copy has no profile or signature of its own to go by.
    case notSigned
    case wrongPassword
    /// The file is not a .p12 with an RSA key; the text says what it is instead, for the log.
    case unreadableCertificate(String)
    /// A certificate other than the one this copy is signed with.
    case otherCertificate
    case expiredCertificate
    case signingFailed(String)
    case notEnoughSpace
    case network(String)
}
