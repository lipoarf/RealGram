import Foundation
import Postbox
import SwiftSignalKit

public extension TelegramEngine.Messages {
    /// RealGram: the kept copies of messages someone deleted in `peerId` (`RealGramDeletedMessageAttribute`), oldest
    /// first, as stored when asked. The copies live in the chat's local namespace, beside its other local messages.
    func realGramDeletedMessages(peerId: EnginePeer.Id, limit: Int = 2000) -> Signal<[EngineRawMessage], NoError> {
        return self.account.postbox.transaction { transaction -> [EngineRawMessage] in
            var result: [Message] = []
            transaction.scanTopMessages(peerId: peerId, namespace: Namespaces.Message.Local, limit: limit, { message in
                if message.realGramDeletedAttribute != nil {
                    result.append(message)
                }
                return true
            })
            result.sort(by: { $0.index < $1.index })
            return result
        }
    }
}
