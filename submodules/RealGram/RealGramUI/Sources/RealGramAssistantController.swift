import Foundation
import UIKit
import AsyncDisplayKit
import Display
import SwiftSignalKit
import TelegramCore
import TelegramPresentationData
import PresentationDataUtils
import AccountContext
import RealGramCore
import RealGramIcons

private enum RealGramAssistantItem {
    case user(String)
    case assistant(String)
    case action(String)
    case error(String)
}

/// A message bubble: text that can be copied with a long press.
private final class RealGramAssistantBubbleView: UIView, UIContextMenuInteractionDelegate {
    let label = UILabel()
    private let copyTitle: String

    init(text: String, copyTitle: String) {
        self.copyTitle = copyTitle
        super.init(frame: CGRect())
        self.label.numberOfLines = 0
        self.label.text = text
        self.addSubview(self.label)
        self.layer.cornerRadius = 18.0
        self.layer.cornerCurve = .continuous
        self.addInteraction(UIContextMenuInteraction(delegate: self))
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    func contextMenuInteraction(_ interaction: UIContextMenuInteraction, configurationForMenuAtLocation location: CGPoint) -> UIContextMenuConfiguration? {
        let text = self.label.text ?? ""
        let copyTitle = self.copyTitle
        return UIContextMenuConfiguration(identifier: nil, previewProvider: nil, actionProvider: { _ in
            return UIMenu(title: "", children: [
                UIAction(title: copyTitle, image: UIImage(systemName: "doc.on.doc"), handler: { _ in
                    UIPasteboard.general.string = text
                })
            ])
        })
    }
}

/// The assistant's screen: a chat with the AI, which can act on the account (`RealGramAIAgent`).
private final class RealGramAssistantView: UIView, UITextViewDelegate {
    private let context: AccountContext
    private var presentationData: PresentationData
    private let opensFromChat: Bool

    let scrollView = UIScrollView()
    private let inputBackground = UIView()
    private let inputSeparator = UIView()
    private let textField = UITextView()
    private let placeholder = UILabel()
    private let sendButton = UIButton(type: .system)
    private let emptyView = UIView()
    private let emblem = UIImageView()
    private let emptyTitle = UILabel()
    private let emptyText = UILabel()
    private var suggestionButtons: [UIButton] = []
    private let setupButton = UIButton(type: .system)
    private var bubbleViews: [UIView] = []
    private let typingView = UIView()
    private let typingLabel = UILabel()
    private let typingIndicator = UIActivityIndicatorView(style: .medium)

    var items: [RealGramAssistantItem] = []
    var isBusy = false
    var send: ((String) -> Void)?
    var stop: (() -> Void)?
    var openSettings: (() -> Void)?

    private var layoutState: (size: CGSize, top: CGFloat, bottom: CGFloat)?

    private func t(_ russian: String, _ english: String) -> String {
        return RealGramStrings.t(self.presentationData, russian, english)
    }

