import Foundation
import Postbox
import SwiftSignalKit
import RealGramCore

/// RealGram: whether a copy protection that a chat or a message asks for applies on this device. While
/// Settings ▸ RealGram ▸ "Save and forward from protected chats" is on it does not: text can be copied, media saved,
/// and messages forwarded (as copies, `realGramUnprotectForwards`).
public func realGramEffectiveCopyProtection(_ isProtected: Bool) -> Bool {
    return isProtected && !RealGramSettings.shared.values.bypassCopyProtection
}

extension Message {
    /// The protection the server enforces, whatever RealGram's setting: it refuses to forward such a message.
    var realGramIsServerCopyProtected: Bool {
        if self.flags.contains(.CopyProtected) {
            return true
        } else if let group = self.peers[self.id.peerId] as? TelegramGroup, group.flags.contains(.copyProtectionEnabled) {
            return true
        } else if let channel = self.peers[self.id.peerId] as? TelegramChannel, channel.flags.contains(.copyProtectionEnabled) {
            return true
        } else {
            return false
        }
    }
}

/// Forwards of messages the server protects, rewritten as new messages: their text and entities as they are, and a
/// photo or a file downloaded and attached as a new upload. The server refuses to forward these messages, and to
/// send their media by reference. Anything else (and everything while the setting is off) passes through unchanged.
func realGramUnprotectForwards(account: Account, peerId: PeerId, messages: [EnqueueMessage]) -> Signal<[EnqueueMessage], NoError> {
    guard RealGramSettings.shared.values.bypassCopyProtection else {
        return .single(messages)
    }
    let hasForwards = messages.contains(where: { message in
        if case .forward = message {
            return true
        } else {
            return false
        }
    })
    if !hasForwards {
        return .single(messages)
    }
    return account.postbox.transaction { transaction -> [Message?] in
        return messages.map { message -> Message? in
            guard case let .forward(sourceId, _, _, _, _) = message, let source = transaction.getMessage(sourceId), source.realGramIsServerCopyProtected else {
                return nil
            }
            // Only what a copy can carry: text, a photo or a file.
            let hasReuploadableMedia = source.media.contains(where: { $0 is TelegramMediaImage || $0 is TelegramMediaFile })
            if source.text.isEmpty && !hasReuploadableMedia {
                return nil
            }
            return source
        }
    }
    |> mapToSignal { sources -> Signal<[EnqueueMessage], NoError> in
        if sources.allSatisfy({ $0 == nil }) {
            return .single(messages)
        }
        var generatedGroupingKeys: [Int64: Int64] = [:]
        var signals: [Signal<EnqueueMessage, NoError>] = []
        for i in 0 ..< messages.count {
            let message = messages[i]
            guard let source = sources[i], case let .forward(_, threadId, grouping, forwardAttributes, correlationId) = message else {
                signals.append(.single(message))
                continue
            }
            let localGroupingKey = forwardGroupingKey(grouping: grouping, sourceGroupingKey: source.groupingKey, generatedKeys: &generatedGroupingKeys)
            let hidesCaption = forwardAttributes.contains(where: { ($0 as? ForwardOptionsMessageAttribute)?.hideCaptions == true }) && source.media.contains(where: { $0 is TelegramMediaImage || $0 is TelegramMediaFile })
            let sourceAttributes = source.attributes.filter { attribute in
                return attribute is TextEntitiesMessageAttribute || attribute is MediaSpoilerMessageAttribute || attribute is InvertMediaMessageAttribute
            }
            let attributes = forwardCopyRequestedAttributes(sourceAttributes: sourceAttributes, forwardAttributes: forwardAttributes, hidesCaption: hidesCaption)
            let text = hidesCaption ? "" : source.text
            let replyToMessageId = threadId.flatMap { EngineMessageReplySubject(messageId: MessageId(peerId: peerId, namespace: Namespaces.Message.Cloud, id: Int32(clamping: $0)), quote: nil, innerSubject: nil) }
            signals.append(realGramReuploadableMedia(account: account, message: source)
            |> map { media -> EnqueueMessage in
                return .message(text: text, attributes: attributes, inlineStickers: [:], mediaReference: media.flatMap { AnyMediaReference.standalone(media: $0) }, threadId: threadId, replyToMessageId: replyToMessageId, replyToStoryId: nil, localGroupingKey: localGroupingKey, correlationId: correlationId, bubbleUpEmojiOrStickersets: [])
            })
        }
        return combineLatest(signals)
    }
}

/// The message's photo or file as a new local upload, once its data is downloaded; nil without either.
private func realGramReuploadableMedia(account: Account, message: Message) -> Signal<Media?, NoError> {
    for media in message.media {
        if let image = media as? TelegramMediaImage, let representation = largestImageRepresentation(image.representations) {
            return realGramLocalCopy(account: account, message: message, media: image, resource: representation.resource)
            |> map { resource -> Media? in
                guard let resource else {
                    return nil
                }
                let copiedRepresentation = TelegramMediaImageRepresentation(dimensions: representation.dimensions, resource: resource, progressiveSizes: [], immediateThumbnailData: nil, hasVideo: false, isPersonal: false)
                return TelegramMediaImage(imageId: MediaId(namespace: Namespaces.Media.LocalImage, id: Int64.random(in: Int64.min ... Int64.max)), representations: [copiedRepresentation], immediateThumbnailData: image.immediateThumbnailData, reference: nil, partialReference: nil, flags: [])
            }
        } else if let file = media as? TelegramMediaFile {
            return realGramLocalCopy(account: account, message: message, media: file, resource: file.resource)
            |> map { resource -> Media? in
                guard let resource else {
                    return nil
                }
                return TelegramMediaFile(fileId: MediaId(namespace: Namespaces.Media.LocalFile, id: Int64.random(in: Int64.min ... Int64.max)), partialReference: nil, resource: resource, previewRepresentations: [], videoThumbnails: [], immediateThumbnailData: file.immediateThumbnailData, mimeType: file.mimeType, size: file.size, attributes: file.attributes, alternativeRepresentations: [])
            }
        }
    }
    return .single(nil)
}

/// Downloads `resource` (if it is not yet) and copies its data into a new local resource; nil if that fails.
private func realGramLocalCopy(account: Account, message: Message, media: Media, resource: MediaResource) -> Signal<LocalFileMediaResource?, NoError> {
    let mediaBox = account.postbox.mediaBox
    let reference = MediaResourceReference.media(media: .message(message: MessageReference(message), media: media), resource: resource)
    let fetch = fetchedMediaResource(mediaBox: mediaBox, userLocation: .peer(message.id.peerId), userContentType: .other, reference: reference)
    |> `catch` { _ -> Signal<FetchResourceSourceType, NoError> in
        return .complete()
    }
    let completeData = mediaBox.resourceData(resource)
    |> filter { data in
        return data.complete
    }
    |> take(1)

    return Signal { subscriber in
        let fetchDisposable = fetch.start()
        let dataDisposable = completeData.start(next: { data in
            let copy = LocalFileMediaResource(fileId: Int64.random(in: Int64.min ... Int64.max), size: data.size)
            // `read()`: the cache may keep the file encrypted.
            if let contents = data.read() {
                mediaBox.storeResourceData(copy.id, data: contents, synchronous: true)
                subscriber.putNext(copy)
            } else {
                subscriber.putNext(nil)
            }
            subscriber.putCompletion()
        })
        return ActionDisposable {
            fetchDisposable.dispose()
            dataDisposable.dispose()
        }
    }
}
