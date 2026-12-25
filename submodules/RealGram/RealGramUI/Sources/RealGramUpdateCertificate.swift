import Foundation
import UIKit
import UniformTypeIdentifiers
import Display
import AsyncDisplayKit
import SwiftSignalKit
import TelegramPresentationData
import PresentationDataUtils
import AccountContext
import RealGramCore
import RealGramIcons
import RealGramInstaller

/// The certificate RealGram signs its own updates with. The user gives it once: everything else, down to which
/// certificate it has to be, is in the copy the signing app has installed. Main queue only.
final class RealGramUpdateCertificate {
    enum State: Equatable {
        /// Not looked at yet.
        case unknown
        /// This copy has no profile, as in a simulator: there is nothing to go by.
        case unavailable
        case missing
        /// The certificate's name.
        case ready(String)
    }

    static let shared = RealGramUpdateCertificate()

    private let statePromise = ValuePromise<State>(.unknown, ignoreRepeated: true)
    private(set) var state: State = .unknown {
        didSet {
            self.statePromise.set(self.state)
        }
    }
    private(set) var identity: RealGramSigningIdentity?
    /// Tells one installed certificate from another, so that a new one is asked for again.
    private(set) var installedKey = ""

    static let installed = RealGramInstalledApp(url: Bundle.main.bundleURL)

    var stateSignal: Signal<State, NoError> {
        return self.statePromise.get()
    }

    var isReady: Bool {
        return self.identity != nil
    }

    /// Opening a certificate takes a moment, so it is not done on the main queue.
    func load(completion: @escaping (State) -> Void) {
        if self.state != .unknown {
            completion(self.state)
            return
        }
        DispatchQueue.global(qos: .userInitiated).async {
            let profile = RealGramUpdateCertificate.installed.profile
            var identity = RealGramCertificateStore.load()
            if let value = identity, (try? RealGramUpdateCertificate.installed.check(value)) == nil {
                // The app was signed with another certificate since.
                identity = nil
            }
            let result = identity
            DispatchQueue.main.async {
                if self.state == .unknown {
                    self.installedKey = profile.map { "\($0.name)|\(Int($0.expires.timeIntervalSince1970))" } ?? ""
                    self.identity = result
                    self.state = profile == nil ? .unavailable : (result.map { .ready($0.name) } ?? .missing)
                }
                completion(self.state)
            }
        }
    }

    /// Takes a .p12, if it is the one this copy is signed with.
    func use(_ data: Data, password: String, completion: @escaping (Result<String, RealGramInstallerError>) -> Void) {
        DispatchQueue.global(qos: .userInitiated).async {
            let result: Result<RealGramSigningIdentity, RealGramInstallerError>
            do {
                let identity = try RealGramSigningIdentity(p12: data, password: password)
                try RealGramUpdateCertificate.installed.check(identity)
                let status = RealGramCertificateStore.save(p12: data, password: password)
                result = status == errSecSuccess ? .success(identity) : .failure(.signingFailed("keychain \(status)"))
            } catch let error as RealGramInstallerError {
                result = .failure(error)
            } catch let error {
                result = .failure(.unreadableCertificate(error.localizedDescription))
            }
            DispatchQueue.main.async {
                switch result {
                case let .success(identity):
                    self.identity = identity
                    self.state = .ready(identity.name)
                    completion(.success(identity.name))
                case let .failure(error):
                    completion(.failure(error))
                }
            }
        }
    }

    func remove() {
        RealGramCertificateStore.remove()
        self.identity = nil
        if self.state != .unavailable {
            self.state = .missing
        }
    }
}

/// What went wrong, for the user.
func realGramInstallerErrorText(_ presentationData: PresentationData, _ error: RealGramInstallerError) -> String {
    let t: (String, String) -> String = { russian, english in
        return RealGramStrings.t(presentationData, russian, english)
    }
    switch error {
    case .wrongPassword:
        return t("Пароль не подходит.", "The password is wrong.")
    case .unreadableCertificate("mobileprovision"):
        return t("Это профиль (.mobileprovision). Нужен второй файл из того же набора, .p12.", "This is a profile (.mobileprovision). The other file of the same set is needed, the .p12.")
    case .unreadableCertificate("zip without a .p12"):
        return t("В этом архиве нет файла .p12.", "There is no .p12 in this archive.")
    case .unreadableCertificate:
        return t("Это не сертификат. Нужен файл .p12 или архив .zip, в котором он лежит.", "This is not a certificate. A .p12 is needed, or a .zip with one in it.")
    case .otherCertificate:
        return t("Это другой сертификат. Нужен тот, которым RealGram подписан сейчас.", "This is another certificate. The one RealGram is signed with now is needed.")
    case .expiredCertificate:
        return t("Срок сертификата вышел. Подпишите RealGram новым в ESign.", "The certificate has expired. Sign RealGram with a new one in ESign.")
    case .notSigned:
        return t("В этой копии RealGram нет профиля.", "This copy of RealGram has no profile.")
    case .notEnoughSpace:
        return t("Не хватает места: нужно около 600 МБ.", "Not enough space: about 600 MB are needed.")
    case let .damagedPackage(details):
        return t("Файл обновления повреждён (\(details)).", "The update's file is damaged (\(details)).")
    case let .signingFailed(details):
        return t("Не получилось подписать (\(details)).", "Could not sign (\(details)).")
    case let .network(details):
        return t("Нет связи (\(details)).", "No connection (\(details)).")
    }
}

