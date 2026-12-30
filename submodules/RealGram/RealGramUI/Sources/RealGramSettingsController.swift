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

private final class RealGramSettingsControllerArguments {
    let update: ((inout RealGramSettingsValues) -> Void) -> Void
    let refreshUsage: () -> Void
    let openAssistant: () -> Void
    let openAISettings: () -> Void
    let openThemes: () -> Void
    let openAutopilot: () -> Void
    let openUpdates: () -> Void
    let openPage: (RealGramSettingsPage) -> Void

    init(update: @escaping ((inout RealGramSettingsValues) -> Void) -> Void, refreshUsage: @escaping () -> Void, openAssistant: @escaping () -> Void, openAISettings: @escaping () -> Void, openThemes: @escaping () -> Void, openAutopilot: @escaping () -> Void, openUpdates: @escaping () -> Void, openPage: @escaping (RealGramSettingsPage) -> Void) {
        self.update = update
        self.refreshUsage = refreshUsage
        self.openAssistant = openAssistant
        self.openAISettings = openAISettings
        self.openThemes = openThemes
        self.openAutopilot = openAutopilot
        self.openUpdates = openUpdates
        self.openPage = openPage
    }
}

/// The screens a plain row opens, with where the row stands among the others.
private enum RealGramSettingsPage: Int32 {
    case digest = -89
    case autoReply = -88
    case memory = -87
    case voice = -86
    case guest = -85
    case watchdog = -84
    case translation = -83
    case recap = -82
    case peace = -81
    case effects = -40
    case archive = 241
    case storage = 242
    case background = 361
    case backup = 550

    var section: RealGramSettingsSection {
        switch self {
        case .digest, .autoReply, .memory, .voice, .guest, .watchdog, .translation, .recap, .peace:
            return .ai
        case .effects:
            return .effects
        case .archive, .storage:
            return .messages
        case .background:
            return .background
        case .backup:
            return .backup
        }
    }

    var icon: UIImage {
        switch self {
        case .digest:
            return RealGramIcons.digestSettingsIcon
        case .autoReply:
            return RealGramIcons.autoReplySettingsIcon
        case .memory:
            return RealGramIcons.memorySettingsIcon
        case .voice:
            return RealGramIcons.voiceSettingsIcon
        case .guest:
            return RealGramIcons.guestSettingsIcon
        case .watchdog:
            return RealGramIcons.watchdogSettingsIcon
        case .translation:
            return RealGramIcons.translationSettingsIcon
        case .recap:
            return RealGramIcons.recapSettingsIcon
        case .peace:
            return RealGramIcons.peaceSettingsIcon
        case .effects:
            return RealGramIcons.effectsSettingsIcon
        case .archive:
            return RealGramIcons.archiveSettingsIcon
        case .storage:
            return RealGramIcons.storageSettingsIcon
        case .background:
            return RealGramIcons.batterySettingsIcon
        case .backup:
            return RealGramIcons.backupSettingsIcon
        }
    }
}

private enum RealGramSettingsSection: Int32 {
    case updates
    case ai
    case effects
    case ghost
    case ghostParts
    case messages
    case notice
    case chats
    case background
    case protection
    case design
    case backup
    case usage
    case credit
}

private enum RealGramSettingsEntry: ItemListNodeEntry {
    case hero(RealGramHero)
    case page(RealGramSettingsPage, String, String)
    case backupFooter(String)
    case updates(String, String)
    case aiHeader(String)
    case aiAssistant(String)
    case aiSettings(String, String)
    case autopilot(String)
    case aiFooter(String)

    case effectsHeader(String)
    case effectsFooter(String)

    case ghostHeader(String)
    case ghostMode(String, Bool)

    case ghostPartsHeader(String)
    case ghostNoReadReceipts(String, Bool, enabled: Bool)
    case ghostNoOnline(String, Bool, enabled: Bool)
    case ghostNoTyping(String, Bool, enabled: Bool)
    case ghostNoStoryViews(String, Bool, enabled: Bool)
    case ghostFooter(String)

    case messagesHeader(String)
    case saveDeletedMessages(String, Bool)
    case saveDeletedMedia(String, Bool, enabled: Bool)
    case saveEditHistory(String, Bool)
    case keepSelfDestructing(String, Bool)
    case messagesFooter(String)

