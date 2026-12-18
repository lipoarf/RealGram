import Foundation
import Postbox
import RealGramCore

public struct RealGramDeletionArchiveResult {
    /// Chats where something was kept: each is owed a deletion notice.
    public var archivedPeerIds: Set<PeerId> = []
    /// Media of the kept messages: the deletion must not remove these from the cache.
    public var keptMediaResourceIds: Set<MediaResourceId> = []
    /// The local copies written.
    public var localIds: [MessageId] = []
}

/// Keeps a copy of each deleted message RealGram saves (incoming, cloud, not service, not secret), in the same chat
/// in `Namespaces.Message.Local` with a `RealGramDeletedMessageAttribute`. Called inside the replay's transaction,
/// before Telegram deletes the originals, which it then does as always: state sync is unchanged, and the server's
/// history checks never see the local copies.
enum RealGramDeletionArchiver {
    static func archive(transaction: Transaction, ids: [MessageId], now: Int32, settings: RealGramSettingsValues = RealGramSettings.shared.values) -> RealGramDeletionArchiveResult {
        var result = RealGramDeletionArchiveResult()
        guard settings.saveDeletedMessages else {
            return result
        }
        var storeMessages: [StoreMessage] = []
        var peerIdByGloballyUniqueId: [Int64: PeerId] = [:]
        var keptResourceIds: [MediaResourceId] = []
        for id in ids {
            guard let message = transaction.getMessage(id) else {
                continue
            }
            let isService = message.media.contains(where: { $0 is TelegramMediaAction })
            let isSecretChat = id.peerId.namespace == Namespaces.Peer.SecretChat
            guard RealGramArchivePolicy.shouldArchive(isIncoming: message.flags.contains(.Incoming), namespace: id.namespace, isService: isService, isSecretChat: isSecretChat) else {
                continue
            }
            // A message whose auto-delete timer ran out was deleted by the timer, not by a person.
            if let autoremove = message.attributes.first(where: { $0 is AutoremoveTimeoutMessageAttribute }) as? AutoremoveTimeoutMessageAttribute, let countdownBeginTime = autoremove.countdownBeginTime, countdownBeginTime + autoremove.timeout <= now {
                continue
            }
            var attributes: [MessageAttribute] = message.attributes.filter { attribute in
                return attribute is TextEntitiesMessageAttribute || attribute is ReplyMessageAttribute || attribute is EditedMessageAttribute || attribute is ForwardSourceInfoAttribute || attribute is AudioTranscriptionMessageAttribute
            }
            attributes.append(RealGramDeletedMessageAttribute(originalId: id, deletedAt: now))
            var globallyUniqueId: Int64 = 0
            while globallyUniqueId == 0 || peerIdByGloballyUniqueId[globallyUniqueId] != nil {
                globallyUniqueId = Int64.random(in: Int64.min ... Int64.max)
            }
            peerIdByGloballyUniqueId[globallyUniqueId] = id.peerId
            storeMessages.append(StoreMessage(
                peerId: id.peerId,
                namespace: Namespaces.Message.Local,
                customStableId: nil,
                globallyUniqueId: globallyUniqueId,
                groupingKey: nil,
                threadId: message.threadId,
                timestamp: message.timestamp,
                flags: [.Incoming],
                // Not pinned and no live location: those tags lead to server requests with the copy's local id.
                tags: message.tags.subtracting([.pinned, .liveLocation]),
                globalTags: [],
                localTags: [],
                forwardInfo: message.forwardInfo.map(StoreMessageForwardInfo.init),
                authorId: message.author?.id,
                text: message.text,
                attributes: attributes,
                media: message.media
            ))
            if settings.saveDeletedMedia {
                for media in message.media {
                    addMessageMediaResourceIdsToRemove(media: media, resourceIds: &keptResourceIds)
                }
            }
        }
        if storeMessages.isEmpty {
            return result
        }
        let written = transaction.addMessages(storeMessages, location: .Random)
        var maxLocalIdByPeerId: [PeerId: MessageId] = [:]
        for (globallyUniqueId, localId) in written {
            if let peerId = peerIdByGloballyUniqueId[globallyUniqueId] {
                result.archivedPeerIds.insert(peerId)
                result.localIds.append(localId)
                if let current = maxLocalIdByPeerId[peerId], current.id >= localId.id {
                } else {
                    maxLocalIdByPeerId[peerId] = localId
                }
            }
        }
        // The copies are incoming messages: without this each would add to the chat's unread count.
        for (_, maxLocalId) in maxLocalIdByPeerId {
            transaction.applyIncomingReadMaxId(maxLocalId)
        }
        result.keptMediaResourceIds = Set(keptResourceIds)
        return result
    }
}
