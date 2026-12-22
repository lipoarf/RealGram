import Foundation
import UIKit
import Display
import SwiftSignalKit
import TelegramCore
import TelegramPresentationData
import ItemListUI
import PresentationDataUtils
import AccountContext
import RealGramCore
import RealGramIcons

private final class RealGramAISettingsArguments {
    let update: ((inout RealGramAIConfig) -> Void) -> Void
    let test: () -> Void
    let disableAllAutoReplies: () -> Void
    let openAssistant: () -> Void
    let clearMemory: () -> Void
    let openMemory: () -> Void
    let openAutoReplies: () -> Void

    init(update: @escaping ((inout RealGramAIConfig) -> Void) -> Void, test: @escaping () -> Void, disableAllAutoReplies: @escaping () -> Void, openAssistant: @escaping () -> Void, clearMemory: @escaping () -> Void, openMemory: @escaping () -> Void, openAutoReplies: @escaping () -> Void) {
        self.update = update
        self.test = test
        self.disableAllAutoReplies = disableAllAutoReplies
        self.openAssistant = openAssistant
        self.clearMemory = clearMemory
        self.openMemory = openMemory
        self.openAutoReplies = openAutoReplies
    }
}

private enum RealGramAISettingsSection: Int32 {
    case connection
    case behaviour
    case context
    case memory
    case persona
    case autoReply
}

private enum RealGramAISettingsEntry: ItemListNodeEntry {
    case hero(RealGramHero)
    case connectionHeader(String)
    case endpoint(String, String)
    case model(String, String)
    case apiKey(String, String)
    case test(String)
    case connectionFooter(String)

    case behaviourHeader(String)
    case confirmBeforeSending(String, Bool)
    case autoReplySignature(String, Bool)
    case behaviourFooter(String)

    case contextHeader(String)
    case contextOption(Int32, String, Int, Bool)
    case contextFooter(String)

    case memoryHeader(String)
    case openMemory(String, String)
    case clearMemory(String)
    case memoryFooter(String)

    case personaHeader(String)
    case persona(String, String)
    case personaFooter(String)

    case autoReplyHeader(String)
    case openAutoReplies(String, String)
    case openAssistant(String)
    case disableAutoReplies(String)
    case autoReplyFooter(String)

    var section: ItemListSectionId {
        switch self {
        case .hero, .connectionHeader, .endpoint, .model, .apiKey, .test, .connectionFooter:
            return RealGramAISettingsSection.connection.rawValue
        case .behaviourHeader, .confirmBeforeSending, .autoReplySignature, .behaviourFooter:
            return RealGramAISettingsSection.behaviour.rawValue
        case .contextHeader, .contextOption, .contextFooter:
            return RealGramAISettingsSection.context.rawValue
        case .memoryHeader, .openMemory, .clearMemory, .memoryFooter:
            return RealGramAISettingsSection.memory.rawValue
        case .personaHeader, .persona, .personaFooter:
            return RealGramAISettingsSection.persona.rawValue
        case .autoReplyHeader, .openAutoReplies, .openAssistant, .disableAutoReplies, .autoReplyFooter:
            return RealGramAISettingsSection.autoReply.rawValue
        }
    }

    var stableId: Int32 {
        switch self {
        case .hero:
            return -1
        case .connectionHeader:
            return 0
        case .endpoint:
            return 1
        case .model:
            return 2
        case .apiKey:
            return 3
        case .test:
            return 4
        case .connectionFooter:
            return 5
        case .behaviourHeader:
            return 10
        case .confirmBeforeSending:
            return 11
        case .autoReplySignature:
            return 12
        case .behaviourFooter:
            return 14
        case .contextHeader:
            return 15
        case let .contextOption(index, _, _, _):
            return 16 + index
        case .contextFooter:
            return 30
        case .memoryHeader:
            return 40
        case .openMemory:
            return 41
        case .clearMemory:
            return 42
        case .memoryFooter:
            return 43
        case .personaHeader:
            return 60
        case .persona:
            return 61
        case .personaFooter:
            return 62
        case .autoReplyHeader:
            return 70
        case .openAutoReplies:
            return 71
        case .openAssistant:
            return 72
        case .disableAutoReplies:
            return 73
        case .autoReplyFooter:
            return 74
        }
    }

    static func <(lhs: RealGramAISettingsEntry, rhs: RealGramAISettingsEntry) -> Bool {
        return lhs.stableId < rhs.stableId
    }

