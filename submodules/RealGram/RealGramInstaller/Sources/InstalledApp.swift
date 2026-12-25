import Foundation

/// The copy of an app that is installed now. The signing app has already put into it everything about this phone and
/// certificate but the private key: the profile, the bundle identifiers, what each part is allowed.
public struct RealGramInstalledApp {
    public let url: URL

    /// `url` is an .app folder.
    public init(url: URL) {
        self.url = url
    }

    public struct Profile: Equatable {
        public var name: String
        public var expires: Date
        /// The certificates the profile is for, DER.
        public var certificates: [Data]
    }

    /// The provisioning profile the app is installed with.
    public var profile: Profile? {
        guard let data = try? Data(contentsOf: self.url.appendingPathComponent("embedded.mobileprovision")) else {
            return nil
        }
        return RealGramInstalledApp.readProfile(data)
    }

    /// A profile is a signed plist; the plist is in it as it is.
    static func readProfile(_ data: Data) -> Profile? {
        guard let start = data.range(of: Data("<?xml".utf8)), let end = data.range(of: Data("</plist>".utf8), in: start.lowerBound ..< data.endIndex) else {
            return nil
        }
        guard let plist = try? PropertyListSerialization.propertyList(from: Data(data[start.lowerBound ..< end.upperBound]), options: [], format: nil) as? [String: Any], let certificates = plist["DeveloperCertificates"] as? [Data], let expires = plist["ExpirationDate"] as? Date else {
            return nil
        }
        return Profile(name: plist["Name"] as? String ?? "", expires: expires, certificates: certificates)
    }

    /// Whether an update signed with `identity` would install over this copy.
    public func check(_ identity: RealGramSigningIdentity, now: Date = Date()) throws {
        guard let profile = self.profile else {
            throw RealGramInstallerError.notSigned
        }
        guard profile.certificates.contains(identity.certificate) else {
            throw RealGramInstallerError.otherCertificate
        }
        guard profile.expires > now else {
            throw RealGramInstallerError.expiredCertificate
        }
    }

    func infoPlist(bundle: String) -> [String: Any]? {
        guard let data = self.file(bundle + "Info.plist") else {
            return nil
        }
        return try? PropertyListSerialization.propertyList(from: data, options: [], format: nil) as? [String: Any]
    }

    /// `path` counts from the .app folder.
    func file(_ path: String) -> Data? {
        return try? Data(contentsOf: self.url.appendingPathComponent(path), options: .mappedIfSafe)
    }
}
