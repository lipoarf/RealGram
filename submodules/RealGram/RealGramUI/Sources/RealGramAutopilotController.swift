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

/// The account's autopilot channels, now and after every change.
private func realGramAutopilotSignal(accountPeerId: EnginePeer.Id) -> Signal<[Int64: RealGramAutopilotConfig], NoError> {
    return Signal { subscriber in
        let disposable = RealGramAutopilotStore.shared.observe {
            subscriber.putNext(RealGramAutopilotStore.shared.channels(accountPeerId: accountPeerId.toInt64()))
        }
        return ActionDisposable {
            disposable.dispose()
        }
    }
}

func realGramActionSheet(presentationData: PresentationData, title: String?, actions: [(title: String, isDestructive: Bool, action: () -> Void)]) -> ActionSheetController {
    let actionSheet = ActionSheetController(presentationData: presentationData)
    var items: [ActionSheetItem] = []
    if let title {
        items.append(ActionSheetTextItem(title: title))
    }
    for action in actions {
        items.append(ActionSheetButtonItem(title: action.title, color: action.isDestructive ? .destructive : .accent, action: { [weak actionSheet] in
            actionSheet?.dismissAnimated()
            action.action()
        }))
    }
    actionSheet.setItemGroups([
        ActionSheetItemGroup(items: items),
        ActionSheetItemGroup(items: [
            ActionSheetButtonItem(title: presentationData.strings.Common_Cancel, color: .accent, font: .bold, action: { [weak actionSheet] in
                actionSheet?.dismissAnimated()
            })
        ])
    ])
    return actionSheet
}

// MARK: - The channels

private final class RealGramAutopilotListArguments {
    let open: (Int64) -> Void
    let add: () -> Void

    init(open: @escaping (Int64) -> Void, add: @escaping () -> Void) {
        self.open = open
        self.add = add
    }
}

private enum RealGramAutopilotListEntry: ItemListNodeEntry {
    case hero(RealGramHero)
    case header(String)
    case channel(Int32, Int64, String, String)
    case add(String)
    case footer(String)

    var section: ItemListSectionId {
        return 0
    }

    var stableId: Int32 {
        switch self {
        case .hero:
            return -1
        case .header:
            return 0
        case let .channel(index, _, _, _):
            return 1 + index
        case .add:
            return 10000
        case .footer:
            return 10001
        }
    }

    static func <(lhs: RealGramAutopilotListEntry, rhs: RealGramAutopilotListEntry) -> Bool {
        return lhs.stableId < rhs.stableId
    }

    func item(presentationData: ItemListPresentationData, arguments: Any) -> ListViewItem {
        let arguments = arguments as! RealGramAutopilotListArguments
        switch self {
        case let .hero(hero):
            return RealGramHeroItem(presentationData: presentationData, context: nil, hero: hero, sectionId: self.section)
        case let .header(text):
            return ItemListSectionHeaderItem(presentationData: presentationData, text: text, sectionId: self.section)
        case let .channel(_, peerId, title, label):
            return ItemListDisclosureItem(presentationData: presentationData, systemStyle: .glass, icon: RealGramIcons.autopilotSettingsIcon, title: title, label: label, sectionId: self.section, style: .blocks, action: {
                arguments.open(peerId)
            })
        case let .add(title):
            return ItemListActionItem(presentationData: presentationData, systemStyle: .glass, title: title, kind: .generic, alignment: .natural, sectionId: self.section, style: .blocks, action: {
                arguments.add()
            })
        case let .footer(text):
            return ItemListTextItem(presentationData: presentationData, text: .plain(text), sectionId: self.section)
        }
    }
}