/// Gives the chosen file back; keeps itself alive while the picker is open.
private final class RealGramCertificatePicker: NSObject, UIDocumentPickerDelegate {
    private static var current: RealGramCertificatePicker?
    private let completion: (Data) -> Void

    private init(completion: @escaping (Data) -> Void) {
        self.completion = completion
    }

    static func present(context: AccountContext, completion: @escaping (Data) -> Void) {
        let delegate = RealGramCertificatePicker(completion: completion)
        self.current = delegate
        // Any file: a .p12 comes under several types, some of which iOS does not know.
        let picker = UIDocumentPickerViewController(forOpeningContentTypes: [.item], asCopy: true)
        picker.delegate = delegate
        context.sharedContext.applicationBindings.presentNativeController(picker)
    }

    func documentPicker(_ controller: UIDocumentPickerViewController, didPickDocumentsAt urls: [URL]) {
        RealGramCertificatePicker.current = nil
        guard let url = urls.first else {
            return
        }
        let size = (try? url.resourceValues(forKeys: [.fileSizeKey]))?.fileSize ?? 0
        // Too big for a certificate; empty data gets the same answer as any file that is none.
        let data = size > 5 * 1024 * 1024 ? Data() : ((try? Data(contentsOf: url)) ?? Data())
        // The picker is still on its way out, and nothing can be shown over it.
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.7, execute: {
            self.completion(data)
        })
    }

    func documentPickerWasCancelled(_ controller: UIDocumentPickerViewController) {
        RealGramCertificatePicker.current = nil
    }
}

/// Takes a certificate file, asking for the password unless it is one of the usual ones. `completion` gets the
/// certificate's name, or why it was not taken; nothing when the user gave up.
private func realGramUseCertificate(context: AccountContext, data: Data, completion: @escaping (Result<String, RealGramInstallerError>) -> Void) {
    func ask(isWrong: Bool) {
        let presentationData = context.sharedContext.currentPresentationData.with { $0 }
        let message = isWrong ? realGramInstallerErrorText(presentationData, .wrongPassword) : RealGramStrings.t(presentationData, "Его дал продавец вместе с файлом.", "The seller gave it with the file.")
        let alert = UIAlertController(title: RealGramStrings.t(presentationData, "Пароль от сертификата", "Certificate Password"), message: message, preferredStyle: .alert)
        alert.addTextField(configurationHandler: { field in
            field.isSecureTextEntry = true
        })
        alert.addAction(UIAlertAction(title: presentationData.strings.Common_Cancel, style: .cancel, handler: nil))
        alert.addAction(UIAlertAction(title: presentationData.strings.Common_Done, style: .default, handler: { [weak alert] _ in
            attempt([alert?.textFields?.first?.text ?? ""], isUsual: false)
        }))
        context.sharedContext.applicationBindings.presentNativeController(alert)
    }
    func attempt(_ passwords: [String], isUsual: Bool) {
        guard let password = passwords.first else {
            ask(isWrong: !isUsual)
            return
        }
        RealGramUpdateCertificate.shared.use(data, password: password, completion: { result in
            if case .failure(.wrongPassword) = result {
                attempt(Array(passwords.dropFirst()), isUsual: isUsual)
            } else {
                completion(result)
            }
        })
    }
    // Most are sold with one of these.
    attempt(["", "1"], isUsual: true)
}

/// Asks for the certificate, over whatever is on screen.
final class RealGramCertificateSheetController: RealGramSheetController {
    enum Purpose {
        /// After RealGram was installed.
        case launch
        /// An update is about to be downloaded.
        case update
        case settings
    }

    private let purpose: Purpose
    private var errorText: String?

    /// Whether there is a certificate now.
    var completion: ((Bool) -> Void)?

