import UIKit
import UniformTypeIdentifiers

// A small app to try on a phone what RealGram's own update does: takes the user's certificate, signs a copy of itself
// with a higher version and as big as RealGram, and installs it over itself. Compiled with RealGramInstaller's sources.

let documents = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]

final class Journal {
    static let shared = Journal()
    private let file = documents.appendingPathComponent("journal.txt")
    var changed: (() -> Void)?

    var text: String {
        return (try? String(contentsOf: self.file, encoding: .utf8)) ?? ""
    }

    func add(_ line: String) {
        let formatter = DateFormatter()
        formatter.dateFormat = "HH:mm:ss"
        // Written at once: the app is about to be killed.
        try? (self.text + formatter.string(from: Date()) + "  " + line + "\n").write(to: self.file, atomically: true, encoding: .utf8)
        self.changed?()
    }

    func clear() {
        try? FileManager.default.removeItem(at: self.file)
        self.changed?()
    }
}

let build = Int(Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String ?? "") ?? 0

func describe(_ error: Error) -> String {
    switch error as? RealGramInstallerError {
    case .wrongPassword:
        return "Пароль не подходит."
    case .unreadableCertificate("mobileprovision"):
        return "Это профиль (.mobileprovision). Нужен второй файл из того же набора, с окончанием .p12."
    case let .unreadableCertificate(details):
        return "Это не .p12: \(details)."
    case .otherCertificate:
        return "Это другой сертификат: приложение подписано не им. Нужен тот же .p12, что выбран в ESign."
    case .expiredCertificate:
        return "Срок сертификата вышел."
    case .notSigned:
        return "В приложении нет профиля. Установите его через ESign."
    case .notEnoughSpace:
        return "Не хватает места на телефоне."
    default:
        return "\(error)"
    }
}

/// The app's own files as an ipa of the next version. The filling makes it take as long to send as RealGram.
func makePackage() throws -> URL {
    let target = FileManager.default.temporaryDirectory.appendingPathComponent("probe.ipa")
    let writer = try ZipWriter(url: target)
    let root = Bundle.main.bundleURL.resolvingSymlinksInPath().path + "/"
    let files = FileManager.default.enumerator(atPath: root)?.compactMap { $0 as? String } ?? []
    for path in files where path != "Filling.bin" {
        var isFolder: ObjCBool = false
        guard FileManager.default.fileExists(atPath: root + path, isDirectory: &isFolder), !isFolder.boolValue else {
            continue
        }
        var data = try Data(contentsOf: URL(fileURLWithPath: root + path))
        if path == "Info.plist", var info = try PropertyListSerialization.propertyList(from: data, options: [], format: nil) as? [String: Any] {
            info["CFBundleVersion"] = String(build + 1)
            data = try PropertyListSerialization.data(fromPropertyList: info, format: .binary, options: 0)
        }
        try writer.add(path: "Payload/Probe.app/" + path, mode: path == "Probe" ? 0o100755 : 0o100644, data: data)
    }
    var filling = [UInt64](repeating: 0, count: 150 * 1024 * 1024 / 8)
    var state = UInt64(Date().timeIntervalSince1970)
    for index in filling.indices {
        state ^= state << 13
        state ^= state >> 7
        state ^= state << 17
        filling[index] = state
    }
    try writer.add(path: "Payload/Probe.app/Filling.bin", mode: 0o100644, data: filling.withUnsafeBytes { Data($0) })
    try writer.finish()
    return target
}

final class ProbeController: UIViewController, UIDocumentPickerDelegate {
    private let status = UILabel()
    private let certificateButton = UIButton(type: .system)
    private let updateButton = UIButton(type: .system)
    private let journal = UITextView()
    private var identity = RealGramCertificateStore.load()
    private var install: RealGramSelfInstall?

