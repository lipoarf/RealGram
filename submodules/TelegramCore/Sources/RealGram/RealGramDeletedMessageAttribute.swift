import Foundation
import Postbox

/// Marks RealGram's local copy of a message someone else deleted: which cloud message it was, and when it went.
public final class RealGramDeletedMessageAttribute: MessageAttribute {
    public let originalId: MessageId
    public let deletedAt: Int32

    public init(originalId: MessageId, deletedAt: Int32) {
        self.originalId = originalId
        self.deletedAt = deletedAt
    }

    public init(decoder: PostboxDecoder) {
        self.originalId = MessageId(
            peerId: PeerId(decoder.decodeInt64ForKey("p", orElse: 0)),
            namespace: decoder.decodeInt32ForKey("n", orElse: 0),
            id: decoder.decodeInt32ForKey("i", orElse: 0)
        )
        self.deletedAt = decoder.decodeInt32ForKey("d", orElse: 0)
    }

    public func encode(_ encoder: PostboxEncoder) {
        encoder.encodeInt64(self.originalId.peerId.toInt64(), forKey: "p")
        encoder.encodeInt32(self.originalId.namespace, forKey: "n")
        encoder.encodeInt32(self.originalId.id, forKey: "i")
        encoder.encodeInt32(self.deletedAt, forKey: "d")
    }
}

public extension Message {
    var realGramDeletedAttribute: RealGramDeletedMessageAttribute? {
        for attribute in self.attributes {
            if let attribute = attribute as? RealGramDeletedMessageAttribute {
                return attribute
            }
        }
        return nil
    }
}