    case noticeHeader(String)
    case sendNoticePrivate(String, Bool)
    case sendNoticeGroups(String, Bool)
    case noticeFooter(String)

    case chatsHeader(String)
    case unlimitedPins(String, Bool)
    case hideSponsored(String, Bool)
    case chatsFooter(String)

    case backgroundHeader(String)
    case backgroundNotifications(String, Bool)
    case backgroundFooter(String)

    case protectionHeader(String)
    case bypassCopyProtection(String, Bool)
    case protectionFooter(String)

    case designHeader(String)
    case themes(String)
    case chatV2(String, Bool)
    case chatListV2(String, Bool)
    case profileV2(String, Bool)
    case settingsV2(String, Bool)
    case designFooter(String)

    case usageHeader(String)
    /// The row's number keeps four such rows apart.
    case usageValue(Int32, String, String)
    case usageRefresh(String)
    case usageFooter(String)

    case credit(String)

    var section: ItemListSectionId {
        switch self {
        case let .page(page, _, _):
            return page.section.rawValue
        case .backupFooter:
            return RealGramSettingsSection.backup.rawValue
        case .hero, .updates:
            return RealGramSettingsSection.updates.rawValue
        case .aiHeader, .aiAssistant, .aiSettings, .autopilot, .aiFooter:
            return RealGramSettingsSection.ai.rawValue
        case .effectsHeader, .effectsFooter:
            return RealGramSettingsSection.effects.rawValue
        case .ghostHeader, .ghostMode:
            return RealGramSettingsSection.ghost.rawValue
        case .ghostPartsHeader, .ghostNoReadReceipts, .ghostNoOnline, .ghostNoTyping, .ghostNoStoryViews, .ghostFooter:
            return RealGramSettingsSection.ghostParts.rawValue
        case .messagesHeader, .saveDeletedMessages, .saveDeletedMedia, .saveEditHistory, .keepSelfDestructing, .messagesFooter:
            return RealGramSettingsSection.messages.rawValue
        case .chatsHeader, .unlimitedPins, .hideSponsored, .chatsFooter:
            return RealGramSettingsSection.chats.rawValue
        case .designHeader, .themes, .chatV2, .chatListV2, .profileV2, .settingsV2, .designFooter:
            return RealGramSettingsSection.design.rawValue
        case .noticeHeader, .sendNoticePrivate, .sendNoticeGroups, .noticeFooter:
            return RealGramSettingsSection.notice.rawValue
        case .backgroundHeader, .backgroundNotifications, .backgroundFooter:
            return RealGramSettingsSection.background.rawValue
        case .protectionHeader, .bypassCopyProtection, .protectionFooter:
            return RealGramSettingsSection.protection.rawValue
        case .usageHeader, .usageValue, .usageRefresh, .usageFooter:
            return RealGramSettingsSection.usage.rawValue
        case .credit:
            return RealGramSettingsSection.credit.rawValue
        }
    }

    var stableId: Int32 {
        switch self {
        case let .page(page, _, _):
            return 10_000 + page.rawValue
        case .backupFooter:
            return 20_000
        case .hero:
            return -30
        case .updates:
            return -20
        case .aiHeader:
            return -10
        case .aiAssistant:
            return -9
        case .aiSettings:
            return -8
        case .autopilot:
            return -7
        case .aiFooter:
            return -6
        case .effectsHeader:
            return -5
        case .effectsFooter:
            return -3
        case .ghostHeader:
            return 0
        case .ghostMode:
            return 1
        case .ghostPartsHeader:
            return 10
        case .ghostNoReadReceipts:
            return 11
        case .ghostNoOnline:
            return 12
        case .ghostNoTyping:
            return 13
        case .ghostNoStoryViews:
            return 14
        case .ghostFooter:
            return 15
        case .messagesHeader:
            return 20
        case .saveDeletedMessages:
            return 21
        case .saveDeletedMedia:
            return 22
        case .saveEditHistory:
            return 23
        case .keepSelfDestructing:
            return 24
        case .messagesFooter:
            return 25
        case .chatsHeader:
            return 26
        case .unlimitedPins:
            return 27
        case .hideSponsored:
            return 28
        case .chatsFooter:
            return 29
        case .noticeHeader:
            return 30
        case .sendNoticePrivate:
            return 31
        case .sendNoticeGroups:
            return 32
        case .noticeFooter:
            return 33
        case .backgroundHeader:
            return 35
        case .backgroundNotifications:
            return 36
        case .backgroundFooter:
            return 37
        case .protectionHeader:
            return 40
        case .bypassCopyProtection:
            return 41
        case .protectionFooter:
            return 42
        case .designHeader:
            return 45
        case .themes:
            return 46
        case .chatV2:
            return 47
        case .chatListV2:
            return 48
        case .profileV2:
            return 49
        case .settingsV2:
            return 50
        case .designFooter:
            return 51
        case .usageHeader:
            return 61
        case let .usageValue(index, _, _):
            return 620 + index
        case .usageRefresh:
            return 63
        case .usageFooter:
            return 64
        case .credit:
            return 60
        }
    }

