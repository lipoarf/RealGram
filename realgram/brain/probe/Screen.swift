import LiteRTLM
import UIKit

final class ProbeController: UIViewController, UITextFieldDelegate {
    private let status = UILabel()
    private let progress = UIProgressView(progressViewStyle: .default)
    private let downloadButton = UIButton(configuration: .filled())
    private let videoButton = UIButton(configuration: .filled())
    private let processorButton = UIButton(configuration: .tinted())
    private let stopButton = UIButton(configuration: .tinted())
    private let field = UITextField()
    private let journal = UITextView()
    private let copyButton = UIButton(configuration: .gray())

    private var brain: Brain?
    private var brainBackend = Backend.gpu
    private var checkTask: Task<Brain, Error>?
    private var isBusy = false {
        didSet {
            UIApplication.shared.isIdleTimerDisabled = self.isBusy
            self.showButtons()
        }
    }

    override func viewDidLoad() {
        super.viewDidLoad()
        self.view.backgroundColor = .systemBackground
        self.status.numberOfLines = 0
        self.status.font = .preferredFont(forTextStyle: .headline)
        self.journal.isEditable = false
        self.journal.font = .monospacedSystemFont(ofSize: 12.0, weight: .regular)
        self.journal.backgroundColor = .secondarySystemBackground
        self.journal.layer.cornerRadius = 12.0
        self.journal.alwaysBounceVertical = true
        self.journal.keyboardDismissMode = .interactive
        self.field.borderStyle = .roundedRect
        self.field.placeholder = "Прикажите Джарвису что-нибудь"
        self.field.returnKeyType = .send
        self.field.delegate = self

        self.downloadButton.configuration?.title = "1. Скачать модель, 2,5 ГБ"
        self.downloadButton.configuration?.subtitle = "Лучше по Wi-Fi. Экран можно погасить."
        self.videoButton.configuration?.title = "2. Проверить"
        self.videoButton.configuration?.subtitle = "на видеочипе"
        self.processorButton.configuration?.title = "3. Проверить"
        self.processorButton.configuration?.subtitle = "на процессоре"
        self.stopButton.configuration?.title = "Остановить"
        self.stopButton.configuration?.subtitle = "проверка прервётся"
        self.copyButton.configuration?.title = "Скопировать отчёт"
        self.downloadButton.addAction(UIAction(handler: { _ in
            ModelFile.shared.download()
        }), for: .touchUpInside)
        self.videoButton.addAction(UIAction(handler: { [weak self] _ in
            self?.check(.gpu)
        }), for: .touchUpInside)
        self.processorButton.addAction(UIAction(handler: { [weak self] _ in
            self?.check(.cpu())
        }), for: .touchUpInside)
        self.stopButton.addAction(UIAction(handler: { [weak self] _ in
            // The question being answered now finishes, the rest are not asked.
            self?.stopButton.isEnabled = false
            self?.status.text = "Останавливаю…"
            self?.checkTask?.cancel()
        }), for: .touchUpInside)
        self.copyButton.addAction(UIAction(handler: { [weak self] _ in
            UIPasteboard.general.string = Journal.shared.text
            self?.copyButton.configuration?.title = "Скопировано"
        }), for: .touchUpInside)

        let checks = UIStackView(arrangedSubviews: [self.videoButton, self.processorButton])
        checks.spacing = 10.0
        checks.distribution = .fillEqually
        let stack = UIStackView(arrangedSubviews: [self.status, self.progress, self.downloadButton, checks, self.stopButton, self.field, self.journal, self.copyButton])
        stack.axis = .vertical
        stack.spacing = 12.0
        stack.translatesAutoresizingMaskIntoConstraints = false
        self.view.addSubview(stack)
        let guide = self.view.safeAreaLayoutGuide
        NSLayoutConstraint.activate([
            stack.topAnchor.constraint(equalTo: guide.topAnchor, constant: 16.0),
            stack.leadingAnchor.constraint(equalTo: guide.leadingAnchor, constant: 16.0),
            stack.trailingAnchor.constraint(equalTo: guide.trailingAnchor, constant: -16.0),
            stack.bottomAnchor.constraint(equalTo: self.view.keyboardLayoutGuide.topAnchor, constant: -10.0)
        ])

        Journal.shared.changed = { [weak self] text in
            self?.showJournal(text)
        }
        Journal.shared.add("запуск: \(ProbeController.device), iOS \(UIDevice.current.systemVersion), памяти в телефоне \(megabytes(ProcessInfo.processInfo.physicalMemory))")
        if let step = Journal.shared.step {
            Journal.shared.step = nil
            Journal.shared.add("ОБОРВАЛОСЬ в прошлый раз: \(step). Скорее всего, iOS закрыла приложение из-за памяти.")
        }
        ModelFile.shared.changed = { [weak self] state in
            self?.show(state)
        }
        self.show(ModelFile.shared.state)
        ModelFile.shared.restore()
        NotificationCenter.default.addObserver(forName: UIApplication.didReceiveMemoryWarningNotification, object: nil, queue: .main, using: { _ in
            Journal.shared.add("iOS предупреждает: памяти мало, занято \(megabytes(Meter.used))")
        })
    }

