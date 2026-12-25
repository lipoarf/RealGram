import Foundation
import CryptoKit

/// Signs an ipa so that it installs over the copy that is installed: the same identifiers, profile and entitlements, the
/// new version's code and resources. Slow; call it off the main thread.
public final class RealGramPackageSigner {
    private let reader: ZipReader
    private let installed: RealGramInstalledApp
    private let signer: CodeSignature.Signer
    /// "Payload/<name>.app/".
    private let root: String
    private var entries: [String: ZipReader.Entry] = [:]
    /// What is written instead of the ipa's own files, or besides them. Paths count from the .app folder here and below.
    private var replaced: [String: Data] = [:]
    private var removed: Set<String> = []
    private var hashes: [String: (sha1: Data, sha256: Data)] = [:]

    /// The new version's identifier once signed, its version and name: what iOS is told of it.
    public private(set) var bundleIdentifier = ""
    public private(set) var version = ""
    public private(set) var title = ""

    public init(package: URL, installed: RealGramInstalledApp, identity: RealGramSigningIdentity) throws {
        self.reader = try ZipReader(url: package)
        self.installed = installed
        try installed.check(identity)

        guard let info = self.reader.entries.first(where: { entry in
            let parts = entry.path.split(separator: "/")
            return parts.count == 3 && parts[0] == "Payload" && parts[1].hasSuffix(".app") && parts[2] == "Info.plist"
        }) else {
            throw RealGramInstallerError.damagedPackage("Payload")
        }
        self.root = String(info.path.dropLast("Info.plist".count))
        for entry in self.reader.entries where entry.path.hasPrefix(self.root) && !entry.isDirectory {
            self.entries[String(entry.path.dropFirst(self.root.count))] = entry
        }

        // The certificates above the signer's own are in the signature the phone has already accepted.
        guard let installedInfo = installed.infoPlist(bundle: ""), let executable = installedInfo["CFBundleExecutable"] as? String, let image = installed.file(executable) else {
            throw RealGramInstallerError.notSigned
        }
        let chain = try CodeSignature.certificates(of: image).filter { $0 != identity.certificate }
        self.signer = CodeSignature.Signer(identity: identity, chain: chain)
    }

    /// Writes the signed ipa to `target`. `progress` gets 0 to 1.
    public func sign(to target: URL, progress: (Double) -> Void) throws {
        var bundles = self.entries.keys.filter { path in
            guard path.hasSuffix("/Info.plist") else {
                return false
            }
            let folder = path.dropLast("/Info.plist".count)
            return folder.hasSuffix(".framework") || folder.hasSuffix(".appex")
        }.map { String($0.dropLast("Info.plist".count)) }
        // Inner ones first: what is around them hashes them signed.
        bundles.sort(by: { ($0.split(separator: "/").count, $0) > ($1.split(separator: "/").count, $1) })
        bundles.append("")

        for path in self.entries.keys.sorted() where path.hasSuffix(".dylib") {
            let name = String((path as NSString).lastPathComponent.dropLast(".dylib".count))
            self.set(path, try CodeSignature.sign(try self.read(path), contents: CodeSignature.Contents(identifier: name), signer: self.signer))
        }
        for (index, bundle) in bundles.enumerated() {
            try autoreleasepool {
                try self.sign(bundle: bundle)
            }
            progress(Double(index + 1) / Double(bundles.count) * 0.7)
        }
        try self.write(to: target, progress: { progress(0.7 + $0 * 0.3) })
        progress(1.0)
    }

    private func sign(bundle: String) throws {
        let isApp = bundle.isEmpty
        let isProcess = isApp || bundle.hasSuffix(".appex/")
        guard var info = try PropertyListSerialization.propertyList(from: try self.read(bundle + "Info.plist"), options: [], format: nil) as? [String: Any], let executable = info["CFBundleExecutable"] as? String, var identifier = info["CFBundleIdentifier"] as? String else {
            throw RealGramInstallerError.damagedPackage(bundle + "Info.plist")
        }

        var entitlements: Data?
        if isProcess {
            guard let twin = self.installed.infoPlist(bundle: bundle), let twinIdentifier = twin["CFBundleIdentifier"] as? String, let twinExecutable = twin["CFBundleExecutable"] as? String, let image = self.installed.file(bundle + twinExecutable) else {
                if isApp {
                    throw RealGramInstallerError.notSigned
                }
                // The signing app was told to leave this extension out, or the profile has no room for it.
                for path in self.entries.keys where path.hasPrefix(bundle) {
                    self.removed.insert(path)
                }
                return
            }
            entitlements = try CodeSignature.entitlements(of: image)
            if isApp && entitlements == nil {
                throw RealGramInstallerError.notSigned
            }

            var isChanged = false
            if identifier != twinIdentifier {
                identifier = twinIdentifier
                info["CFBundleIdentifier"] = twinIdentifier
                isChanged = true
            }
            if isApp, let name = twin["CFBundleDisplayName"] as? String, info["CFBundleDisplayName"] as? String != name {
                info["CFBundleDisplayName"] = name
                isChanged = true
            }
            if isChanged {
                self.set(bundle + "Info.plist", try PropertyListSerialization.data(fromPropertyList: info, format: .binary, options: 0))
            }

            let profile = bundle + "embedded.mobileprovision"
            if let data = self.installed.file(profile) {
                self.set(profile, data)
            } else {
                self.removed.insert(profile)
            }
        }
        if isApp {
            self.bundleIdentifier = identifier
            self.version = info["CFBundleShortVersionString"] as? String ?? "1.0"
            self.title = info["CFBundleDisplayName"] as? String ?? info["CFBundleName"] as? String ?? executable
        }

        let resources = try self.codeResources(bundle: bundle, executable: executable)
        self.set(bundle + "_CodeSignature/CodeResources", resources)
        let contents = CodeSignature.Contents(identifier: identifier, entitlements: entitlements, infoPlist: try self.read(bundle + "Info.plist"), codeResources: resources)
        self.set(bundle + executable, try CodeSignature.sign(try self.read(bundle + executable), contents: contents, signer: self.signer))
    }