    func item(presentationData: ItemListPresentationData, arguments: Any) -> ListViewItem {
        let arguments = arguments as! RealGramAISettingsArguments
        switch self {
        case let .hero(hero):
            return RealGramHeroItem(presentationData: presentationData, context: nil, hero: hero, sectionId: self.section)
        case let .connectionHeader(text), let .behaviourHeader(text), let .contextHeader(text), let .memoryHeader(text), let .personaHeader(text), let .autoReplyHeader(text):
            return ItemListSectionHeaderItem(presentationData: presentationData, text: text, sectionId: self.section)
        case let .connectionFooter(text), let .behaviourFooter(text), let .contextFooter(text), let .memoryFooter(text), let .personaFooter(text), let .autoReplyFooter(text):
            return ItemListTextItem(presentationData: presentationData, text: .plain(text), sectionId: self.section)
        case let .endpoint(title, value):
            return ItemListSingleLineInputItem(presentationData: presentationData, systemStyle: .glass, title: NSAttributedString(string: title), text: value, placeholder: RealGramAIConfig.defaultEndpoint, type: .regular(capitalization: false, autocorrection: false), sectionId: self.section, textUpdated: { text in
                arguments.update { $0.endpoint = text }
            }, action: {})
        case let .model(title, value):
            return ItemListSingleLineInputItem(presentationData: presentationData, systemStyle: .glass, title: NSAttributedString(string: title), text: value, placeholder: RealGramAIConfig.defaultModel, type: .regular(capitalization: false, autocorrection: false), sectionId: self.section, textUpdated: { text in
                arguments.update { $0.model = text }
            }, action: {})
        case let .apiKey(title, value):
            return ItemListSingleLineInputItem(presentationData: presentationData, systemStyle: .glass, title: NSAttributedString(string: title), text: value, placeholder: "sk-…", type: .password, clearType: .always, sectionId: self.section, textUpdated: { text in
                arguments.update { $0.apiKey = text }
            }, action: {})
        case let .test(title):
            return ItemListActionItem(presentationData: presentationData, systemStyle: .glass, title: title, kind: .generic, alignment: .natural, sectionId: self.section, style: .blocks, action: {
                arguments.test()
            })
        case let .confirmBeforeSending(title, value):
            return ItemListSwitchItem(presentationData: presentationData, systemStyle: .glass, title: title, value: value, sectionId: self.section, style: .blocks, updated: { value in
                arguments.update { $0.confirmBeforeSending = value }
            })
        case let .autoReplySignature(title, value):
            return ItemListSwitchItem(presentationData: presentationData, systemStyle: .glass, title: title, value: value, sectionId: self.section, style: .blocks, updated: { value in
                arguments.update { $0.autoReplySignature = value }
            })
        case let .contextOption(_, title, value, checked):
            return ItemListCheckboxItem(presentationData: presentationData, systemStyle: .glass, title: title, style: .left, checked: checked, zeroSeparatorInsets: false, sectionId: self.section, action: {
                arguments.update { $0.contextMessageCount = value }
            })
        case let .clearMemory(title):
            return ItemListActionItem(presentationData: presentationData, systemStyle: .glass, title: title, kind: .destructive, alignment: .natural, sectionId: self.section, style: .blocks, action: {
                arguments.clearMemory()
            })
        case let .persona(placeholder, value):
            return ItemListMultilineInputItem(presentationData: presentationData, systemStyle: .glass, text: value, placeholder: placeholder, maxLength: ItemListMultilineInputItemTextLimit(value: 2000, display: false), sectionId: self.section, style: .blocks, textUpdated: { text in
                arguments.update { $0.persona = text }
            })
        case let .openMemory(title, label):
            return ItemListDisclosureItem(presentationData: presentationData, systemStyle: .glass, title: title, label: label, sectionId: self.section, style: .blocks, action: {
                arguments.openMemory()
            })
        case let .openAutoReplies(title, label):
            return ItemListDisclosureItem(presentationData: presentationData, systemStyle: .glass, title: title, label: label, sectionId: self.section, style: .blocks, action: {
                arguments.openAutoReplies()
            })
        case let .openAssistant(title):
            return ItemListDisclosureItem(presentationData: presentationData, systemStyle: .glass, title: title, label: "", sectionId: self.section, style: .blocks, action: {
                arguments.openAssistant()
            })
        case let .disableAutoReplies(title):
            return ItemListActionItem(presentationData: presentationData, systemStyle: .glass, title: title, kind: .destructive, alignment: .natural, sectionId: self.section, style: .blocks, action: {
                arguments.disableAllAutoReplies()
            })
        }
    }
}

