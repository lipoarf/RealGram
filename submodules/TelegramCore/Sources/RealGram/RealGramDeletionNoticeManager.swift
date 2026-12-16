import Foundation
import Postbox
import SwiftSignalKit
import RealGramCore

/// Posts RealGram's deletion notice in chats where a deleted message was kept: one notice per batch of deletions
/// (3 s), at most one per chat per 30 s (`RealGramNoticeThrottle`), only where `RealGramArchivePolicy.shouldNotify`
/// allows. The chats come from the account's `RealGramPendingNotices`, which the replay fills (in the app or in the
/// notification extension) and this drains at start and whenever it changes. Main app only.
private final class RealGramDeletionNoticeContext {
    private let queue = Queue()
    private weak var account: Account?
    private let pending: RealGramPendingNotices
    private let throttle = RealGramNoticeThrottle()
    private var observer: NSObjectProtocol?
    private var foregroundObserver: NSObjectProtocol?
    private let sendDisposables = DisposableSet()

    init(account: Account) {
        self.account = account
        self.pending = RealGramPendingNotices.forAccount(accountPeerKey: account.peerId.toInt64())
    }

    deinit {
        if let observer = self.observer {
            NotificationCenter.default.removeObserver(observer)
        }
        if let foregroundObserver = self.foregroundObserver {
            NotificationCenter.default.removeObserver(foregroundObserver)
        }
        self.sendDisposables.dispose()
    }

    func start() {
        // The notification extension's adds reach this process as Darwin notifications; a suspended app also
        // drains when it comes back to the foreground (UIApplication's notification, named without UIKit).
        RealGramPendingNotices.observeOtherProcesses()
        self.observer = NotificationCenter.default.addObserver(forName: RealGramPendingNotices.didChangeNotification, object: nil, queue: nil, using: { [weak self] _ in
            self?.queue.async {
                self?.drain()
            }
        })
        self.foregroundObserver = NotificationCenter.default.addObserver(forName: Notification.Name("UIApplicationWillEnterForegroundNotification"), object: nil, queue: nil, using: { [weak self] _ in
            self?.queue.async {
                self?.drain()
            }
        })
        self.queue.async { [weak self] in
            self?.drain()
        }
    }

    private func drain() {
        let now = CFAbsoluteTimeGetCurrent()
        for peerKey in self.pending.drain() {
            guard let fireAt = self.throttle.register(peerKey: peerKey, now: now) else {
                continue
            }
            self.queue.after(max(0.0, fireAt - now), { [weak self] in
                self?.send(peerKey: peerKey)
            })
        }
    }

    private func send(peerKey: Int64) {
        self.throttle.markSent(peerKey: peerKey, at: CFAbsoluteTimeGetCurrent())
        guard let account = self.account else {
            return
        }
        let peerId = PeerId(peerKey)
        let settings = RealGramSettings.shared.values
        self.sendDisposables.add((account.postbox.transaction { transaction -> Bool in
            guard let peer = transaction.getPeer(peerId) else {
                return false
            }
            let kind: RealGramChatKind
            if peer is TelegramUser {
                kind = .privateChat
            } else if let channel = peer as? TelegramChannel, case .broadcast = channel.info {
                kind = .channel
            } else if peer is TelegramGroup || peer is TelegramChannel {
                kind = .group
            } else {
                return false
            }
            return RealGramArchivePolicy.shouldNotify(kind: kind, canWrite: canSendMessagesToPeer(EnginePeer(peer)), settings: settings)
        }
        |> mapToSignal { shouldNotify -> Signal<[MessageId?], NoError> in
            guard shouldNotify else {
                return .complete()
            }
            return enqueueMessages(account: account, peerId: peerId, messages: [.message(text: RealGramTexts.deletionNotice, attributes: [], inlineStickers: [:], mediaReference: nil, threadId: nil, replyToMessageId: nil, replyToStoryId: nil, localGroupingKey: nil, correlationId: nil, bubbleUpEmojiOrStickersets: [])])
        }).start())
    }
}

func realGramDeletionNoticeManager(account: Account) -> Signal<Void, NoError> {
    return Signal { _ in
        let context = RealGramDeletionNoticeContext(account: account)
        context.start()
        return ActionDisposable {
            let _ = context
        }
    }
}
