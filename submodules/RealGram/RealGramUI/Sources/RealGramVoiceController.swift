import Foundation
import UIKit
import Display
import AsyncDisplayKit
import SwiftSignalKit
import TelegramPresentationData
import AccountContext
import RealGramCore
import RealGramIcons

private final class RealGramVoiceView: UIView {
    private let gradient = CAGradientLayer()
    private let halo = UIView()
    private let emblemView = UIImageView()
    let statusLabel = UILabel()
    let heardLabel = UILabel()
    let answerLabel = UILabel()
    private let hintLabel = UILabel()
    private let closeButton = UIButton(type: .system)

    var close: (() -> Void)?
    var tap: (() -> Void)?

    init(presentationData: PresentationData) {
        super.init(frame: CGRect())
        self.gradient.colors = [UIColor(rgb: 0x2b1a66).cgColor, UIColor(rgb: 0x0d0a1a).cgColor]
        self.layer.addSublayer(self.gradient)
        self.halo.backgroundColor = RealGramIcons.violet[0].withAlphaComponent(0.3)
        self.halo.isUserInteractionEnabled = false
        self.addSubview(self.halo)
        self.emblemView.image = RealGramIcons.aiEmblem(size: 120.0)
        self.addSubview(self.emblemView)

        self.statusLabel.font = UIFont.systemFont(ofSize: 22.0, weight: .bold)
        self.statusLabel.textColor = .white
        self.heardLabel.font = UIFont.systemFont(ofSize: 17.0)
        self.heardLabel.textColor = UIColor(white: 1.0, alpha: 0.65)
        self.answerLabel.font = UIFont.systemFont(ofSize: 20.0, weight: .medium)
        self.answerLabel.textColor = .white
        self.hintLabel.font = UIFont.systemFont(ofSize: 13.0)
        self.hintLabel.textColor = UIColor(white: 1.0, alpha: 0.5)
        self.hintLabel.text = RealGramStrings.t(presentationData, "Нажмите на экран, чтобы перебить ИИ, закончить фразу или начать заново. Разговор сохраняется в чате с ИИ.", "Tap the screen to interrupt the AI, end a phrase or start again. The conversation is kept in the AI chat.")
        for label in [self.statusLabel, self.heardLabel, self.answerLabel, self.hintLabel] {
            label.textAlignment = .center
            label.numberOfLines = 0
            self.addSubview(label)
        }
        self.closeButton.setTitle(RealGramStrings.t(presentationData, "Закончить", "Finish"), for: .normal)
        self.closeButton.setTitleColor(.white, for: .normal)
        self.closeButton.titleLabel?.font = UIFont.systemFont(ofSize: 17.0, weight: .semibold)
        self.closeButton.backgroundColor = UIColor(white: 1.0, alpha: 0.15)
        self.closeButton.layer.cornerRadius = 25.0
        self.closeButton.addTarget(self, action: #selector(self.closePressed), for: .touchUpInside)
        self.addSubview(self.closeButton)
        self.addGestureRecognizer(UITapGestureRecognizer(target: self, action: #selector(self.tapped)))
    }

    required init?(coder: NSCoder) {
        preconditionFailure()
    }

    @objc private func closePressed() {
        self.close?()
    }

    @objc private func tapped() {
        self.tap?()
    }

    func setLevel(_ level: CGFloat) {
        UIView.animate(withDuration: 0.12, delay: 0.0, options: [.beginFromCurrentState, .allowUserInteraction], animations: {
            self.halo.transform = CGAffineTransform(scaleX: 1.0 + level * 0.7, y: 1.0 + level * 0.7)
        })
    }

    private func height(_ label: UILabel, width: CGFloat) -> CGFloat {
        return ceil(label.sizeThatFits(CGSize(width: width, height: 2000.0)).height)
    }

    func update(size: CGSize, insets: UIEdgeInsets) {
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        self.gradient.frame = CGRect(origin: CGPoint(), size: size)
        CATransaction.commit()
        let side = max(28.0, (size.width - 520.0) / 2.0) + max(insets.left, insets.right)
        let width = size.width - side * 2.0
        let bottom = size.height - max(20.0, insets.bottom)
        self.closeButton.frame = CGRect(x: side, y: bottom - 50.0, width: width, height: 50.0)
        let hintHeight = self.height(self.hintLabel, width: width)
        self.hintLabel.frame = CGRect(x: side, y: self.closeButton.frame.minY - 16.0 - hintHeight, width: width, height: hintHeight)

        let center = CGPoint(x: size.width / 2.0, y: insets.top + min(170.0, size.height * 0.22))
        self.halo.bounds = CGRect(x: 0.0, y: 0.0, width: 150.0, height: 150.0)
        self.halo.layer.cornerRadius = 75.0
        self.halo.center = center
        self.emblemView.frame = CGRect(x: center.x - 60.0, y: center.y - 60.0, width: 120.0, height: 120.0)
        var y = center.y + 150.0
        for label in [self.statusLabel, self.heardLabel, self.answerLabel] {
            let height = min(self.height(label, width: width), max(0.0, self.hintLabel.frame.minY - 12.0 - y))
            label.frame = CGRect(x: side, y: y, width: width, height: height)
            y += height + 16.0
        }
    }
}

/// A conversation aloud with the assistant: listens until a pause, thinks, answers by voice, listens again. The same
/// assistant and history as its chat.
private final class RealGramVoiceController: ViewController {
    private enum State {
        case idle
        case listening
        case thinking
        case speaking
    }

    private let context: AccountContext
    private let session: RealGramAIChatSession
    private let engine: RealGramVoiceEngine
    private var contentView: RealGramVoiceView?
    private var state: State = .idle
    private var idleTimerDisposable: Disposable?
    private var isStarted = false
    private var validLayout: ContainerViewLayout?

    init(context: AccountContext) {
        self.context = context
        self.session = RealGramAIChatSession.session(context: context, focusPeerId: nil)
        let presentationData = context.sharedContext.currentPresentationData.with { $0 }
        self.engine = RealGramVoiceEngine(context: context, language: RealGramStrings.isRussian(presentationData) ? "ru-RU" : "en-US")
        super.init(navigationBarPresentationData: nil)
        self.navigationPresentation = .modal
        self.statusBar.statusBarStyle = .White

        self.engine.onPartial = { [weak self] text in
            self?.show(heard: text, answer: "")
        }
        self.engine.onPhrase = { [weak self] text in
            guard let self else {
                return
            }
            self.show(heard: text, answer: "")
            self.set(.thinking)
            self.session.send(text)
        }
        self.engine.onSilence = { [weak self] in
            self?.set(.idle)
        }
        self.engine.onSpoken = { [weak self] in
            self?.listen()
        }
        self.engine.onLevel = { [weak self] level in
            self?.contentView?.setLevel(CGFloat(level))
        }
        self.engine.onProblem = { [weak self] problem in
            guard let self else {
                return
            }
            self.set(.idle)
            switch problem {
            case .noAccess:
                self.show(heard: "", answer: self.t("Нужен доступ к микрофону и распознаванию речи. Включите их: Настройки iPhone ▸ RealGram.", "Microphone and speech recognition access is needed. Turn them on: iPhone Settings ▸ RealGram."))
            case .unavailable:
                self.show(heard: "", answer: self.t("Сейчас не получается слушать. Возможно, идёт звонок или нет интернета.", "Listening does not work just now. There may be a call, or no internet."))
            }
        }
        self.session.onAnswer = { [weak self] answer in
            self?.answered(answer)
        }
    }

    required init(coder aDecoder: NSCoder) {
        preconditionFailure()
    }

    deinit {
        self.idleTimerDisposable?.dispose()
    }

    private func t(_ russian: String, _ english: String) -> String {
        return RealGramStrings.t(self.context.sharedContext.currentPresentationData.with { $0 }, russian, english)
    }

    override func loadDisplayNode() {
        self.displayNode = ASDisplayNode()
        let contentView = RealGramVoiceView(presentationData: self.context.sharedContext.currentPresentationData.with { $0 })
        self.contentView = contentView
        self.displayNode.view.addSubview(contentView)
        contentView.close = { [weak self] in
            self?.dismiss()
        }
        contentView.tap = { [weak self] in
            self?.tapped()
        }
        self.set(.idle)
        self.displayNodeDidLoad()
    }

    override func viewDidAppear(_ animated: Bool) {
        super.viewDidAppear(animated)
        if self.isStarted {
            return
        }
        self.isStarted = true
        self.idleTimerDisposable = self.context.sharedContext.applicationBindings.pushIdleTimerExtension()
        if !RealGramAISettings.shared.config.isReady {
            self.show(heard: "", answer: self.t("ИИ не настроен: добавьте ключ в настройках ИИ.", "The AI is not set up: add a key in AI Settings."))
            return
        }
        self.engine.start(completion: { [weak self] in
            self?.listen()
        })
    }

    override func viewDidDisappear(_ animated: Bool) {
        super.viewDidDisappear(animated)
        self.session.onAnswer = nil
        self.engine.finish()
        self.idleTimerDisposable?.dispose()
        self.idleTimerDisposable = nil
        self.isStarted = false
    }

    private func set(_ state: State) {
        self.state = state
        let text: String
        switch state {
        case .idle:
            text = self.t("Нажмите, чтобы говорить", "Tap to talk")
        case .listening:
            text = self.t("Слушаю", "Listening")
        case .thinking:
            text = self.t("Думаю…", "Thinking…")
        case .speaking:
            text = self.t("Отвечаю", "Answering")
        }
        self.contentView?.statusLabel.text = text
        self.contentView?.setLevel(state == .speaking ? 0.4 : 0.0)
        self.relayout()
    }

    private func show(heard: String, answer: String) {
        self.contentView?.heardLabel.text = heard
        self.contentView?.answerLabel.text = answer
        self.relayout()
    }

    private func listen() {
        self.set(.listening)
        self.engine.listen()
    }

    private func tapped() {
        switch self.state {
        case .idle, .speaking:
            if RealGramAISettings.shared.config.isReady {
                self.listen()
            }
        case .listening:
            self.engine.endPhrase()
        case .thinking:
            break
        }
    }

    private func answered(_ answer: String) {
        // One that came after the screen had been left idle or interrupted is in the chat.
        if self.state != .thinking {
            return
        }
        let (plain, _) = realGramParseAIMarkdown(answer)
        self.show(heard: self.contentView?.heardLabel.text ?? "", answer: plain)
        // Links and emoji are no good aloud.
        let words = plain.split(separator: " ").filter { !$0.contains("://") }.joined(separator: " ")
        let spoken = String(words.filter { character in
            return !(character.unicodeScalars.first?.properties.isEmojiPresentation ?? false)
        }).trimmingCharacters(in: .whitespacesAndNewlines)
        if spoken.isEmpty {
            self.listen()
            return
        }
        self.set(.speaking)
        self.engine.speak(spoken)
    }

    private func relayout() {
        if let layout = self.validLayout {
            self.updateLayout(layout)
        }
    }

    private func updateLayout(_ layout: ContainerViewLayout) {
        guard let contentView = self.contentView else {
            return
        }
        contentView.frame = CGRect(origin: CGPoint(), size: layout.size)
        let insets = layout.insets(options: [.statusBar])
        contentView.update(size: layout.size, insets: UIEdgeInsets(top: insets.top, left: layout.safeInsets.left, bottom: insets.bottom, right: layout.safeInsets.right))
    }

    override func containerLayoutUpdated(_ layout: ContainerViewLayout, transition: ContainedViewLayoutTransition) {
        super.containerLayoutUpdated(layout, transition: transition)
        self.validLayout = layout
        self.updateLayout(layout)
    }
}

/// RealGram ▸ Talk to the AI.
public func realGramVoiceController(context: AccountContext) -> ViewController {
    return RealGramVoiceController(context: context)
}