    override func viewDidLoad() {
        super.viewDidLoad()
        self.view.backgroundColor = .systemBackground

        let title = UILabel()
        title.text = "Проба обновления"
        title.font = .systemFont(ofSize: 28.0, weight: .bold)
        self.status.font = .systemFont(ofSize: 17.0)
        self.status.numberOfLines = 0

        var configuration = UIButton.Configuration.filled()
        configuration.buttonSize = .large
        self.certificateButton.configuration = configuration
        self.certificateButton.addTarget(self, action: #selector(self.pickCertificate), for: .touchUpInside)
        self.updateButton.configuration = configuration
        self.updateButton.configuration?.title = "2. Обновить это приложение"
        self.updateButton.addTarget(self, action: #selector(self.update), for: .touchUpInside)

        self.journal.isEditable = false
        self.journal.font = .monospacedSystemFont(ofSize: 12.0, weight: .regular)
        self.journal.backgroundColor = .secondarySystemBackground
        self.journal.layer.cornerRadius = 12.0

        let copyButton = UIButton(type: .system)
        copyButton.setTitle("Скопировать журнал", for: .normal)
        copyButton.addAction(UIAction(handler: { [weak copyButton] _ in
            UIPasteboard.general.string = Journal.shared.text
            copyButton?.setTitle("Скопировано", for: .normal)
        }), for: .touchUpInside)

        let stack = UIStackView(arrangedSubviews: [title, self.status, self.certificateButton, self.updateButton, self.journal, copyButton])
        stack.axis = .vertical
        stack.spacing = 14.0
        stack.translatesAutoresizingMaskIntoConstraints = false
        self.view.addSubview(stack)
        let guide = self.view.safeAreaLayoutGuide
        NSLayoutConstraint.activate([
            stack.topAnchor.constraint(equalTo: guide.topAnchor, constant: 20.0),
            stack.leadingAnchor.constraint(equalTo: guide.leadingAnchor, constant: 20.0),
            stack.trailingAnchor.constraint(equalTo: guide.trailingAnchor, constant: -20.0),
            stack.bottomAnchor.constraint(equalTo: guide.bottomAnchor, constant: -10.0)
        ])

        Journal.shared.changed = { [weak self] in
            self?.showJournal()
        }
        let expected = UserDefaults.standard.integer(forKey: "expected")
        UserDefaults.standard.removeObject(forKey: "expected")
        Journal.shared.add("запуск, версия \(build), iOS \(UIDevice.current.systemVersion), \(Bundle.main.bundleIdentifier ?? "")")
        if expected != 0 {
            Journal.shared.add(expected == build ? "ПОЛУЧИЛОСЬ: приложение обновило само себя" : "НЕ ПОЛУЧИЛОСЬ: ждали версию \(expected)")
        }
        self.showStatus(expected == 0 ? nil : (expected == build ? "Получилось! Приложение обновило само себя." : "Не получилось: версия осталась прежней."))
        self.showCertificate()
        self.showJournal()
    }

    private func showStatus(_ text: String?) {
        self.status.text = "Версия \(build)" + (text.map { ". \($0)" } ?? "")
    }

    private func showJournal() {
        self.journal.text = Journal.shared.text
        self.journal.scrollRangeToVisible(NSRange(location: max(0, self.journal.text.utf16.count - 1), length: 1))
    }

    private func showCertificate() {
        self.certificateButton.configuration?.title = self.identity == nil ? "1. Выбрать сертификат (.p12)" : "Сертификат выбран"
        self.certificateButton.configuration?.subtitle = self.identity?.name
        self.updateButton.isEnabled = self.identity != nil
    }

    private func alert(_ title: String, _ text: String) {
        let alert = UIAlertController(title: title, message: text, preferredStyle: .alert)
        alert.addAction(UIAlertAction(title: "ОК", style: .default))
        self.present(alert, animated: true)
    }

    @objc private func pickCertificate() {
        let picker = UIDocumentPickerViewController(forOpeningContentTypes: [.item], asCopy: true)
        picker.delegate = self
        self.present(picker, animated: true)
    }

    func documentPicker(_ controller: UIDocumentPickerViewController, didPickDocumentsAt urls: [URL]) {
        if let url = urls.first {
            self.open(url)
        }
    }

    func open(_ url: URL) {
        let isScoped = url.startAccessingSecurityScopedResource()
        let data = try? Data(contentsOf: url)
        if isScoped {
            url.stopAccessingSecurityScopedResource()
        }
        guard let data else {
            self.alert("Файл не открылся", url.lastPathComponent)
            return
        }
        let alert = UIAlertController(title: "Пароль от сертификата", message: url.lastPathComponent, preferredStyle: .alert)
        alert.addTextField(configurationHandler: { field in
            field.isSecureTextEntry = true
        })
        alert.addAction(UIAlertAction(title: "Отмена", style: .cancel))
        alert.addAction(UIAlertAction(title: "Готово", style: .default, handler: { [weak self, weak alert] _ in
            Journal.shared.add("файл \(url.lastPathComponent), \(data.count) байт")
            self?.use(data, password: alert?.textFields?.first?.text ?? "")
        }))
        self.present(alert, animated: true)
    }

    private func use(_ data: Data, password: String) {
        do {
            let identity = try RealGramSigningIdentity(p12: data, password: password)
            try RealGramInstalledApp(url: Bundle.main.bundleURL).check(identity)
            let status = RealGramCertificateStore.save(p12: data, password: password)
            Journal.shared.add(status == errSecSuccess ? "сертификат подходит, сохранён" : "сертификат подходит, но не сохранился: \(status)")
            self.identity = identity
            self.showCertificate()
        } catch let error {
            Journal.shared.add("сертификат: \(error)")
            self.alert("Сертификат не подошёл", describe(error))
        }
    }

    @objc private func update() {
        guard let identity = self.identity else {
            return
        }
        self.updateButton.isEnabled = false
        self.showStatus("Готовлю новую версию…")
        Journal.shared.add("собираю версию \(build + 1)")
        let installed = RealGramInstalledApp(url: Bundle.main.bundleURL)
        DispatchQueue.global(qos: .userInitiated).async {
            do {
                let started = Date()
                let package = try makePackage()
                let target = FileManager.default.temporaryDirectory.appendingPathComponent("signed.ipa")
                let signer = try RealGramPackageSigner(package: package, installed: installed, identity: identity)
                try signer.sign(to: target, progress: { _ in })
                try? FileManager.default.removeItem(at: package)
                let install = try RealGramSelfInstall(package: target, bundleIdentifier: signer.bundleIdentifier, version: signer.version, title: signer.title)
                let seconds = Int(Date().timeIntervalSince(started))
                DispatchQueue.main.async {
                    Journal.shared.add("подписано за \(seconds) с")
                    self.start(install)
                }
            } catch let error {
                DispatchQueue.main.async {
                    Journal.shared.add("ошибка: \(error)")
                    self.showStatus(describe(error))
                    self.updateButton.isEnabled = true
                }
            }
        }
    }

    private func start(_ install: RealGramSelfInstall) {
        self.install = install
        UserDefaults.standard.set(build + 1, forKey: "expected")
        install.log = { Journal.shared.add($0) }
        install.state = { [weak self] state in
            switch state {
            case .preparing:
                self?.showStatus("Готовлю установку…")
            case .asking:
                self?.showStatus("Нажмите «Установить» в вопросе iPhone.")
            case let .sending(value):
                self?.showStatus("Передаю iPhone: \(Int(value * 100.0))%")
            case .closing:
                self?.showStatus("Закрываюсь. Подождите минуту и откройте приложение снова.")
            case .declined, .unanswered:
                self?.showStatus("Установка отменена.")
                self?.updateButton.isEnabled = true
            case let .failed(error):
                self?.showStatus(describe(error))
                self?.updateButton.isEnabled = true
            }
        }
        install.start()
    }
}

final class AppDelegate: UIResponder, UIApplicationDelegate {
    func application(_ application: UIApplication, didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]?) -> Bool {
        if let folder = ProcessInfo.processInfo.environment["PROBE_CHECK"] {
            check(folder)
        }
        return true
    }

    func application(_ application: UIApplication, configurationForConnecting session: UISceneSession, options: UIScene.ConnectionOptions) -> UISceneConfiguration {
        let configuration = UISceneConfiguration(name: nil, sessionRole: session.role)
        configuration.delegateClass = SceneDelegate.self
        return configuration
    }

    func applicationWillTerminate(_ application: UIApplication) {
        Journal.shared.add("iOS закрывает приложение")
    }
}

final class SceneDelegate: UIResponder, UIWindowSceneDelegate {
    var window: UIWindow?