private func realGramAISettingsEntries(presentationData: PresentationData, config: RealGramAIConfig, autoReplyCount: Int, memoryCount: Int, autoReplyStatus: String?) -> [RealGramAISettingsEntry] {
    let t: (String, String) -> String = { russian, english in
        return RealGramStrings.t(presentationData, russian, english)
    }
    var entries: [RealGramAISettingsEntry] = []
    entries.append(.hero(RealGramHero(picture: .icon("sparkles", RealGramIcons.aiColors), title: t("Настройки ИИ", "AI Settings"), text: t("Подключение, поведение и характер вашего ИИ.", "Your AI's connection, behaviour and character."))))
    entries.append(.connectionHeader(t("ПОДКЛЮЧЕНИЕ", "CONNECTION")))
    entries.append(.endpoint(t("Адрес", "Address"), config.endpoint))
    entries.append(.model(t("Модель", "Model"), config.model))
    entries.append(.apiKey(t("Ключ", "Key"), config.apiKey))
    entries.append(.test(t("Проверить подключение", "Test Connection")))
    let buildKey = RealGramBuildSecrets.aiApiKey.isEmpty ? t("в сборке ключа нет", "the build has no key") : t("пусто — ключ из сборки", "empty: the build's key")
    entries.append(.connectionFooter(t("Любой сервис с API как у OpenAI (chat/completions). Ключ хранится только на этом iPhone; ", "Any service with an OpenAI-style API (chat/completions). The key stays on this iPhone; ") + buildKey + "."))

    entries.append(.behaviourHeader(t("ПОВЕДЕНИЕ", "BEHAVIOUR")))
    entries.append(.confirmBeforeSending(t("Спрашивать перед отправкой", "Ask Before Sending"), config.confirmBeforeSending))
    entries.append(.autoReplySignature(t("Подпись «ответ ИИ» в автоответах", "Sign Auto-Replies as AI"), config.autoReplySignature))
    entries.append(.behaviourFooter(t("Ассистент показывает каждое сообщение перед отправкой, пока включено первое. Автоответы уходят сами.", "While the first is on, the assistant shows every message before it goes out. Auto-replies go out by themselves.")))

    entries.append(.contextHeader(t("СКОЛЬКО ИИ ЧИТАЕТ СРАЗУ", "HOW MUCH THE AI READS AT ONCE")))
    let current = RealGramAIConfig.contextChoices.contains(config.contextMessageCount) ? config.contextMessageCount : RealGramAIConfig.defaults.contextMessageCount
    for (index, value) in RealGramAIConfig.contextChoices.enumerated() {
        let title: String
        if value == RealGramAIConfig.unlimitedContext {
            title = t("Всю переписку", "The Whole Chat")
        } else {
            title = t("\(value) последних сообщений", "Last \(value) Messages")
        }
        entries.append(.contextOption(Int32(index), title, value, value == current))
    }
    entries.append(.contextFooter(t("Столько сообщений чата ИИ видит в каждом ответе. Остальное он находит сам: читает историю дальше назад и ищет по словам, людям и датам в одном чате или во всех. Чем больше, тем дольше первый ответ.", "This many of a chat's messages go with every answer. The rest the AI looks up itself: it reads further back and searches by words, people and dates in one chat or all of them. More means a slower first answer.")))

    entries.append(.memoryHeader(t("ПАМЯТЬ ИИ", "AI MEMORY")))
    entries.append(.openMemory(t("Что ИИ помнит", "What the AI Remembers"), memoryCount == 0 ? "" : "\(memoryCount)"))
    if memoryCount > 0 {
        entries.append(.clearMemory(t("Очистить память (\(memoryCount))", "Clear Memory (\(memoryCount))")))
    }
    entries.append(.memoryFooter(t("Скажите ассистенту «запомни, что…» — он сохранит это о вас или о чате и будет учитывать во всех ответах и автоответах. «Забудь…» удаляет заметку. Описание каждого чата, где ИИ работает (кто собеседник, кто вы для него, о чём говорите), он ведёт сам; спросите в чате «что ты о нём знаешь?» и поправьте словами.", "Tell the assistant \"remember that…\" and it keeps it about you or about a chat, in every answer and auto-reply. \"Forget…\" deletes a note. The AI itself keeps a description of every chat it works in (who they are, who you are to them, what you talk about); ask \"what do you know about them?\" there and correct it in words.") + (memoryCount == 0 ? t(" Сейчас заметок нет.", " There are no notes yet.") : "")))

    entries.append(.personaHeader(t("ВАШИ ИНСТРУКЦИИ", "YOUR INSTRUCTIONS")))
    entries.append(.persona(t("Например: пиши коротко, без смайликов, на «ты»", "For example: write briefly, informally, no emoji"), config.persona))
    entries.append(.personaFooter(t("ИИ учитывает это во всех ответах: стиль, о чём не писать, что о вас знать.", "The AI follows this in every answer: style, what to avoid, what to know about you.")))

    entries.append(.autoReplyHeader(t("АВТООТВЕТ", "AUTO-REPLY")))
    entries.append(.openAutoReplies(t("Где включён и что отвечал", "Where It Is On and What It Said"), autoReplyCount == 0 ? "" : "\(autoReplyCount)"))
    entries.append(.openAssistant(t("Открыть ИИ-ассистента", "Open AI Assistant")))
    if autoReplyCount > 0 {
        entries.append(.disableAutoReplies(t("Выключить автоответ везде (\(autoReplyCount))", "Turn Auto-Reply Off Everywhere (\(autoReplyCount))")))
    }
    var autoReplyFooter = t("Автоответ включается для личного чата: профиль ▸ «…» ▸ «ИИ-автоответ», или попросите ассистента. Работает и в чатах без звука. В фоне работает, пока включены «Уведомления без push».", "Auto-reply is turned on per private chat: profile ▸ … ▸ AI Auto-Reply, or ask the assistant. Muted chats are answered too. In the background it works while Notifications Without Push is on.")
    if let status = autoReplyStatus {
        autoReplyFooter += "\n\n" + t("Последнее: ", "Last: ") + status
    }
    entries.append(.autoReplyFooter(autoReplyFooter))
    return entries
}