    /// The rows' order: ten times the id, which leaves room for the pages between them.
    private var order: Int32 {
        switch self {
        case let .page(page, _, _):
            return page.rawValue
        case .backupFooter:
            return 551
        case let .usageValue(index, _, _):
            return 620 + index
        case .credit:
            // The signature goes under everything, the counters above it.
            return 700
        default:
            return self.stableId * 10
        }
    }

    static func <(lhs: RealGramSettingsEntry, rhs: RealGramSettingsEntry) -> Bool {
        return lhs.order < rhs.order
    }

    func item(presentationData: ItemListPresentationData, arguments: Any) -> ListViewItem {
        let arguments = arguments as! RealGramSettingsControllerArguments
        switch self {
        case let .hero(hero):
            return RealGramHeroItem(presentationData: presentationData, context: nil, hero: hero, sectionId: self.section)
        case let .aiHeader(text), let .effectsHeader(text), let .ghostHeader(text), let .ghostPartsHeader(text), let .messagesHeader(text), let .noticeHeader(text), let .chatsHeader(text), let .backgroundHeader(text), let .protectionHeader(text), let .designHeader(text), let .usageHeader(text):
            return ItemListSectionHeaderItem(presentationData: presentationData, text: text, sectionId: self.section)
        case let .aiFooter(text), let .effectsFooter(text), let .ghostFooter(text), let .messagesFooter(text), let .noticeFooter(text), let .chatsFooter(text), let .backgroundFooter(text), let .protectionFooter(text), let .designFooter(text), let .backupFooter(text), let .usageFooter(text), let .credit(text):
            return ItemListTextItem(presentationData: presentationData, text: .plain(text), sectionId: self.section)
        case let .usageValue(_, title, value):
            return ItemListTextWithLabelItem(presentationData: presentationData, label: title, text: value, style: .blocks, enabledEntityTypes: [], multiline: false, sectionId: self.section, action: nil)
        case let .usageRefresh(title):
            return ItemListActionItem(presentationData: presentationData, systemStyle: .glass, title: title, kind: .generic, alignment: .natural, sectionId: self.section, style: .blocks, action: {
                arguments.refreshUsage()
            })
        case let .page(page, title, label):
            return ItemListDisclosureItem(presentationData: presentationData, systemStyle: .glass, icon: page.icon, title: title, label: label, sectionId: self.section, style: .blocks, action: {
                arguments.openPage(page)
            })
        case let .aiAssistant(title):
            return ItemListDisclosureItem(presentationData: presentationData, systemStyle: .glass, icon: RealGramIcons.aiSettingsIcon, title: title, label: "", sectionId: self.section, style: .blocks, action: {
                arguments.openAssistant()
            })
        case let .aiSettings(title, label):
            return ItemListDisclosureItem(presentationData: presentationData, systemStyle: .glass, icon: RealGramIcons.designSettingsIcon, title: title, label: label, sectionId: self.section, style: .blocks, action: {
                arguments.openAISettings()
            })
        case let .autopilot(title):
            return ItemListDisclosureItem(presentationData: presentationData, systemStyle: .glass, icon: RealGramIcons.autopilotSettingsIcon, title: title, label: "", sectionId: self.section, style: .blocks, action: {
                arguments.openAutopilot()
            })
        case let .updates(title, label):
            return ItemListDisclosureItem(presentationData: presentationData, systemStyle: .glass, icon: RealGramIcons.updatesSettingsIcon, title: title, label: label, sectionId: self.section, style: .blocks, action: {
                arguments.openUpdates()
            })
        case let .keepSelfDestructing(title, value):
            return self.switchItem(presentationData, title, value, enabled: true, icon: RealGramIcons.mediaSettingsIcon) { value in
                arguments.update { $0.keepSelfDestructingMedia = value }
            }
        case let .unlimitedPins(title, value):
            return self.switchItem(presentationData, title, value, enabled: true, icon: RealGramIcons.pinSettingsIcon) { value in
                arguments.update { $0.unlimitedPins = value }
            }
        case let .hideSponsored(title, value):
            return self.switchItem(presentationData, title, value, enabled: true, icon: RealGramIcons.adsSettingsIcon) { value in
                arguments.update { $0.hideSponsoredMessages = value }
            }
        case let .themes(title):
            return ItemListDisclosureItem(presentationData: presentationData, systemStyle: .glass, icon: RealGramIcons.themesSettingsIcon, title: title, label: "", sectionId: self.section, style: .blocks, action: {
                arguments.openThemes()
            })
        case let .chatV2(title, value):
            return self.switchItem(presentationData, title, value, enabled: true, icon: RealGramIcons.chatSettingsIcon) { value in
                arguments.update { $0.chatV2Style = value }
            }
        case let .chatListV2(title, value):
            return self.switchItem(presentationData, title, value, enabled: true, icon: RealGramIcons.chatListSettingsIcon) { value in
                arguments.update { $0.chatListV2Style = value }
            }
        case let .profileV2(title, value):
            return self.switchItem(presentationData, title, value, enabled: true, icon: RealGramIcons.profileSettingsIcon) { value in
                arguments.update { $0.profileV2Style = value }
            }
        case let .settingsV2(title, value):
            return self.switchItem(presentationData, title, value, enabled: true, icon: RealGramIcons.designSettingsIcon) { value in
                arguments.update { $0.settingsV2Style = value }
            }
        case let .ghostMode(title, value):
            return self.switchItem(presentationData, title, value, enabled: true, icon: RealGramIcons.ghostSettingsIcon) { value in
                arguments.update { $0.ghostEnabled = value }
            }
        case let .ghostNoReadReceipts(title, value, enabled):
            return self.switchItem(presentationData, title, value, enabled: enabled) { value in
                arguments.update { $0.ghostHidesReadReceipts = value }
            }
        case let .ghostNoOnline(title, value, enabled):
            return self.switchItem(presentationData, title, value, enabled: enabled) { value in
                arguments.update { $0.ghostHidesOnline = value }
            }
        case let .ghostNoTyping(title, value, enabled):
            return self.switchItem(presentationData, title, value, enabled: enabled) { value in
                arguments.update { $0.ghostHidesTyping = value }
            }
        case let .ghostNoStoryViews(title, value, enabled):
            return self.switchItem(presentationData, title, value, enabled: enabled) { value in
                arguments.update { $0.ghostHidesStoryViews = value }
            }
        case let .saveDeletedMessages(title, value):
            return self.switchItem(presentationData, title, value, enabled: true, icon: RealGramIcons.deletedSettingsIcon) { value in
                arguments.update { $0.saveDeletedMessages = value }
            }
        case let .saveDeletedMedia(title, value, enabled):
            return self.switchItem(presentationData, title, value, enabled: enabled) { value in
                arguments.update { $0.saveDeletedMedia = value }
            }
        case let .saveEditHistory(title, value):
            return self.switchItem(presentationData, title, value, enabled: true) { value in
                arguments.update { $0.saveEditHistory = value }
            }
        case let .sendNoticePrivate(title, value):
            return self.switchItem(presentationData, title, value, enabled: true) { value in
                arguments.update { $0.sendDeletionNotice = value }
            }
        case let .sendNoticeGroups(title, value):
            return self.switchItem(presentationData, title, value, enabled: true) { value in
                arguments.update { $0.sendDeletionNoticeInGroups = value }
            }
        case let .backgroundNotifications(title, value):
            return self.switchItem(presentationData, title, value, enabled: true, icon: RealGramIcons.bellSettingsIcon) { value in
                arguments.update { $0.backgroundNotifications = value }
            }
        case let .bypassCopyProtection(title, value):
            return self.switchItem(presentationData, title, value, enabled: true, icon: RealGramIcons.shieldSettingsIcon) { value in
                arguments.update { $0.bypassCopyProtection = value }
            }
        }
    }