/// Settings ▸ RealGram ▸ Channel Autopilot.
public func realGramAutopilotController(context: AccountContext) -> ViewController {
    var pushControllerImpl: ((ViewController) -> Void)?
    let accountPeerId = context.account.peerId

    let arguments = RealGramAutopilotListArguments(open: { peerId in
        pushControllerImpl?(realGramAutopilotChannelController(context: context, peerId: EnginePeer.Id(peerId)))
    }, add: {
        let presentationData = context.sharedContext.currentPresentationData.with { $0 }
        let picker = context.sharedContext.makePeerSelectionController(PeerSelectionControllerParams(context: context, filter: [.onlyWriteable, .onlyChannels, .excludeDisabled], hasContactSelector: false, hasGlobalSearch: false, title: RealGramStrings.t(presentationData, "Ваш канал", "Your Channel")))
        picker.peerSelected = { [weak picker] peer, _ in
            if RealGramAutopilotStore.shared.config(accountPeerId: accountPeerId.toInt64(), peerId: peer.id.toInt64()) == nil {
                RealGramAutopilotStore.shared.update(accountPeerId: accountPeerId.toInt64(), peerId: peer.id.toInt64()) { config in
                    // A channel named after RealGram is most likely about it.
                    let title = peer.displayTitle(strings: presentationData.strings, displayOrder: presentationData.nameDisplayOrder)
                    config.isAboutRealGram = title.lowercased().contains("realgram")
                }
            }
            picker?.dismiss()
            pushControllerImpl?(realGramAutopilotChannelController(context: context, peerId: peer.id))
        }
        pushControllerImpl?(picker)
    })

    let channels = realGramAutopilotSignal(accountPeerId: accountPeerId)
    |> mapToSignal { channels -> Signal<[(Int64, String, RealGramAutopilotConfig)], NoError> in
        if channels.isEmpty {
            return .single([])
        }
        return context.engine.data.get(EngineDataMap(channels.keys.map { TelegramEngine.EngineData.Item.Peer.Peer(id: EnginePeer.Id($0)) }))
        |> map { peers -> [(Int64, String, RealGramAutopilotConfig)] in
            let presentationData = context.sharedContext.currentPresentationData.with { $0 }
            return channels.map { peerId, config -> (Int64, String, RealGramAutopilotConfig) in
                let peer = peers[EnginePeer.Id(peerId)].flatMap { $0 }
                return (peerId, peer?.displayTitle(strings: presentationData.strings, displayOrder: presentationData.nameDisplayOrder) ?? "?", config)
            }.sorted(by: { $0.1 < $1.1 })
        }
    }

    let signal = combineLatest(queue: .mainQueue(), context.sharedContext.presentationData, channels)
    |> map { presentationData, channels -> (ItemListControllerState, (ItemListNodeState, Any)) in
        let t: (String, String) -> String = { russian, english in
            return RealGramStrings.t(presentationData, russian, english)
        }
        var entries: [RealGramAutopilotListEntry] = []
        entries.append(.hero(RealGramHero(picture: .icon("wand.and.stars", RealGramIcons.aiColors), title: t("Автопилот каналов", "Channel Autopilot"), text: t("ИИ готовит посты для ваших каналов по расписанию.", "The AI prepares posts for your channels on schedule."))))
        if !channels.isEmpty {
            entries.append(.header(t("КАНАЛЫ", "CHANNELS")))
        }
        for (index, channel) in channels.enumerated() {
            let drafts = channel.2.posts.filter { $0.state == .draft }.count
            let label: String
            if drafts > 0 {
                label = t("Ждут вас: \(drafts)", "Waiting: \(drafts)")
            } else {
                label = channel.2.isEnabled ? t("Работает", "On") : t("Выключен", "Off")
            }
            entries.append(.channel(Int32(index), channel.0, channel.1, label))
        }
        entries.append(.add(t("Добавить канал", "Add Channel")))
        entries.append(.footer(t("ИИ ведёт канал за вас: придумывает и пишет посты на неделю вперёд, рисует к ним карточки и ставит в отложенные. Публикует их сам Telegram, даже если телефон выключен. Новые посты ИИ пишет, пока RealGram запущен.", "The AI runs a channel for you: it thinks up and writes posts for the week ahead, makes their pictures and schedules them. Telegram publishes them by itself, even with the phone off. The AI writes new posts while RealGram is running.")))
        let controllerState = ItemListControllerState(presentationData: ItemListPresentationData(presentationData), title: .text(t("Автопилот канала", "Channel Autopilot")), leftNavigationButton: nil, rightNavigationButton: nil, backNavigationButton: ItemListBackButton(title: presentationData.strings.Common_Back))
        let listState = ItemListNodeState(presentationData: ItemListPresentationData(presentationData), entries: entries, style: .blocks, animateChanges: false)
        return (controllerState, (listState, arguments))
    }

    let controller = ItemListController(context: context, state: signal)
    pushControllerImpl = { [weak controller] c in
        controller?.push(c)
    }
    return controller
}