    /// The list of a bundle's files with their hashes, by the rules codesign has for iOS apps.
    private func codeResources(bundle: String, executable: String) throws -> Data {
        var files: [String: Any] = [:]
        var files2: [String: Any] = [:]
        let paths = Set(self.entries.keys).union(self.replaced.keys).subtracting(self.removed)
        for path in paths where path.hasPrefix(bundle) {
            let name = String(path.dropFirst(bundle.count))
            if name == executable || name.hasPrefix("_CodeSignature/") || name == ".DS_Store" || name.hasSuffix("/.DS_Store") || name.hasSuffix(".lproj/locversion.plist") {
                continue
            }
            let (sha1, sha256) = try self.hash(path)
            let isOptional = name.contains(".lproj/") && !name.hasPrefix("Base.lproj/")
            if isOptional {
                files[name] = ["hash": sha1, "optional": true] as [String: Any]
                files2[name] = ["hash2": sha256, "optional": true] as [String: Any]
            } else {
                files[name] = sha1
                if name != "Info.plist" && name != "PkgInfo" {
                    files2[name] = ["hash2": sha256]
                }
            }
        }
        let localizations: [String: Any] = [
            "^.*\\.lproj/": ["optional": true, "weight": 1000.0] as [String: Any],
            "^.*\\.lproj/locversion.plist$": ["omit": true, "weight": 1100.0] as [String: Any],
            "^Base\\.lproj/": ["weight": 1010.0]
        ]
        let rules = localizations.merging(["^.*": true, "^version.plist$": true], uniquingKeysWith: { $1 })
        let rules2 = localizations.merging([
            ".*\\.dSYM($|/)": ["weight": 11.0],
            "^(.*/)?\\.DS_Store$": ["omit": true, "weight": 2000.0] as [String: Any],
            "^.*": true,
            "^Info\\.plist$": ["omit": true, "weight": 20.0] as [String: Any],
            "^PkgInfo$": ["omit": true, "weight": 20.0] as [String: Any],
            "^embedded\\.provisionprofile$": ["weight": 20.0],
            "^version\\.plist$": ["weight": 20.0]
        ], uniquingKeysWith: { $1 })
        let plist: [String: Any] = ["files": files, "files2": files2, "rules": rules, "rules2": rules2]
        return try PropertyListSerialization.data(fromPropertyList: plist, format: .xml, options: 0)
    }

    // MARK: Files

    private func set(_ path: String, _ data: Data) {
        self.replaced[path] = data
        self.removed.remove(path)
        self.hashes[path] = nil
    }

    private func read(_ path: String) throws -> Data {
        if let data = self.replaced[path] {
            return data
        }
        guard let entry = self.entries[path] else {
            throw RealGramInstallerError.damagedPackage(path)
        }
        return try self.reader.read(entry)
    }

    private func hash(_ path: String) throws -> (sha1: Data, sha256: Data) {
        if let result = self.hashes[path] {
            return result
        }
        return try autoreleasepool {
            let data = try self.read(path)
            let result = (sha1: Data(Insecure.SHA1.hash(data: data)), sha256: Data(SHA256.hash(data: data)))
            self.hashes[path] = result
            return result
        }
    }

    private func write(to target: URL, progress: (Double) -> Void) throws {
        let writer = try ZipWriter(url: target)
        var written: Set<String> = []
        for (index, entry) in self.reader.entries.enumerated() {
            try autoreleasepool {
                let path = entry.path.hasPrefix(self.root) ? String(entry.path.dropFirst(self.root.count)) : nil
                if let path, self.isRemoved(path) {
                    return
                }
                if let path, let data = self.replaced[path] {
                    try writer.add(path: entry.path, mode: entry.mode, time: entry.time, data: data)
                    written.insert(path)
                } else {
                    try writer.copy(entry, from: self.reader)
                }
            }
            progress(Double(index + 1) / Double(self.reader.entries.count))
        }
        for path in self.replaced.keys.sorted() where !written.contains(path) && !self.isRemoved(path) {
            if let data = self.replaced[path] {
                try writer.add(path: self.root + path, mode: 0o100644, data: data)
            }
        }
        try writer.finish()
    }

    /// Whether a file is left out by itself or with the whole extension it is in.
    private func isRemoved(_ path: String) -> Bool {
        if let end = path.range(of: ".appex/"), self.removed.contains(String(path[..<end.upperBound]) + "Info.plist") {
            return true
        }
        return self.removed.contains(path)
    }
}