    private func switchItem(_ presentationData: ItemListPresentationData, _ title: String, _ value: Bool, enabled: Bool, icon: UIImage? = nil, _ updated: @escaping (Bool) -> Void) -> ListViewItem {
        return ItemListSwitchItem(presentationData: presentationData, systemStyle: .glass, icon: icon, title: title, value: value, enabled: enabled, sectionId: self.section, style: .blocks, updated: updated)
    }
}

private func realGramSettingsEntries(presentationData: PresentationData, strings: RealGramStringsTable, values: RealGramSettingsValues, aiConfig: RealGramAIConfig, accountPeerId: Int64, isOwner: Bool, usage: RealGramUsage.Stats?) -> [RealGramSettingsEntry] {
    var entries: [RealGramSettingsEntry] = []
    let t: (String, String) -> String = { russian, english in
        return RealGramStrings.t(presentationData, russian, english)
    }

    entries.append(.hero(RealGramHero(picture: .icon("R", RealGramIcons.violet), title: "RealGram", text: t("Версия \(RealGramRelease.current.version)", "Version \(RealGramRelease.current.version)"))))
    entries.append(.updates(t("Обновления", "Updates"), RealGramUpdates.shared.available.map { t("Вышла \($0.release.version)", "\($0.release.version) is out") } ?? RealGramRelease.current.version))

    entries.append(.aiHeader(t("ИСКУССТВЕННЫЙ ИНТЕЛЛЕКТ", "ARTIFICIAL INTELLIGENCE")))
    entries.append(.aiAssistant(t("ИИ-ассистент", "AI Assistant")))
    entries.append(.page(.digest, t("Сводка дня", "Day's Digest"), ""))
    let autoReplyCount = RealGramAISettings.shared.autoReplyPeerIds(accountPeerId: accountPeerId).count
    entries.append(.page(.autoReply, t("Автоответы", "Auto-Replies"), RealGramAISettings.shared.isAutoReplyPaused ? t("Стоп", "Stopped") : (autoReplyCount == 0 ? t("Выкл.", "Off") : t("Чатов: \(autoReplyCount)", "Chats: \(autoReplyCount)"))))
    entries.append(.page(.memory, t("Память ИИ", "AI Memory"), ""))
    entries.append(.page(.voice, t("Говорить с ИИ", "Talk to the AI"), ""))
    entries.append(.page(.guest, t("ИИ для собеседника", "AI for Others"), ""))
    entries.append(.page(.watchdog, t("Сторож", "Watchdog"), ""))
    entries.append(.page(.translation, t("Живой перевод", "Live Translation"), ""))
    entries.append(.page(.recap, t("Итоги года", "Year in Review"), ""))
    entries.append(.page(.peace, t("Мирный режим", "Peace Mode"), ""))
    entries.append(.aiSettings(t("Настройки ИИ", "AI Settings"), aiConfig.isReady ? t("Готов", "Ready") : t("Нужен ключ", "Key needed")))
    entries.append(.autopilot(t("Автопилот канала", "Channel Autopilot")))
    entries.append(.aiFooter(t("Ассистент читает чаты, пишет людям от вашего имени, пересказывает переписки и отвечает сам в выбранных чатах. В чате: долгое нажатие на сообщение ▸ «ИИ». В профиле: «…» ▸ «ИИ-автоответ».", "The assistant reads chats, writes to people for you, sums up conversations and answers by itself in the chats you choose. In a chat: long-press a message ▸ AI. In a profile: … ▸ AI Auto-Reply.")))

    entries.append(.effectsHeader(t("КРУЖОЧКИ И ГОЛОСОВЫЕ", "VIDEO AND VOICE MESSAGES")))
    entries.append(.page(.effects, t("Маски и голоса", "Masks and Voices"), ""))
    entries.append(.effectsFooter(t("Живая маска на лице в кружочке и голос робота, демона, рации или гелия. Видят и слышат все, даже в обычном Telegram.", "A live mask on your face in a video message and a robot's, a demon's, a walkie-talkie's or a helium voice. Everybody sees and hears them, even on ordinary Telegram.")))

    entries.append(.ghostHeader(strings.ghostHeader))
    entries.append(.ghostMode(strings.ghostMode, values.ghostEnabled))

    entries.append(.ghostPartsHeader(strings.ghostPartsHeader))
    entries.append(.ghostNoReadReceipts(strings.ghostNoReadReceipts, values.ghostHidesReadReceipts, enabled: values.ghostEnabled))
    entries.append(.ghostNoOnline(strings.ghostNoOnline, values.ghostHidesOnline, enabled: values.ghostEnabled))
    entries.append(.ghostNoTyping(strings.ghostNoTyping, values.ghostHidesTyping, enabled: values.ghostEnabled))
    entries.append(.ghostNoStoryViews(strings.ghostNoStoryViews, values.ghostHidesStoryViews, enabled: values.ghostEnabled))
    entries.append(.ghostFooter(strings.ghostFooter))

    entries.append(.messagesHeader(strings.messagesHeader))
    entries.append(.saveDeletedMessages(strings.saveDeletedMessages, values.saveDeletedMessages))
    entries.append(.saveDeletedMedia(strings.saveDeletedMedia, values.saveDeletedMedia, enabled: values.saveDeletedMessages))
    entries.append(.saveEditHistory(strings.saveEditHistory, values.saveEditHistory))
    entries.append(.keepSelfDestructing(t("Одноразовые медиа без таймера", "Self-Destructing Media Stays"), values.keepSelfDestructingMedia))
    entries.append(.page(.archive, t("Удалённые и изменённые", "Deleted and Edited"), ""))
    entries.append(.page(.storage, t("Хранилище", "Storage"), values.keepDeletedDays == 0 ? t("Всегда", "For Ever") : t("\(values.keepDeletedDays) дн.", "\(values.keepDeletedDays) days")))
    entries.append(.messagesFooter(t("Фото и видео «просмотр один раз» и с таймером открываются как обычные: сколько угодно раз, их можно сохранить, отправитель не узнаёт об открытии.", "View-once and timed photos and videos open like any other media, as often as you like, and can be saved; the sender is not told you opened them.")))

    entries.append(.chatsHeader(t("ЧАТЫ И АККАУНТЫ", "CHATS AND ACCOUNTS")))
    entries.append(.unlimitedPins(t("Закрепы без лимита", "Unlimited Pinned Chats"), values.unlimitedPins))
    entries.append(.hideSponsored(t("Без рекламы в каналах", "No Sponsored Messages"), values.hideSponsoredMessages))
    entries.append(.chatsFooter(t("Чаты сверх лимита Telegram закрепляются на этом устройстве. Аккаунтов можно добавить сколько угодно: Настройки ▸ «Добавить аккаунт».", "Chats past Telegram's limit are pinned on this device. Add as many accounts as you like: Settings ▸ Add Account.")))

    entries.append(.noticeHeader(strings.noticeHeader))
    entries.append(.sendNoticePrivate(strings.sendNoticePrivate, values.sendDeletionNotice))
    entries.append(.sendNoticeGroups(strings.sendNoticeGroups, values.sendDeletionNoticeInGroups))
    entries.append(.noticeFooter("\(strings.noticeFooterPrefix)\n«\(RealGramTexts.deletionNotice)»"))

    entries.append(.backgroundHeader(strings.backgroundHeader))
    entries.append(.backgroundNotifications(strings.backgroundNotifications, values.backgroundNotifications))
    if values.backgroundNotifications {
        entries.append(.page(.background, t("Аккаунты и батарея", "Accounts and Battery"), ""))
    }
    entries.append(.backgroundFooter(strings.backgroundFooter))

    entries.append(.protectionHeader(strings.protectionHeader))
    entries.append(.bypassCopyProtection(strings.bypassCopyProtection, values.bypassCopyProtection))
    entries.append(.protectionFooter(strings.protectionFooter))

    entries.append(.designHeader(t("ОФОРМЛЕНИЕ", "DESIGN")))
    entries.append(.themes(t("Темы RealGram", "RealGram Themes")))
    entries.append(.chatV2(t("Чат v2", "Chat v2"), values.chatV2Style))
    entries.append(.chatListV2(t("Список чатов v2", "Chat List v2"), values.chatListV2Style))
    entries.append(.profileV2(t("Профиль v2", "Profile v2"), values.profileV2Style))
    entries.append(.settingsV2(t("Настройки v2", "Settings v2"), values.settingsV2Style))
    entries.append(.designFooter(t("Фирменные темы с анимированным фоном. Чат v2: сообщения улетают с пружинной анимацией, ИИ-подсказки прямо в поле ввода. Список чатов v2 остаётся, даже если Telegram отключает его на сервере. Список чатов и настройки v2 включаются после перезапуска RealGram.", "Branded themes with animated backgrounds. Chat v2: sent messages fly in on springs, AI suggestions right in the input field. Chat List v2 stays even when Telegram's server turns it off. Chat List and Settings v2 apply after RealGram restarts.")))

    entries.append(.page(.backup, t("Резервная копия", "Backup"), ""))
    entries.append(.backupFooter(t("Настройки, память ИИ и инструкции одним файлом: пригодится при переустановке.", "Settings, the AI's memory and instructions in one file, for when you install the app anew.")))

    if isOwner {
        entries.append(.usageHeader(t("СТАТИСТИКА", "STATISTICS")))
        entries.append(.usageValue(1, t("Установок", "Installs"), usage.map { realGramCount($0.installs) } ?? realGramUnknown))
        entries.append(.usageValue(2, t("Открывали сегодня", "Opened Today"), usage.map { realGramCount($0.today) } ?? realGramUnknown))
        entries.append(.usageValue(3, t("Открывали вчера", "Opened Yesterday"), usage.map { realGramCount($0.yesterday) } ?? realGramUnknown))
        entries.append(.usageValue(4, t("Запусков за 7 дней", "Opens in 7 Days"), usage.map { realGramCount($0.week) } ?? realGramUnknown))
        entries.append(.usageRefresh(t("Обновить", "Refresh")))
        entries.append(.usageFooter(realGramUsageFooter(t, usage)))
    }

    entries.append(.credit(RealGramTexts.credit))

    return entries
}