// MARK: - One channel

private final class RealGramAutopilotChannelArguments {
    let update: (@escaping (inout RealGramAutopilotConfig) -> Void) -> Void
    let setPublishesItself: (Bool) -> Void
    let chooseFrequency: () -> Void
    let chooseHour: () -> Void
    let write: () -> Void
    let approveAll: () -> Void
    let openPost: (RealGramAutopilotPost) -> Void
    let remove: () -> Void

    init(update: @escaping (@escaping (inout RealGramAutopilotConfig) -> Void) -> Void, setPublishesItself: @escaping (Bool) -> Void, chooseFrequency: @escaping () -> Void, chooseHour: @escaping () -> Void, write: @escaping () -> Void, approveAll: @escaping () -> Void, openPost: @escaping (RealGramAutopilotPost) -> Void, remove: @escaping () -> Void) {
        self.update = update
        self.setPublishesItself = setPublishesItself
        self.chooseFrequency = chooseFrequency
        self.chooseHour = chooseHour
        self.write = write
        self.approveAll = approveAll
        self.openPost = openPost
        self.remove = remove
    }
}

private enum RealGramAutopilotChannelEntry: ItemListNodeEntry {
    case enabled(String, Bool)
    case write(String)
    case status(String)
    case draftsHeader(String)
    case draft(Int32, String, RealGramAutopilotPost)
    case approveAll(String)
    case draftsFooter(String)
    case topicHeader(String)
    case topic(String, String)
    case aboutRealGram(String, Bool)
    case topicFooter(String)
    case styleHeader(String)
    case style(String, String)
    case planHeader(String)
    case frequency(String, String)
    case hour(String, String)
    case cards(String, Bool)
    case polls(String, Bool)
    case publishesItself(String, Bool)
    case planFooter(String)
    case sentHeader(String)
    case sent(Int32, String, RealGramAutopilotPost)
    case sentFooter(String)
    case remove(String)

    var section: ItemListSectionId {
        switch self {
        case .enabled, .write, .status:
            return 0
        case .draftsHeader, .draft, .approveAll, .draftsFooter:
            return 1
        case .topicHeader, .topic, .aboutRealGram, .topicFooter:
            return 2
        case .styleHeader, .style:
            return 3
        case .planHeader, .frequency, .hour, .cards, .polls, .publishesItself, .planFooter:
            return 4
        case .sentHeader, .sent, .sentFooter:
            return 5
        case .remove:
            return 6
        }
    }

    var stableId: Int32 {
        switch self {
        case .enabled:
            return 0
        case .write:
            return 1
        case .status:
            return 2
        case .draftsHeader:
            return 10
        case let .draft(index, _, _):
            return 11 + index
        case .approveAll:
            return 1000
        case .draftsFooter:
            return 1001
        case .topicHeader:
            return 2000
        case .topic:
            return 2001
        case .aboutRealGram:
            return 2002
        case .topicFooter:
            return 2003
        case .styleHeader:
            return 2004
        case .style:
            return 2005
        case .planHeader:
            return 3000
        case .frequency:
            return 3001
        case .hour:
            return 3002
        case .cards:
            return 3003
        case .polls:
            return 3004
        case .publishesItself:
            return 3005
        case .planFooter:
            return 3006
        case .sentHeader:
            return 4000
        case let .sent(index, _, _):
            return 4001 + index
        case .sentFooter:
            return 5000
        case .remove:
            return 6000
        }
    }

    static func <(lhs: RealGramAutopilotChannelEntry, rhs: RealGramAutopilotChannelEntry) -> Bool {
        return lhs.stableId < rhs.stableId
    }

