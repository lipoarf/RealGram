import Foundation

/// The plist that tells iOS where to get an app. iOS takes it only over https with a certificate it trusts, which a phone
/// cannot have for itself, so it comes from the internet; the app it points to is on the phone.
public enum RealGramInstallManifest {
    /// RealGram's own, which realgram/publish-update.py writes for the usual identifier; and a public service that writes
    /// the same for any other one. The service learns the identifier, name and version, nothing else.
    static func sources(bundleIdentifier: String, version: String, title: String) -> [URL] {
        var result: [URL] = []
        if let name = bundleIdentifier.addingPercentEncoding(withAllowedCharacters: .alphanumerics.union(CharacterSet(charactersIn: ".-"))), let url = URL(string: "https://raw.githubusercontent.com/lipoarf/RealGram-updates/main/install/\(name).plist") {
            result.append(url)
        }
        var service = URLComponents()
        service.scheme = "https"
        service.host = "api.palera.in"
        service.path = "/genPlist"
        service.queryItems = [
            URLQueryItem(name: "bundleid", value: bundleIdentifier),
            URLQueryItem(name: "name", value: title),
            URLQueryItem(name: "version", value: version),
            URLQueryItem(name: "fetchurl", value: self.packageAddress)
        ]
        if let url = service.url {
            result.append(url)
        }
        return result
    }

    static let packageAddress = "http://127.0.0.1:\(RealGramInstallServer.port)/app.ipa"

    /// Whether a manifest installs what it should: another address in it would install somebody else's app.
    static func isValid(_ data: Data, bundleIdentifier: String) -> Bool {
        guard let plist = try? PropertyListSerialization.propertyList(from: data, options: [], format: nil) as? [String: Any], let items = plist["items"] as? [[String: Any]], items.count == 1, let assets = items[0]["assets"] as? [[String: Any]], let metadata = items[0]["metadata"] as? [String: Any] else {
            return false
        }
        let packages = assets.filter { $0["kind"] as? String == "software-package" }
        return packages.count == 1 && packages[0]["url"] as? String == self.packageAddress && metadata["bundle-identifier"] as? String == bundleIdentifier
    }

    /// The link that makes iOS offer to install the app, from the first source that answers as it should. `completion` is
    /// called on the main queue.
    public static func link(bundleIdentifier: String, version: String, title: String, completion: @escaping (Result<(link: URL, source: String), RealGramInstallerError>) -> Void) {
        self.link(sources: self.sources(bundleIdentifier: bundleIdentifier, version: version, title: title), bundleIdentifier: bundleIdentifier, completion: completion)
    }

    private static func link(sources: [URL], bundleIdentifier: String, completion: @escaping (Result<(link: URL, source: String), RealGramInstallerError>) -> Void) {
        guard let source = sources.first else {
            completion(.failure(.network("manifest")))
            return
        }
        var request = URLRequest(url: source, cachePolicy: .reloadIgnoringLocalCacheData)
        request.timeoutInterval = 15.0
        URLSession.shared.dataTask(with: request, completionHandler: { data, response, _ in
            DispatchQueue.main.async {
                if (response as? HTTPURLResponse)?.statusCode == 200, let data, self.isValid(data, bundleIdentifier: bundleIdentifier), let link = self.itemServicesLink(manifest: source) {
                    completion(.success((link, source.host ?? "")))
                } else {
                    self.link(sources: Array(sources.dropFirst()), bundleIdentifier: bundleIdentifier, completion: completion)
                }
            }
        }).resume()
    }

    static func itemServicesLink(manifest: URL) -> URL? {
        guard let address = manifest.absoluteString.addingPercentEncoding(withAllowedCharacters: .alphanumerics.union(CharacterSet(charactersIn: "-._~"))) else {
            return nil
        }
        return URL(string: "itms-services://?action=download-manifest&url=\(address)")
    }
}