    func scene(_ scene: UIScene, willConnectTo session: UISceneSession, options connectionOptions: UIScene.ConnectionOptions) {
        guard let scene = scene as? UIWindowScene else {
            return
        }
        let window = UIWindow(windowScene: scene)
        window.rootViewController = ProbeController()
        window.makeKeyAndVisible()
        self.window = window
        self.scene(scene, openURLContexts: connectionOptions.urlContexts)
    }

    func sceneDidEnterBackground(_ scene: UIScene) {
        Journal.shared.add("приложение свёрнуто")
    }

    func scene(_ scene: UIScene, openURLContexts contexts: Set<UIOpenURLContext>) {
        if let url = contexts.first?.url, let controller = self.window?.rootViewController as? ProbeController {
            DispatchQueue.main.async {
                controller.open(url)
            }
        }
    }
}

/// What can be tried in a simulator: reading certificates, keeping one, and serving a file. `folder` has the .p12 files.
func check(_ folder: String) {
    func report(_ condition: Bool, _ text: String) {
        print((condition ? "ok: " : "FAILED: ") + text)
    }
    func error(_ data: Data, _ password: String) -> RealGramInstallerError? {
        do {
            let _ = try RealGramSigningIdentity(p12: data, password: password)
            return nil
        } catch let error {
            return error as? RealGramInstallerError
        }
    }
    for name in ["old", "new"] {
        guard let data = FileManager.default.contents(atPath: "\(folder)/\(name).p12") else {
            report(false, "no \(name).p12")
            continue
        }
        report(error(data, "1") == nil, "\(name).p12 opens: \(String(describing: error(data, "1")))")
        report(error(data, "2") == .wrongPassword, "\(name).p12 with a wrong password: \(String(describing: error(data, "2")))")
        let status = RealGramCertificateStore.save(p12: data, password: "1")
        report(status == errSecSuccess && RealGramCertificateStore.load()?.name == "RealGram Check", "\(name).p12 is kept: \(status)")
    }
    report(error(Data("no".utf8), "1") == .unreadableCertificate("2 bytes, 6e6f"), "not a .p12")
    RealGramCertificateStore.remove()
    report(RealGramCertificateStore.load() == nil, "the certificate is forgotten")

    let content = Data((0 ..< 3_000_000).map { UInt8(truncatingIfNeeded: $0 &* 31 >> 3) })
    let file = FileManager.default.temporaryDirectory.appendingPathComponent("served.bin")
    try? content.write(to: file)
    guard let server = try? RealGramInstallServer(file: file) else {
        report(false, "server")
        exit(1)
    }
    server.event = { event in
        if case .delivered = event {
            report(true, "delivery is noticed")
            RealGramInstallManifest.link(bundleIdentifier: "com.masezev.realgram.probe", version: "1.0", title: "Проба", completion: { result in
                print("manifest for our identifier: \(result)")
                RealGramInstallManifest.link(bundleIdentifier: "com.someone.messenger", version: "1.0", title: "Проба & Ко", completion: { result in
                    print("manifest for another identifier: \(result)")
                    withExtendedLifetime(server) {
                        print("CHECK FINISHED")
                        exit(0)
                    }
                })
            })
        }
    }
    server.start(completion: { result in
        print("server: \(result)")
        let url = URL(string: "http://127.0.0.1:\(RealGramInstallServer.port)/app.ipa")!
        var request = URLRequest(url: url)
        request.setValue("bytes=1000000-", forHTTPHeaderField: "Range")
        URLSession.shared.dataTask(with: request, completionHandler: { data, response, _ in
            report(data == content[1_000_000...] && (response as? HTTPURLResponse)?.statusCode == 206, "a part of the file")
            URLSession.shared.dataTask(with: url, completionHandler: { data, response, _ in
                report(data == content && (response as? HTTPURLResponse)?.statusCode == 200, "the whole file")
            }).resume()
        }).resume()
    })
}

UIApplicationMain(CommandLine.argc, CommandLine.unsafeArgv, nil, NSStringFromClass(AppDelegate.self))
