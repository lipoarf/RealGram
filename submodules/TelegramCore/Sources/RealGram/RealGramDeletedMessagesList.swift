import Foundation
import Postbox
import SwiftSignalKit

/// What RealGram keeps of one chat's deleted messages.
public struct RealGramKeptChat: Equatable {
    public let peerId: EnginePeer.Id
    public let count: Int
    /// Bytes of their photos, videos and files on this device.
    public let size: Int64
}

private func realGramScanKept(transaction: Transaction, peerId: PeerId, limit: Int, _ f: (Message, RealGramDeletedMessageAttribute) -> Void) {
    transaction.scanTopMessages(peerId: peerId, namespace: Namespaces.Message.Local, limit: limit, { message in
        if let attribute = message.realGramDeletedAttribute {
            f(message, attribute)
        }
        return true
    })
}

public extension TelegramEngine.Messages {
    /// RealGram: the kept copies of messages someone deleted in `peerId` (`RealGramDeletedMessageAttribute`), oldest
    /// first, as stored when asked. The copies live in the chat's local namespace, beside its other local messages.
    func realGramDeletedMessages(peerId: EnginePeer.Id, limit: Int = 2000) -> Signal<[EngineRawMessage], NoError> {
        return self.account.postbox.transaction { transaction -> [EngineRawMessage] in
            var result: [Message] = []
            realGramScanKept(transaction: transaction, peerId: peerId, limit: limit, { message, _ in
                result.append(message)
            })
            result.sort(by: { $0.index < $1.index })
            return result
        }
    }

    /// The same of every chat in the chat list, the last deleted first.
    func realGramAllDeletedMessages(limit: Int = 1000) -> Signal<[EngineRawMessage], NoError> {
        return self.account.postbox.transaction { transaction -> [EngineRawMessage] in
            var result: [(deletedAt: Int32, message: Message)] = []
            for peerId in transaction.chatListGetAllPeerIds() {
                realGramScanKept(transaction: transaction, peerId: peerId, limit: limit, { message, attribute in
                    result.append((attribute.deletedAt, message))
                })
            }
            result.sort(by: { $0.deletedAt != $1.deletedAt ? $0.deletedAt > $1.deletedAt : $0.message.index > $1.message.index })
            return result.prefix(limit).map { $0.message }
        }
    }

    /// How much the kept copies take, chat by chat, the largest first.
    func realGramKeptChats() -> Signal<[RealGramKeptChat], NoError> {
        let mediaBox = self.account.postbox.mediaBox
        return self.account.postbox.transaction { transaction -> [(PeerId, Int, [MediaResourceId])] in
            var result: [(PeerId, Int, [MediaResourceId])] = []
            for peerId in transaction.chatListGetAllPeerIds() {
                var count = 0
                var resourceIds: [MediaResourceId] = []
                realGramScanKept(transaction: transaction, peerId: peerId, limit: 100_000, { message, _ in
                    count += 1
                    addMessageMediaResourceIdsToRemove(message: message, resourceIds: &resourceIds)
                })
                if count != 0 {
                    result.append((peerId, count, resourceIds))
                }
            }
            return result
        }
        |> deliverOn(Queue.concurrentDefaultQueue())
        |> map { chats -> [RealGramKeptChat] in
            return chats.map { peerId, count, resourceIds -> RealGramKeptChat in
                let size = Set(resourceIds).reduce(Int64(0), { $0 + mediaBox.fileSizeForId($1) })
                return RealGramKeptChat(peerId: peerId, count: count, size: size)
            }
            .sorted(by: { $0.size != $1.size ? $0.size > $1.size : $0.count > $1.count })
        }
    }

    /// Deletes the kept copies, with their files, and the earlier texts of edited messages: of `peerId` or of every
    /// chat (nil), those kept before `date` or all of them (nil).
    func realGramRemoveKept(peerId: EnginePeer.Id?, before date: Int32?) -> Signal<Never, NoError> {
        let mediaBox = self.account.postbox.mediaBox
        return self.account.postbox.transaction { transaction -> [MediaResourceId] in
            var resourceIds: [MediaResourceId] = []
            for chatId in peerId.flatMap({ [$0] }) ?? transaction.chatListGetAllPeerIds() {
                var ids: [MessageId] = []
                realGramScanKept(transaction: transaction, peerId: chatId, limit: 100_000, { message, attribute in
                    if let date, attribute.deletedAt >= date {
                        return
                    }
                    ids.append(message.id)
                    addMessageMediaResourceIdsToRemove(message: message, resourceIds: &resourceIds)
                })
                if !ids.isEmpty {
                    transaction.deleteMessages(ids, forEachMedia: nil)
                }
            }
            return resourceIds
        }
        |> deliverOn(Queue.concurrentDefaultQueue())
        |> mapToSignal { resourceIds -> Signal<Never, NoError> in
            realGramEditHistoryStore(mediaBox: mediaBox)?.remove(peerKey: peerId?.toInt64(), before: date)
            if resourceIds.isEmpty {
                return .complete()
            }
            return mediaBox.removeCachedResources(Array(Set(resourceIds)), force: true)
            |> ignoreValues
        }
    }
}