    private static var device: String {
        var system = utsname()
        uname(&system)
        return withUnsafeBytes(of: &system.machine, { String(decoding: $0.prefix(while: { $0 != 0 }), as: UTF8.self) })
    }

    private func show(_ state: ModelFile.State) {
        self.progress.isHidden = true
        switch state {
        case let .missing(reason):
            self.status.text = reason ?? "Модель скачивается один раз, дальше интернет не нужен."
        case let .loading(value):
            self.status.text = "Скачиваю модель: \(Int(value * 100.0))%"
            self.progress.isHidden = false
            self.progress.progress = Float(value)
        case .checking:
            self.status.text = "Проверяю файл…"
        case .ready:
            self.status.text = "Модель на месте. Нажмите «Проверить» и не сворачивайте приложение."
        }
        self.showButtons()
    }

    private func showButtons() {
        var isReady = false
        var isMissing = false
        switch ModelFile.shared.state {
        case .ready:
            isReady = true
        case .missing:
            isMissing = true
        default:
            break
        }
        self.downloadButton.isHidden = isReady
        self.downloadButton.isEnabled = isMissing
        self.stopButton.isHidden = !self.isBusy
        self.stopButton.isEnabled = self.isBusy
        self.videoButton.isEnabled = isReady && !self.isBusy
        self.processorButton.isEnabled = isReady && !self.isBusy
        self.field.isEnabled = isReady && !self.isBusy
    }

    private func showJournal(_ text: String) {
        self.copyButton.configuration?.title = "Скопировать отчёт"
        self.journal.text = text
        self.journal.scrollRangeToVisible(NSRange(location: max(0, text.utf16.count - 1), length: 1))
    }

    private func check(_ backend: Backend) {
        guard self.checkTask == nil else {
            return
        }
        self.isBusy = true
        self.brainBackend = backend
        // Two loaded models would not fit.
        self.brain = nil
        let started = Date()
        let task = Task.detached(priority: .userInitiated, operation: { () async throws -> Brain in
            return try await examine(model: ModelFile.url.path, backend: backend, progress: { step in
                DispatchQueue.main.async {
                    self.status.text = "Проверяю: \(step)…"
                }
            })
        })
        self.checkTask = task
        Task.detached(priority: .userInitiated, operation: { [weak self] in
            let result = await task.result
            DispatchQueue.main.async {
                self?.finish(result, since: started)
            }
        })
    }

    /// The check is over, whether it answered everything, broke down or was stopped.
    private func finish(_ result: Result<Brain, any Error>, since started: Date) {
        self.checkTask = nil
        switch result {
        case let .success(brain):
            self.brain = brain
            self.status.text = "Готово за \(Int(Date().timeIntervalSince(started))) с. Скопируйте отчёт и пришлите его. Теперь можно приказывать самому."
        case let .failure(error):
            Journal.shared.step = nil
            if error is CancellationError || (error as? ProbeError) == .cancelled {
                Journal.shared.add("ОСТАНОВЛЕНО: больше не проверяю, занято \(megabytes(Meter.used)).")
                self.status.text = "Остановлено. Нажмите «Проверить» ещё раз, когда будет время."
            } else {
                Journal.shared.add("ОШИБКА: \(error.localizedDescription)")
                self.status.text = "Не получилось. Скопируйте отчёт и пришлите его."
            }
        }
        self.isBusy = false
    }

    func textFieldShouldReturn(_ textField: UITextField) -> Bool {
        let text = (textField.text ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty, !self.isBusy else {
            return false
        }
        textField.text = nil
        self.isBusy = true
        self.status.text = "Думаю…"
        let loaded = self.brain
        // The same backend the loaded model runs on, or the video chip when it has to be loaded now.
        let backend = loaded == nil ? Backend.gpu : self.brainBackend
        Task.detached(priority: .userInitiated, operation: {
            var brain = loaded
            do {
                Journal.shared.step = "\(backend.name): свой вопрос"
                let ready: Brain
                if let loaded {
                    ready = loaded
                } else {
                    ready = try await Brain.load(model: ModelFile.url.path, backend: backend)
                }
                brain = ready
                let started = Date()
                let answer = try await ready.ask(text, system: Questions.shared.system, tools: Questions.shared.tools)
                Journal.shared.add("ВЫ: \(text)\nДЖАРВИС, \(String(format: "%.1f", Date().timeIntervalSince(started))) с: \(answer.shown)")
            } catch let error {
                Journal.shared.add("ОШИБКА: \(error.localizedDescription)")
            }
            Journal.shared.step = nil
            let result = brain
            DispatchQueue.main.async {
                self.brain = result
                self.status.text = "Команды здесь только показываются, никому ничего не отправляется."
                self.isBusy = false
            }
        })
        return false
    }
}