    func item(presentationData: ItemListPresentationData, arguments: Any) -> ListViewItem {
        let arguments = arguments as! RealGramAutopilotChannelArguments
        switch self {
        case let .draftsHeader(text), let .topicHeader(text), let .styleHeader(text), let .planHeader(text), let .sentHeader(text):
            return ItemListSectionHeaderItem(presentationData: presentationData, text: text, sectionId: self.section)
        case let .status(text), let .draftsFooter(text), let .topicFooter(text), let .planFooter(text), let .sentFooter(text):
            return ItemListTextItem(presentationData: presentationData, text: .plain(text), sectionId: self.section)
        case let .enabled(title, value):
            return self.switchItem(presentationData, title, value) { value in
                arguments.update { $0.isEnabled = value }
                if value {
                    arguments.write()
                }
            }
        case let .write(title):
            return self.actionItem(presentationData, title, .generic, arguments.write)
        case let .approveAll(title):
            return self.actionItem(presentationData, title, .generic, arguments.approveAll)
        case let .remove(title):
            return self.actionItem(presentationData, title, .destructive, arguments.remove)
        case let .draft(_, text, post), let .sent(_, text, post):
            return ItemListMultilineTextItem(presentationData: presentationData, text: text, enabledEntityTypes: [], sectionId: self.section, style: .blocks, action: {
                arguments.openPost(post)
            })
        case let .topic(placeholder, value):
            return ItemListMultilineInputItem(presentationData: presentationData, systemStyle: .glass, text: value, placeholder: placeholder, maxLength: ItemListMultilineInputItemTextLimit(value: 4000, display: false), sectionId: self.section, style: .blocks, textUpdated: { text in
                arguments.update { $0.topic = text }
            })
        case let .style(placeholder, value):
            return ItemListMultilineInputItem(presentationData: presentationData, systemStyle: .glass, text: value, placeholder: placeholder, maxLength: ItemListMultilineInputItemTextLimit(value: 1000, display: false), sectionId: self.section, style: .blocks, textUpdated: { text in
                arguments.update { $0.style = text }
            })
        case let .aboutRealGram(title, value):
            return self.switchItem(presentationData, title, value) { value in
                arguments.update { $0.isAboutRealGram = value }
            }
        case let .frequency(title, label):
            return ItemListDisclosureItem(presentationData: presentationData, systemStyle: .glass, title: title, label: label, sectionId: self.section, style: .blocks, action: {
                arguments.chooseFrequency()
            })
        case let .hour(title, label):
            return ItemListDisclosureItem(presentationData: presentationData, systemStyle: .glass, title: title, label: label, sectionId: self.section, style: .blocks, action: {
                arguments.chooseHour()
            })
        case let .cards(title, value):
            return self.switchItem(presentationData, title, value) { value in
                arguments.update { $0.makesCards = value }
            }
        case let .polls(title, value):
            return self.switchItem(presentationData, title, value) { value in
                arguments.update { $0.makesPolls = value }
            }
        case let .publishesItself(title, value):
            return self.switchItem(presentationData, title, value) { value in
                arguments.setPublishesItself(value)
            }
        }
    }

    private func switchItem(_ presentationData: ItemListPresentationData, _ title: String, _ value: Bool, _ updated: @escaping (Bool) -> Void) -> ListViewItem {
        return ItemListSwitchItem(presentationData: presentationData, systemStyle: .glass, title: title, value: value, sectionId: self.section, style: .blocks, updated: updated)
    }

    private func actionItem(_ presentationData: ItemListPresentationData, _ title: String, _ kind: ItemListActionKind, _ action: @escaping () -> Void) -> ListViewItem {
        return ItemListActionItem(presentationData: presentationData, systemStyle: .glass, title: title, kind: kind, alignment: .natural, sectionId: self.section, style: .blocks, action: action)
    }
}

/// A post as its row shows it: when it goes out, then the text.
private func realGramAutopilotPostText(_ presentationData: PresentationData, _ post: RealGramAutopilotPost) -> String {
    var text = RealGramAutopilotFormat.date(post.date)
    if post.isPoll {
        text += RealGramStrings.t(presentationData, " · опрос", " · poll")
    } else if !post.title.isEmpty {
        text += " · " + post.title
    }
    text += "\n\n" + realGramParseAIMarkdown(post.text).0
    for option in post.options {
        text += "\n○ " + option
    }
    return text
}