    init(context: AccountContext, purpose: Purpose) {
        self.purpose = purpose
        let presentationData = context.sharedContext.currentPresentationData.with { $0 }
        let t: (String, String) -> String = { russian, english in
            return RealGramStrings.t(presentationData, russian, english)
        }
        super.init(context: context, content: RealGramSheetContent(
            icon: RealGramIcons.heroIcon("key.fill", colors: RealGramIcons.violet, side: 84.0),
            title: t("Обновления без ESign", "Updates Without ESign"),
            subtitle: t("Выберите свой сертификат один раз", "Choose your certificate once"),
            items: [
                RealGramSheetContent.Item(icon: "doc.fill", title: t("Файл .p12", "A .p12 File"), text: t("Тот же, которым RealGram подписан сейчас. Подойдёт и архив .zip от продавца.", "The one RealGram is signed with now. The seller's .zip will do too.")),
                RealGramSheetContent.Item(icon: "lock.fill", title: t("Останется на этом iPhone", "Stays on This iPhone"), text: t("Хранится в связке ключей. Никуда не отправляется и не попадает в резервные копии.", "It is kept in the keychain. It is sent nowhere and is in no backup.")),
                RealGramSheetContent.Item(icon: "arrow.down.circle.fill", title: t("Дальше в два касания", "Two Taps From Then On"), text: t("«Обновить», «Установить», и новая версия готова. RealGram сам её скачает и подпишет.", "Update, Install, and the new version is there. RealGram downloads and signs it by itself."))
            ]
        ))
    }

    required init(coder aDecoder: NSCoder) {
        preconditionFailure()
    }

    override func updateButtons() {
        if case .ready = RealGramUpdateCertificate.shared.state, self.errorText == nil, self.isAdded {
            self.show(button: self.t("Готово", "Done"), later: nil, hint: self.t("Сертификат подходит. Следующую версию RealGram поставит сам.", "The certificate fits. RealGram will install the next version by itself."))
            return
        }
        let later: String
        switch self.purpose {
        case .launch:
            later = self.t("Позже", "Later")
        case .update:
            later = self.t("Обновить через ESign", "Update With ESign")
        case .settings:
            later = self.t("Отмена", "Cancel")
        }
        self.show(button: self.t("Выбрать сертификат", "Choose Certificate"), later: later, hint: self.errorText ?? self.t("Добавить его можно и позже: Настройки ▸ RealGram ▸ Обновления.", "You can add it later too: Settings ▸ RealGram ▸ Updates."))
    }

    private var isAdded = false

    override func buttonPressed() {
        if self.isAdded {
            self.close()
            return
        }
        RealGramCertificatePicker.present(context: self.context, completion: { [weak self] data in
            guard let self else {
                return
            }
            realGramUseCertificate(context: self.context, data: data, completion: { [weak self] result in
                guard let self else {
                    return
                }
                switch result {
                case .success:
                    self.isAdded = true
                    self.errorText = nil
                    UINotificationFeedbackGenerator().notificationOccurred(.success)
                case let .failure(error):
                    self.errorText = realGramInstallerErrorText(self.context.sharedContext.currentPresentationData.with { $0 }, error)
                    UINotificationFeedbackGenerator().notificationOccurred(.error)
                }
                self.updateButtons()
            })
        })
    }

    override func didClose() {
        self.completion?(self.isAdded)
    }
}

/// A certificate opened in a chat: offers to sign updates with it. False when the file is no certificate, or RealGram
/// has no use for one.
public func realGramOpenCertificate(context: AccountContext, fileName: String, data: () -> Data?, present: @escaping (ViewController) -> Void, openFile: @escaping () -> Void) -> Bool {
    let fileExtension = (fileName as NSString).pathExtension.lowercased()
    guard ["p12", "pfx", "zip"].contains(fileExtension), RealGramUpdateCertificate.shared.state != .unavailable, let data = data(), RealGramSigningIdentity.isCertificate(data) else {
        return false
    }
    let presentationData = context.sharedContext.currentPresentationData.with { $0 }
    let alert: (String) -> Void = { text in
        present(textAlertController(context: context, title: nil, text: text, actions: [TextAlertAction(type: .defaultAction, title: presentationData.strings.Common_OK, action: {})]))
    }
    present(realGramActionSheet(presentationData: presentationData, title: realGramText(context, "Это сертификат. RealGram может подписывать им свои обновления, чтобы вы не открывали ESign.", "This is a certificate. RealGram can sign its updates with it, so that you need not open ESign."), actions: [
        (realGramText(context, "Использовать для обновлений", "Use for Updates"), false, {
            RealGramUpdateCertificate.shared.load(completion: { _ in
                realGramUseCertificate(context: context, data: data, completion: { result in
                    switch result {
                    case .success:
                        alert(realGramText(context, "Сертификат подходит. Следующую версию RealGram поставит сам.", "The certificate fits. RealGram will install the next version by itself."))
                    case let .failure(error):
                        alert(realGramInstallerErrorText(presentationData, error))
                    }
                })
            })
        }),
        (realGramText(context, "Открыть файл", "Open File"), false, openFile)
    ]))
    return true
}