/// A number of installs or launches: 1 234.
private func realGramCount(_ value: Int) -> String {
    let digits = String(value)
    var grouped = ""
    for (index, character) in digits.enumerated() {
        if index > 0 && (digits.count - index) % 3 == 0 {
            grouped.append(" ")
        }
        grouped.append(character)
    }
    return grouped
}

/// What stands in place of a number the counters have not answered with yet.
private let realGramUnknown = "…"

private func realGramUsageFooter(_ t: (String, String) -> String, _ usage: RealGramUsage.Stats?) -> String {
    var text = t("Считаются запуски, а не люди: каждый телефон раз в сутки сообщает счётчику, что RealGram у него открыт. Счётчик не узнаёт ни аккаунта, ни данных о телефоне, и числа эти видит только аккаунт владельца.", "Opens are counted, not people: once a day each phone tells a counter that RealGram is open on it. The counter learns neither the account nor anything about the phone, and only the owner's account sees the numbers.")
    if let usage {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "HH:mm"
        text += "\n" + t("Прочитано в ", "Read at ") + formatter.string(from: usage.updatedAt)
    }
    return text
}

/// `RealGramSettings.shared` as a signal, current value first.
public func realGramSettingsSignal() -> Signal<RealGramSettingsValues, NoError> {
    return Signal { subscriber in
        let disposable = RealGramSettings.shared.observe { values in
            subscriber.putNext(values)
        }
        return ActionDisposable {
            disposable.dispose()
        }
    }
}