private func realGramAutopilotChannelEntries(presentationData: PresentationData, config: RealGramAutopilotConfig, isWorking: Bool) -> [RealGramAutopilotChannelEntry] {
    let t: (String, String) -> String = { russian, english in
        return RealGramStrings.t(presentationData, russian, english)
    }
    var entries: [RealGramAutopilotChannelEntry] = []
    entries.append(.enabled(t("Автопилот", "Autopilot"), config.isEnabled))
    entries.append(.write(isWorking ? t("ИИ пишет посты…", "The AI is writing…") : t("Написать посты на неделю", "Write the Week's Posts")))
    entries.append(.status(config.status.isEmpty ? t("Расскажите ниже, о чём канал, и включите автопилот.", "Say below what the channel is about and turn the autopilot on.") : t("Последнее: ", "Last: ") + config.status))

    let drafts = config.posts.filter { $0.state == .draft }
    if !drafts.isEmpty {
        entries.append(.draftsHeader(t("ЖДУТ ВАШЕГО РЕШЕНИЯ", "WAITING FOR YOUR WORD")))
        for (index, post) in drafts.enumerated() {
            entries.append(.draft(Int32(index), realGramAutopilotPostText(presentationData, post), post))
        }
        entries.append(.approveAll(t("Одобрить все (\(drafts.count))", "Approve All (\(drafts.count))")))
        entries.append(.draftsFooter(t("Нажмите на пост, чтобы одобрить, изменить, переписать или удалить. Одобренные уходят в отложенные сообщения канала.", "Tap a post to approve, edit, rewrite or delete it. Approved ones go into the channel's scheduled messages.")))
    }

    entries.append(.topicHeader(t("О ЧЁМ КАНАЛ", "WHAT IT IS ABOUT")))
    entries.append(.topic(t("О чём канал, для кого, какие факты использовать. ИИ пишет только по этому и ничего не выдумывает", "What it is about, for whom, which facts to use. The AI writes from this only and makes nothing up"), config.topic))
    entries.append(.aboutRealGram(t("Канал о RealGram", "About RealGram"), config.isAboutRealGram))
    entries.append(.topicFooter(t("Для канала о RealGram ИИ знает, что есть в каждой версии, и сам пишет о новых, даже если вы ещё не обновились.", "For a channel about RealGram the AI knows what is in every version and writes about new ones by itself, even before you update.")))

    entries.append(.styleHeader(t("СТИЛЬ", "STYLE")))
    entries.append(.style(t("Например: на «ты», коротко, с юмором", "For example: informal, short, with humour"), config.style))

    entries.append(.planHeader(t("КАК ВЕСТИ", "HOW TO RUN IT")))
    entries.append(.frequency(t("Постов в неделю", "Posts a Week"), "\(config.postsPerWeek)"))
    entries.append(.hour(t("Время", "Time"), "\(config.hour):00"))
    entries.append(.cards(t("Карточка с заголовком", "Picture with a Headline"), config.makesCards))
    entries.append(.polls(t("Опросы", "Polls"), config.makesPolls))
    entries.append(.publishesItself(t("Публиковать без моего одобрения", "Publish Without Asking Me"), config.publishesItself))
    entries.append(.planFooter(config.publishesItself ? t("Посты сразу уходят в отложенные. Их видно и можно изменить в канале: отложенные сообщения.", "Posts go straight into the scheduled messages. See and change them in the channel: scheduled messages.") : t("Сначала посты показываются вам.", "Posts are shown to you first.")))

    let sent = config.posts.filter { $0.state == .sent }.suffix(10)
    if !sent.isEmpty {
        entries.append(.sentHeader(t("ЗАПЛАНИРОВАНЫ И ВЫШЛИ", "SCHEDULED AND PUBLISHED")))
        for (index, post) in sent.reversed().enumerated() {
            entries.append(.sent(Int32(index), realGramAutopilotPostText(presentationData, post), post))
        }
        entries.append(.sentFooter(t("Последние 10. Изменить или отменить запланированный пост можно в канале, в отложенных сообщениях.", "The last 10. Change or cancel a scheduled post in the channel's scheduled messages.")))
    }
    entries.append(.remove(t("Убрать канал из автопилота", "Remove the Channel from the Autopilot")))
    return entries
}