/// Settings ▸ RealGram ▸ AI Settings.
public func realGramAISettingsController(context: AccountContext) -> ViewController {
    var presentControllerImpl: ((ViewController) -> Void)?
    var pushControllerImpl: ((ViewController) -> Void)?
    let accountPeerId = context.account.peerId.toInt64()
    let autoRepliesUpdated = ValuePromise<Int>(0, ignoreRepeated: false)

    let arguments = RealGramAISettingsArguments(update: { f in
        RealGramAISettings.shared.update(f)
    }, test: {
        let presentationData = context.sharedContext.currentPresentationData.with { $0 }
        let client = RealGramAIClient()
        let _ = client.complete(messages: [.user("Reply with one word: OK")], maxTokens: 20, completion: { result in
            let text: String
            switch result {
            case let .success(message):
                text = RealGramStrings.t(presentationData, "Работает. Ответ модели: ", "It works. The model said: ") + (message.content ?? "")
            case let .failure(error):
                text = error.text
            }
            presentControllerImpl?(textAlertController(context: context, title: nil, text: text, actions: [TextAlertAction(type: .defaultAction, title: presentationData.strings.Common_OK, action: {})]))
        })
    }, disableAllAutoReplies: {
        for peerId in RealGramAISettings.shared.autoReplyPeerIds(accountPeerId: accountPeerId) {
            RealGramAISettings.shared.setAutoReply(accountPeerId: accountPeerId, peerId: peerId, enabled: false)
        }
        autoRepliesUpdated.set(0)
    }, openAssistant: {
        pushControllerImpl?(realGramAssistantController(context: context, focusPeerId: nil))
    }, clearMemory: {
        RealGramAIMemory.shared.clearAll(accountPeerId: accountPeerId)
    }, openMemory: {
        pushControllerImpl?(realGramAIMemoryController(context: context))
    }, openAutoReplies: {
        pushControllerImpl?(realGramAIAutoReplyController(context: context))
    })

    let signal = combineLatest(queue: .mainQueue(),
        context.sharedContext.presentationData,
        realGramAISettingsSignal(),
        autoRepliesUpdated.get(),
        realGramChanges(RealGramAIMemory.didChangeNotification)
    )
    |> map { presentationData, config, _, _ -> (ItemListControllerState, (ItemListNodeState, Any)) in
        let title = RealGramStrings.t(presentationData, "Настройки ИИ", "AI Settings")
        let controllerState = ItemListControllerState(presentationData: ItemListPresentationData(presentationData), title: .text(title), leftNavigationButton: nil, rightNavigationButton: nil, backNavigationButton: ItemListBackButton(title: presentationData.strings.Common_Back))
        let count = RealGramAISettings.shared.autoReplyPeerIds(accountPeerId: accountPeerId).count
        let listState = ItemListNodeState(presentationData: ItemListPresentationData(presentationData), entries: realGramAISettingsEntries(presentationData: presentationData, config: config, autoReplyCount: count, memoryCount: RealGramAIMemory.shared.count(accountPeerId: accountPeerId), autoReplyStatus: RealGramAIAutoReply.shared.lastStatus(accountPeerId: accountPeerId)), style: .blocks, animateChanges: false)
        return (controllerState, (listState, arguments))
    }

    let controller = ItemListController(context: context, state: signal)
    presentControllerImpl = { [weak controller] c in
        controller?.present(c, in: .window(.root))
    }
    pushControllerImpl = { [weak controller] c in
        controller?.push(c)
    }
    return controller
}