    init(context: AccountContext, presentationData: PresentationData, opensFromChat: Bool) {
        self.context = context
        self.presentationData = presentationData
        self.opensFromChat = opensFromChat
        super.init(frame: CGRect())

        let theme = presentationData.theme
        self.backgroundColor = theme.list.plainBackgroundColor

        self.scrollView.alwaysBounceVertical = true
        self.scrollView.keyboardDismissMode = .interactive
        self.addSubview(self.scrollView)

        self.emblem.image = RealGramIcons.aiEmblem(size: 72.0)
        self.emptyView.addSubview(self.emblem)
        self.emptyTitle.text = self.t("ИИ-ассистент RealGram", "RealGram AI Assistant")
        self.emptyTitle.font = UIFont.systemFont(ofSize: 22.0, weight: .bold)
        self.emptyTitle.textColor = theme.list.itemPrimaryTextColor
        self.emptyTitle.textAlignment = .center
        self.emptyView.addSubview(self.emptyTitle)
        self.emptyText.text = self.t("Читает ваши чаты, отвечает людям от вашего имени, пересказывает переписки и включает автоответ. Просто напишите, что сделать.", "Reads your chats, answers people for you, sums up conversations and switches auto-replies on. Just say what to do.")
        self.emptyText.font = UIFont.systemFont(ofSize: 15.0)
        self.emptyText.textColor = theme.list.itemSecondaryTextColor
        self.emptyText.textAlignment = .center
        self.emptyText.numberOfLines = 0
        self.emptyView.addSubview(self.emptyText)

        var suggestions: [String] = []
        if opensFromChat {
            suggestions.append(self.t("Перескажи этот чат", "Sum up this chat"))
            suggestions.append(self.t("Предложи ответ в этот чат", "Suggest a reply in this chat"))
            suggestions.append(self.t("Включи автоответ в этом чате", "Turn auto-reply on in this chat"))
        }
        suggestions.append(self.t("Что нового в моих непрочитанных чатах?", "What is new in my unread chats?"))
        suggestions.append(self.t("Кому я давно не отвечал?", "Who have I not answered for a while?"))
        for suggestion in suggestions {
            let button = UIButton(type: .system)
            button.setTitle(suggestion, for: .normal)
            button.titleLabel?.font = UIFont.systemFont(ofSize: 15.0, weight: .medium)
            button.titleLabel?.numberOfLines = 0
            button.titleLabel?.textAlignment = .center
            button.setTitleColor(theme.list.itemAccentColor, for: .normal)
            button.backgroundColor = theme.list.itemAccentColor.withAlphaComponent(0.1)
            button.layer.cornerRadius = 14.0
            button.addTarget(self, action: #selector(self.suggestionPressed(_:)), for: .touchUpInside)
            self.suggestionButtons.append(button)
            self.emptyView.addSubview(button)
        }

        self.setupButton.setTitle(self.t("Нужен API-ключ: открыть настройки ИИ", "An API key is needed: open AI settings"), for: .normal)
        self.setupButton.titleLabel?.font = UIFont.systemFont(ofSize: 15.0, weight: .semibold)
        self.setupButton.titleLabel?.numberOfLines = 0
        self.setupButton.titleLabel?.textAlignment = .center
        self.setupButton.setTitleColor(theme.list.itemDestructiveColor, for: .normal)
        self.setupButton.addTarget(self, action: #selector(self.setupPressed), for: .touchUpInside)
        self.emptyView.addSubview(self.setupButton)
        self.scrollView.addSubview(self.emptyView)

        self.typingView.backgroundColor = theme.list.itemBlocksBackgroundColor
        self.typingView.layer.cornerRadius = 18.0
        self.typingLabel.font = UIFont.systemFont(ofSize: 15.0)
        self.typingLabel.textColor = theme.list.itemSecondaryTextColor
        self.typingLabel.text = self.t("Думаю…", "Thinking…")
        self.typingView.addSubview(self.typingLabel)
        self.typingIndicator.color = theme.list.itemSecondaryTextColor
        self.typingView.addSubview(self.typingIndicator)

        self.inputBackground.backgroundColor = theme.rootController.navigationBar.opaqueBackgroundColor
        self.addSubview(self.inputBackground)
        self.inputSeparator.backgroundColor = theme.rootController.navigationBar.separatorColor
        self.inputBackground.addSubview(self.inputSeparator)

        self.textField.font = UIFont.systemFont(ofSize: 17.0)
        self.textField.textColor = theme.list.itemPrimaryTextColor
        self.textField.backgroundColor = theme.list.itemBlocksBackgroundColor
        self.textField.layer.cornerRadius = 18.0
        self.textField.layer.borderWidth = 1.0 / UIScreen.main.scale
        self.textField.layer.borderColor = theme.list.itemBlocksSeparatorColor.cgColor
        self.textField.textContainerInset = UIEdgeInsets(top: 8.0, left: 10.0, bottom: 8.0, right: 10.0)
        self.textField.keyboardAppearance = theme.rootController.keyboardColor.keyboardAppearance
        self.textField.delegate = self
        self.inputBackground.addSubview(self.textField)

        self.placeholder.text = self.t("Сообщение ИИ", "Message the AI")
        self.placeholder.font = UIFont.systemFont(ofSize: 17.0)
        self.placeholder.textColor = theme.list.itemPlaceholderTextColor
        self.inputBackground.addSubview(self.placeholder)

        self.sendButton.backgroundColor = theme.list.itemAccentColor
        self.sendButton.tintColor = .white
        self.sendButton.layer.cornerRadius = 18.0
        self.sendButton.addTarget(self, action: #selector(self.sendPressed), for: .touchUpInside)
        self.inputBackground.addSubview(self.sendButton)

        self.reload()
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    @objc private func suggestionPressed(_ button: UIButton) {
        if let title = button.title(for: .normal) {
            self.send?(title)
        }
    }

    @objc private func setupPressed() {
        self.openSettings?()
    }

    @objc private func sendPressed() {
        if self.isBusy {
            self.stop?()
            return
        }
        let text = self.textField.text.trimmingCharacters(in: .whitespacesAndNewlines)
        if text.isEmpty {
            return
        }
        self.textField.text = ""
        self.textViewDidChange(self.textField)
        self.send?(text)
    }

    func textViewDidChange(_ textView: UITextView) {
        self.placeholder.isHidden = !textView.text.isEmpty
        self.relayout()
    }

    func reload() {
        for view in self.bubbleViews {
            view.removeFromSuperview()
        }
        self.bubbleViews.removeAll()
        let theme = self.presentationData.theme
        let copyTitle = self.presentationData.strings.Conversation_ContextMenuCopy
        for item in self.items {
            switch item {
            case let .user(text):
                let bubble = RealGramAssistantBubbleView(text: text, copyTitle: copyTitle)
                bubble.backgroundColor = theme.list.itemAccentColor
                bubble.label.textColor = .white
                bubble.label.font = UIFont.systemFont(ofSize: 16.0)
                self.bubbleViews.append(bubble)
            case let .assistant(text):
                let bubble = RealGramAssistantBubbleView(text: text, copyTitle: copyTitle)
                bubble.backgroundColor = theme.list.itemBlocksBackgroundColor
                bubble.label.textColor = theme.list.itemPrimaryTextColor
                bubble.label.font = UIFont.systemFont(ofSize: 16.0)
                self.bubbleViews.append(bubble)
            case let .action(text):
                let label = UILabel()
                let attachment = NSTextAttachment()
                attachment.image = UIImage(systemName: "sparkles")?.withTintColor(theme.list.itemSecondaryTextColor, renderingMode: .alwaysOriginal)
                attachment.bounds = CGRect(x: 0.0, y: -2.0, width: 13.0, height: 13.0)
                let string = NSMutableAttributedString(attachment: attachment)
                string.append(NSAttributedString(string: " " + text, attributes: [.font: UIFont.systemFont(ofSize: 13.0, weight: .medium), .foregroundColor: theme.list.itemSecondaryTextColor]))
                label.attributedText = string
                label.numberOfLines = 0
                label.textAlignment = .center
                self.bubbleViews.append(label)
            case let .error(text):
                let label = UILabel()
                label.text = text
                label.font = UIFont.systemFont(ofSize: 14.0)
                label.textColor = theme.list.itemDestructiveColor
                label.numberOfLines = 0
                label.textAlignment = .center
                self.bubbleViews.append(label)
            }
        }
        for view in self.bubbleViews {
            self.scrollView.addSubview(view)
        }
        if self.isBusy {
            self.scrollView.addSubview(self.typingView)
            self.typingIndicator.startAnimating()
        } else {
            self.typingView.removeFromSuperview()
            self.typingIndicator.stopAnimating()
        }
        self.emptyView.isHidden = !self.items.isEmpty
        self.setupButton.isHidden = RealGramAISettings.shared.config.isReady

        let configuration = UIImage.SymbolConfiguration(pointSize: 15.0, weight: .bold)
        self.sendButton.setImage(UIImage(systemName: self.isBusy ? "stop.fill" : "arrow.up", withConfiguration: configuration), for: .normal)
        self.relayout()
        self.scrollToBottom()
    }

    private func scrollToBottom() {
        let offset = max(-self.scrollView.contentInset.top, self.scrollView.contentSize.height - self.scrollView.bounds.height + self.scrollView.contentInset.bottom)
        self.scrollView.setContentOffset(CGPoint(x: 0.0, y: offset), animated: false)
    }

    func update(size: CGSize, top: CGFloat, bottom: CGFloat) {
        let changed = self.layoutState.map { $0.size != size || $0.bottom != bottom } ?? true
        self.layoutState = (size, top, bottom)
        self.relayout()
        if changed {
            self.scrollToBottom()
        }
    }

    private func relayout() {
        guard let layoutState = self.layoutState else {
            return
        }
        let size = layoutState.size
        let top = layoutState.top
        let bottom = layoutState.bottom
        let sideInset: CGFloat = 12.0

        // The input panel.
        let buttonSize: CGFloat = 36.0
        let fieldWidth = size.width - sideInset * 2.0 - buttonSize - 8.0
        let fitting = self.textField.sizeThatFits(CGSize(width: fieldWidth, height: CGFloat.greatestFiniteMagnitude))
        let fieldHeight = min(140.0, max(buttonSize, ceil(fitting.height)))
        self.textField.isScrollEnabled = fitting.height > 140.0
        let panelHeight = fieldHeight + 16.0 + bottom
        self.inputBackground.frame = CGRect(x: 0.0, y: size.height - panelHeight, width: size.width, height: panelHeight)
        self.inputSeparator.frame = CGRect(x: 0.0, y: 0.0, width: size.width, height: 1.0 / UIScreen.main.scale)
        self.textField.frame = CGRect(x: sideInset, y: 8.0, width: fieldWidth, height: fieldHeight)
        self.placeholder.frame = CGRect(x: sideInset + 15.0, y: 8.0 + (buttonSize - 22.0) / 2.0, width: fieldWidth - 30.0, height: 22.0)
        self.sendButton.frame = CGRect(x: size.width - sideInset - buttonSize, y: 8.0 + fieldHeight - buttonSize, width: buttonSize, height: buttonSize)

        self.scrollView.frame = CGRect(x: 0.0, y: 0.0, width: size.width, height: size.height - panelHeight)
        self.scrollView.contentInset = UIEdgeInsets(top: top, left: 0.0, bottom: 0.0, right: 0.0)
        self.scrollView.scrollIndicatorInsets = self.scrollView.contentInset

        var y: CGFloat = 12.0
        if self.items.isEmpty {
            let contentWidth = min(size.width - 40.0, 420.0)
            let x = (size.width - contentWidth) / 2.0
            var emptyY: CGFloat = 20.0
            self.emblem.frame = CGRect(x: (size.width - 72.0) / 2.0, y: emptyY, width: 72.0, height: 72.0)
            emptyY += 72.0 + 16.0
            let titleHeight = ceil(self.emptyTitle.sizeThatFits(CGSize(width: contentWidth, height: .greatestFiniteMagnitude)).height)
            self.emptyTitle.frame = CGRect(x: x, y: emptyY, width: contentWidth, height: titleHeight)
            emptyY += titleHeight + 8.0
            let textHeight = ceil(self.emptyText.sizeThatFits(CGSize(width: contentWidth, height: .greatestFiniteMagnitude)).height)
            self.emptyText.frame = CGRect(x: x, y: emptyY, width: contentWidth, height: textHeight)
            emptyY += textHeight + 20.0
            if !self.setupButton.isHidden {
                let setupHeight = ceil(self.setupButton.sizeThatFits(CGSize(width: contentWidth, height: .greatestFiniteMagnitude)).height)
                self.setupButton.frame = CGRect(x: x, y: emptyY, width: contentWidth, height: setupHeight)
                emptyY += setupHeight + 16.0
            }
            for button in self.suggestionButtons {
                let titleSize = button.titleLabel?.sizeThatFits(CGSize(width: contentWidth - 28.0, height: .greatestFiniteMagnitude)) ?? CGSize()
                let width = min(contentWidth, ceil(titleSize.width) + 28.0)
                let height = ceil(titleSize.height) + 18.0
                button.frame = CGRect(x: (size.width - width) / 2.0, y: emptyY, width: width, height: height)
                emptyY += height + 10.0
            }
            self.emptyView.frame = CGRect(x: 0.0, y: 0.0, width: size.width, height: emptyY)
            y = emptyY
        }

        let maxBubbleWidth = floor(size.width * 0.8)
        for (index, view) in self.bubbleViews.enumerated() {
            guard index < self.items.count else {
                break
            }
            switch self.items[index] {
            case .user, .assistant:
                guard let bubble = view as? RealGramAssistantBubbleView else {
                    continue
                }
                let textSize = bubble.label.sizeThatFits(CGSize(width: maxBubbleWidth - 28.0, height: .greatestFiniteMagnitude))
                let bubbleSize = CGSize(width: ceil(textSize.width) + 28.0, height: ceil(textSize.height) + 18.0)
                var isUser = false
                if case .user = self.items[index] {
                    isUser = true
                }
                let x = isUser ? size.width - sideInset - bubbleSize.width : sideInset
                bubble.frame = CGRect(x: x, y: y, width: bubbleSize.width, height: bubbleSize.height)
                bubble.label.frame = CGRect(x: 14.0, y: 9.0, width: ceil(textSize.width), height: ceil(textSize.height))
                y += bubbleSize.height + 8.0
            case .action, .error:
                let height = ceil(view.sizeThatFits(CGSize(width: size.width - 40.0, height: .greatestFiniteMagnitude)).height)
                view.frame = CGRect(x: 20.0, y: y, width: size.width - 40.0, height: height)
                y += height + 8.0
            }
        }
        if self.isBusy {
            let labelSize = self.typingLabel.sizeThatFits(CGSize(width: 200.0, height: 30.0))
            self.typingView.frame = CGRect(x: sideInset, y: y, width: ceil(labelSize.width) + 52.0, height: 36.0)
            self.typingIndicator.frame = CGRect(x: 12.0, y: 8.0, width: 20.0, height: 20.0)
            self.typingLabel.frame = CGRect(x: 38.0, y: (36.0 - ceil(labelSize.height)) / 2.0, width: ceil(labelSize.width), height: ceil(labelSize.height))
            y += 44.0
        }
        self.scrollView.contentSize = CGSize(width: size.width, height: y + 8.0)
    }
}

public final class RealGramAssistantController: ViewController {
    private let context: AccountContext
    private let agent: RealGramAIAgent
    private var presentationData: PresentationData
    private let focusPeerId: EnginePeer.Id?
    private var assistantView: RealGramAssistantView?
    private var items: [RealGramAssistantItem] = []
    private var isBusy = false

    public init(context: AccountContext, focusPeerId: EnginePeer.Id?) {
        self.context = context
        self.focusPeerId = focusPeerId
        self.agent = RealGramAIAgent(context: context, focusPeerId: focusPeerId)
        self.presentationData = context.sharedContext.currentPresentationData.with { $0 }

        super.init(navigationBarPresentationData: NavigationBarPresentationData(presentationData: self.presentationData))

        self.title = RealGramStrings.t(self.presentationData, "ИИ-ассистент", "AI Assistant")
        self.navigationItem.setRightBarButton(UIBarButtonItem(title: RealGramStrings.t(self.presentationData, "Очистить", "Clear"), style: .plain, target: self, action: #selector(self.clearPressed)), animated: false)

        self.agent.onEvent = { [weak self] event in
            guard let self else {
                return
            }
            switch event {
            case let .action(text):
                self.items.append(.action(text))
                self.update()
            }
        }
        self.agent.confirmSend = { [weak self] chatTitle, text, completion in
            guard let self else {
                completion(false)
                return
            }
            let presentationData = self.presentationData
            let alert = textAlertController(context: self.context, title: RealGramStrings.t(presentationData, "Отправить в «\(chatTitle)»?", "Send to «\(chatTitle)»?"), text: text, actions: [
                TextAlertAction(type: .genericAction, title: presentationData.strings.Common_Cancel, action: {
                    completion(false)
                }),
                TextAlertAction(type: .defaultAction, title: RealGramStrings.t(presentationData, "Отправить", "Send"), action: {
                    completion(true)
                })
            ], dismissOnOutsideTap: false)
            self.present(alert, in: .window(.root))
        }
    }

    required init(coder aDecoder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    @objc private func clearPressed() {
        self.agent.reset()
        self.items.removeAll()
        self.isBusy = false
        self.update()
    }

    private func update() {
        guard let assistantView = self.assistantView else {
            return
        }
        assistantView.items = self.items
        assistantView.isBusy = self.isBusy
        assistantView.reload()
    }

    private func send(_ text: String) {
        if self.isBusy {
            return
        }
        self.items.append(.user(text))
        self.isBusy = true
        self.update()
        self.agent.send(text, completion: { [weak self] result in
            guard let self else {
                return
            }
            self.isBusy = false
            switch result {
            case let .success(answer):
                if !answer.isEmpty {
                    self.items.append(.assistant(answer))
                }
            case let .failure(error):
                self.items.append(.error(error.text))
            }
            self.update()
        })
    }

    override public func loadDisplayNode() {
        self.displayNode = ASDisplayNode()
        let assistantView = RealGramAssistantView(context: self.context, presentationData: self.presentationData, opensFromChat: self.focusPeerId != nil)
        assistantView.send = { [weak self] text in
            self?.send(text)
        }
        assistantView.stop = { [weak self] in
            guard let self else {
                return
            }
            self.agent.stop()
            self.isBusy = false
            self.update()
        }
        assistantView.openSettings = { [weak self] in
            guard let self else {
                return
            }
            self.push(realGramAISettingsController(context: self.context))
        }
        self.assistantView = assistantView
        self.displayNode.view.addSubview(assistantView)
        self.displayNode.backgroundColor = self.presentationData.theme.list.plainBackgroundColor

        super.displayNodeDidLoad()
    }

    override public func viewWillAppear(_ animated: Bool) {
        super.viewWillAppear(animated)
        // Back from the AI settings: the key may be there now.
        self.update()
    }

    override public func containerLayoutUpdated(_ layout: ContainerViewLayout, transition: ContainedViewLayoutTransition) {
        super.containerLayoutUpdated(layout, transition: transition)

        let navigationHeight = self.navigationLayout(layout: layout).navigationFrame.maxY
        let bottom = max(layout.intrinsicInsets.bottom, layout.inputHeight ?? 0.0)
        if let assistantView = self.assistantView {
            assistantView.frame = CGRect(origin: CGPoint(), size: layout.size)
            assistantView.update(size: layout.size, top: navigationHeight, bottom: bottom)
        }
    }
}

/// The assistant, about `focusPeerId`'s chat when given.
public func realGramAssistantController(context: AccountContext, focusPeerId: EnginePeer.Id?) -> ViewController {
    return RealGramAssistantController(context: context, focusPeerId: focusPeerId)
}