private func realGramAutopilotChannelController(context: AccountContext, peerId: EnginePeer.Id) -> ViewController {
    var pushControllerImpl: ((ViewController) -> Void)?
    var presentControllerImpl: ((ViewController) -> Void)?
    var dismissImpl: (() -> Void)?
    let accountPeerId = context.account.peerId.toInt64()

    let update: (@escaping (inout RealGramAutopilotConfig) -> Void) -> Void = { f in
        RealGramAutopilotStore.shared.update(accountPeerId: accountPeerId, peerId: peerId.toInt64(), f)
    }
    let sheet: (String?, [(title: String, isDestructive: Bool, action: () -> Void)]) -> Void = { title, actions in
        let presentationData = context.sharedContext.currentPresentationData.with { $0 }
        presentControllerImpl?(realGramActionSheet(presentationData: presentationData, title: title, actions: actions))
    }
    let t: (String, String) -> String = { russian, english in
        return RealGramStrings.t(context.sharedContext.currentPresentationData.with { $0 }, russian, english)
    }

    let arguments = RealGramAutopilotChannelArguments(update: update, setPublishesItself: { value in
        if !value {
            update { $0.publishesItself = false }
            return
        }
        // On until the question is answered, so the switch can go back.
        update { $0.publishesItself = true }
        let presentationData = context.sharedContext.currentPresentationData.with { $0 }
        presentControllerImpl?(textAlertController(context: context, title: nil, text: t("Посты будут выходить в канале без вашей проверки. ИИ пишет только по фактам, которые вы дали, но может ошибиться.", "Posts will go out in the channel without your look at them. The AI writes only from the facts you gave, but it can be wrong."), actions: [
            TextAlertAction(type: .genericAction, title: presentationData.strings.Common_Cancel, action: {
                update { $0.publishesItself = false }
            }),
            TextAlertAction(type: .defaultAction, title: t("Публиковать", "Publish"), action: {})
        ], dismissOnOutsideTap: false))
    }, chooseFrequency: {
        sheet(t("Сколько постов в неделю", "How many posts a week"), RealGramAutopilotConfig.frequencies.map { value -> (title: String, isDestructive: Bool, action: () -> Void) in
            return ("\(value)", false, {
                update { $0.postsPerWeek = value }
            })
        })
    }, chooseHour: {
        sheet(t("Когда выходят посты", "When posts go out"), RealGramAutopilotConfig.hours.map { value -> (title: String, isDestructive: Bool, action: () -> Void) in
            return ("\(value):00", false, {
                update { $0.hour = value }
            })
        })
    }, write: {
        RealGramChannelAutopilot.shared.work(context: context, peerId: peerId, force: true)
    }, approveAll: {
        RealGramChannelAutopilot.shared.publishAll(context: context, peerId: peerId)
    }, openPost: { post in
        if post.state == .sent {
            return
        }
        let isDue = post.date > Int32(Date().timeIntervalSince1970) + 60
        var actions: [(title: String, isDestructive: Bool, action: () -> Void)] = []
        if isDue {
            actions.append((t("Одобрить на \(RealGramAutopilotFormat.date(post.date))", "Approve for \(RealGramAutopilotFormat.date(post.date))"), false, {
                RealGramChannelAutopilot.shared.publish(context: context, peerId: peerId, postId: post.id, now: false)
            }))
        }
        actions.append((t("Опубликовать сейчас", "Publish Now"), false, {
            RealGramChannelAutopilot.shared.publish(context: context, peerId: peerId, postId: post.id, now: true)
        }))
        actions.append((t("Изменить", "Edit"), false, {
            pushControllerImpl?(realGramAutopilotPostController(context: context, peerId: peerId, post: post))
        }))
        actions.append((t("Переписать по-другому", "Write It Another Way"), false, {
            RealGramChannelAutopilot.shared.rewrite(context: context, peerId: peerId, postId: post.id)
        }))
        actions.append((t("Удалить", "Delete"), true, {
            update { config in
                config.posts.removeAll(where: { $0.id == post.id && $0.state == .draft })
            }
        }))
        sheet(nil, actions)
    }, remove: {
        sheet(t("Уже запланированные посты останутся в канале.", "Posts already scheduled stay in the channel."), [
            (t("Убрать", "Remove"), true, {
                dismissImpl?()
                RealGramAutopilotStore.shared.remove(accountPeerId: accountPeerId, peerId: peerId.toInt64())
            })
        ])
    })

    let signal = combineLatest(queue: .mainQueue(),
        context.sharedContext.presentationData,
        realGramAutopilotSignal(accountPeerId: context.account.peerId),
        context.engine.data.get(TelegramEngine.EngineData.Item.Peer.Peer(id: peerId))
    )
    |> map { presentationData, channels, peer -> (ItemListControllerState, (ItemListNodeState, Any)) in
        let config = channels[peerId.toInt64()] ?? RealGramAutopilotConfig()
        let title = peer?.displayTitle(strings: presentationData.strings, displayOrder: presentationData.nameDisplayOrder) ?? ""
        let controllerState = ItemListControllerState(presentationData: ItemListPresentationData(presentationData), title: .text(title), leftNavigationButton: nil, rightNavigationButton: nil, backNavigationButton: ItemListBackButton(title: presentationData.strings.Common_Back))
        let listState = ItemListNodeState(presentationData: ItemListPresentationData(presentationData), entries: realGramAutopilotChannelEntries(presentationData: presentationData, config: config, isWorking: RealGramChannelAutopilot.shared.isWorking(context: context, peerId: peerId)), style: .blocks, animateChanges: false)
        return (controllerState, (listState, arguments))
    }

    let controller = ItemListController(context: context, state: signal)
    pushControllerImpl = { [weak controller] c in
        controller?.push(c)
    }
    presentControllerImpl = { [weak controller] c in
        controller?.view.endEditing(true)
        controller?.present(c, in: .window(.root))
    }
    dismissImpl = { [weak controller] in
        controller?.dismiss()
    }
    return controller
}