/// `RealGramAISettings.shared` as a signal, current value first.
public func realGramAISettingsSignal() -> Signal<RealGramAIConfig, NoError> {
    return Signal { subscriber in
        let disposable = RealGramAISettings.shared.observe { config in
            subscriber.putNext(config)
        }
        return ActionDisposable {
            disposable.dispose()
        }
    }
}

/// Every install tells the counters that it is here; see `RealGramUsage`. Called once at launch.
public func realGramCountUsage() {
    RealGramUsage.shared.report()
}

public func realGramSettingsController(context: AccountContext) -> ViewController {
    var pushControllerImpl: ((ViewController) -> Void)?
    // The counters are read when the owner opens the screen, and again on «Обновить»; nobody else asks for them. The owner
    // is compared by Telegram's own account id, not by the encoded `toInt64()` of its peer id: they differ past 2^32.
    let ownerId = EnginePeer.Id(namespace: Namespaces.Peer.CloudUser, id: EnginePeer.Id.Id._internalFromInt64Value(RealGramUsage.ownerPeerId))
    let isOwner = context.account.peerId == ownerId
    let usageState = ValuePromise<RealGramUsage.Stats?>(RealGramUsage.shared.cachedStats, ignoreRepeated: false)
    if isOwner {
        RealGramUsage.shared.stats(completion: { stats in
            usageState.set(stats)
        })
    }
    let arguments = RealGramSettingsControllerArguments(update: { f in
        RealGramSettings.shared.update(f)
    }, refreshUsage: {
        RealGramUsage.shared.stats(force: true, completion: { stats in
            usageState.set(stats)
        })
    }, openAssistant: {
        pushControllerImpl?(realGramAssistantController(context: context, focusPeerId: nil))
    }, openAISettings: {
        pushControllerImpl?(realGramAISettingsController(context: context))
    }, openThemes: {
        pushControllerImpl?(realGramThemesController(context: context))
    }, openAutopilot: {
        pushControllerImpl?(realGramAutopilotController(context: context))
    }, openUpdates: {
        pushControllerImpl?(realGramUpdatesController(context: context))
    }, openPage: { page in
        switch page {
        case .digest:
            let request = RealGramAISettings.shared.config.isReady ? RealGramAIDigest.request(context.sharedContext.currentPresentationData.with { $0 }) : nil
            pushControllerImpl?(realGramAssistantController(context: context, focusPeerId: nil, initialRequest: request))
        case .autoReply:
            pushControllerImpl?(realGramAIAutoReplyController(context: context))
        case .memory:
            pushControllerImpl?(realGramAIMemoryController(context: context))
        case .voice:
            pushControllerImpl?(realGramVoiceController(context: context))
        case .guest:
            pushControllerImpl?(realGramGuestAIController(context: context))
        case .watchdog:
            pushControllerImpl?(realGramWatchdogController(context: context))
        case .translation:
            pushControllerImpl?(realGramTranslationChatsController(context: context))
        case .recap:
            pushControllerImpl?(realGramRecapController(context: context))
        case .peace:
            pushControllerImpl?(realGramPeaceChatsController(context: context))
        case .effects:
            pushControllerImpl?(realGramEffectsController(context: context))
        case .archive:
            pushControllerImpl?(realGramArchiveController(context: context))
        case .storage:
            pushControllerImpl?(realGramStorageController(context: context))
        case .background:
            pushControllerImpl?(realGramBackgroundController(context: context))
        case .backup:
            pushControllerImpl?(realGramBackupController(context: context))
        }
    })

    let signal = combineLatest(queue: .mainQueue(),
        context.sharedContext.presentationData,
        realGramSettingsSignal(),
        realGramAISettingsSignal(),
        usageState.get()
    )
    |> map { presentationData, values, aiConfig, usage -> (ItemListControllerState, (ItemListNodeState, Any)) in
        let strings = RealGramStrings.s(presentationData)
        let controllerState = ItemListControllerState(presentationData: ItemListPresentationData(presentationData), title: .text(strings.title), leftNavigationButton: nil, rightNavigationButton: nil, backNavigationButton: ItemListBackButton(title: presentationData.strings.Common_Back))
        let listState = ItemListNodeState(presentationData: ItemListPresentationData(presentationData), entries: realGramSettingsEntries(presentationData: presentationData, strings: strings, values: values, aiConfig: aiConfig, accountPeerId: context.account.peerId.toInt64(), isOwner: isOwner, usage: usage), style: .blocks, animateChanges: false)
        return (controllerState, (listState, arguments))
    }

    let controller = ItemListController(context: context, state: signal)
    pushControllerImpl = { [weak controller] c in
        controller?.push(c)
    }
    return controller
}

/// The Settings row's icons (vector-drawn, see `RealGramIcons`).
public let realGramSettingsIcon: UIImage = RealGramIcons.realGramSettingsIcon
public let realGramGhostSettingsIcon: UIImage = RealGramIcons.ghostSettingsIcon
public let realGramAISettingsIcon: UIImage = RealGramIcons.aiSettingsIcon
