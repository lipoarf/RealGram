import Foundation
import SwiftSignalKit
import TelegramCore
import TelegramPresentationData
import LocalizedPeerData
import AccountContext
import RealGramCore

/// The peers behind ids as RealGram's stores keep them; the ones the account does not know are left out.
func realGramPeerMap(context: AccountContext, peerIds: [Int64]) -> Signal<[Int64: EnginePeer], NoError> {
    if peerIds.isEmpty {
        return .single([:])
    }
    return context.engine.data.get(EngineDataMap(peerIds.map { TelegramEngine.EngineData.Item.Peer.Peer(id: EnginePeer.Id($0)) }))
    |> map { peers -> [Int64: EnginePeer] in
        var result: [Int64: EnginePeer] = [:]
        for (id, peer) in peers {
            if let peer {
                result[id.toInt64()] = peer
            }
        }
        return result
    }
}

/// What came to the account's chats in the last hours, for the AI to sum up: one read of the chat list and of what is
/// stored on the phone, instead of a tool call per chat.
enum RealGramAIDigest {
    private static let maxChats = 40
    private static let maxCharacters = 60_000

    static func collect(context: AccountContext, hours: Int) -> Signal<String, NoError> {
        let since = Int32(Date().timeIntervalSince1970) - Int32(hours) * 60 * 60
        return context.engine.messages.realGramRecentChats(limit: 100)
        |> mapToSignal { chats -> Signal<String, NoError> in
            let recent = chats.filter { chat in
                guard let message = chat.lastMessage, message.timestamp >= since, chat.peer.id != context.account.peerId, chat.peer.id.namespace != Namespaces.Peer.SecretChat else {
                    return false
                }
                // Muted groups and channels are muted for a reason; a muted person still waits for an answer.
                if case .user = chat.peer {
                    return true
                }
                return !chat.isMuted
            }
            // People first, then groups, then channels: what does not fit is cut from the end.
            func rank(_ peer: EnginePeer) -> Int {
                switch peer {
                case let .user(user):
                    return user.botInfo == nil ? 0 : 3
                case let .channel(channel):
                    if case .group = channel.info {
                        return 1
                    }
                    return 2
                default:
                    return 1
                }
            }
            let ordered = Array(recent.enumerated().sorted(by: { lhs, rhs in
                let left = rank(lhs.element.peer)
                let right = rank(rhs.element.peer)
                return left != right ? left < right : lhs.offset < rhs.offset
            }).map { $0.element }.prefix(RealGramAIDigest.maxChats))
            if ordered.isEmpty {
                return .single("Nothing new in the last \(hours) hours.")
            }
            return combineLatest(ordered.map { chat -> Signal<[EngineMessage], NoError> in
                return context.engine.messages.realGramRecentMessages(peerId: chat.peer.id, limit: rank(chat.peer) == 0 ? 60 : 30, wait: 1.0)
                |> take(1)
            })
            |> map { histories -> String in
                let presentationData = context.sharedContext.currentPresentationData.with { $0 }
                var blocks: [String] = []
                var waiting: [String] = []
                var total = 0
                var left = 0
                for (chat, history) in zip(ordered, histories) {
                    let title = chat.peer.displayTitle(strings: presentationData.strings, displayOrder: presentationData.nameDisplayOrder)
                    if rank(chat.peer) == 0, let last = history.last, last.flags.contains(.Incoming) {
                        waiting.append("«\(title)» (since \(RealGramAIText.dateTime(last.timestamp)))")
                    }
                    let messages = history.filter { $0.timestamp >= since }
                    if messages.isEmpty {
                        continue
                    }
                    if total > RealGramAIDigest.maxCharacters {
                        left += 1
                        continue
                    }
                    let text = RealGramAIText.transcript(context: context, messages: messages, presentationData: presentationData, maxCharacters: rank(chat.peer) == 0 ? 6000 : 3000)
                    total += text.count
                    blocks.append(text)
                }
                var result = "New messages of the last \(hours) hours, one block a chat.\n"
                result += waiting.isEmpty ? "No one is waiting for the user's answer.\n" : "The last word is theirs, the user has not answered (tell only of those where an answer is called for): \(waiting.joined(separator: ", ")).\n"
                result += blocks.joined(separator: "\n")
                if left > 0 {
                    result += "\n(\(left) more chats with new messages left out)"
                }
                return result
            }
        }
    }

    /// What the "Day's Digest" row asks the assistant.
    static func request(_ presentationData: PresentationData) -> String {
        return RealGramStrings.t(presentationData, "Сделай сводку за последние сутки: сначала кому и на что мне стоит ответить, потом важное из личных чатов, потом коротко из групп и каналов. Без мелочей.", "Sum up the last 24 hours: first whom I should answer and about what, then what matters in private chats, then groups and channels in brief. No trifles.")
    }
}