// MARK: - Editing a post

private final class RealGramAutopilotPostArguments {
    let updated: (String) -> Void

    init(updated: @escaping (String) -> Void) {
        self.updated = updated
    }
}

private enum RealGramAutopilotPostEntry: ItemListNodeEntry {
    case text(String)
    case footer(String)

    var section: ItemListSectionId {
        return 0
    }

    var stableId: Int32 {
        switch self {
        case .text:
            return 0
        case .footer:
            return 1
        }
    }

    static func <(lhs: RealGramAutopilotPostEntry, rhs: RealGramAutopilotPostEntry) -> Bool {
        return lhs.stableId < rhs.stableId
    }

    func item(presentationData: ItemListPresentationData, arguments: Any) -> ListViewItem {
        let arguments = arguments as! RealGramAutopilotPostArguments
        switch self {
        case let .text(text):
            return ItemListMultilineInputItem(presentationData: presentationData, systemStyle: .glass, text: text, placeholder: "", maxLength: ItemListMultilineInputItemTextLimit(value: 3500, display: false), sectionId: self.section, style: .blocks, textUpdated: { text in
                arguments.updated(text)
            })
        case let .footer(text):
            return ItemListTextItem(presentationData: presentationData, text: .plain(text), sectionId: self.section)
        }
    }
}

private func realGramAutopilotPostController(context: AccountContext, peerId: EnginePeer.Id, post: RealGramAutopilotPost) -> ViewController {
    let text = ValuePromise<String>(post.text, ignoreRepeated: true)
    let arguments = RealGramAutopilotPostArguments(updated: { value in
        text.set(value)
        let trimmed = value.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.isEmpty {
            return
        }
        RealGramAutopilotStore.shared.update(accountPeerId: context.account.peerId.toInt64(), peerId: peerId.toInt64()) { config in
            if let index = config.posts.firstIndex(where: { $0.id == post.id && $0.state == .draft }) {
                config.posts[index].text = trimmed
            }
        }
    })
    let signal = combineLatest(queue: .mainQueue(), context.sharedContext.presentationData, text.get())
    |> map { presentationData, text -> (ItemListControllerState, (ItemListNodeState, Any)) in
        let controllerState = ItemListControllerState(presentationData: ItemListPresentationData(presentationData), title: .text(RealGramStrings.t(presentationData, "Пост", "Post")), leftNavigationButton: nil, rightNavigationButton: nil, backNavigationButton: ItemListBackButton(title: presentationData.strings.Common_Back))
        let entries: [RealGramAutopilotPostEntry] = [
            .text(text),
            .footer(RealGramStrings.t(presentationData, "Сохраняется само. **Жирный** — между двойными звёздочками.", "Saved as you type. **Bold** goes between double asterisks."))
        ]
        let listState = ItemListNodeState(presentationData: ItemListPresentationData(presentationData), entries: entries, style: .blocks, animateChanges: false)
        return (controllerState, (listState, arguments))
    }
    return ItemListController(context: context, state: signal)
}
