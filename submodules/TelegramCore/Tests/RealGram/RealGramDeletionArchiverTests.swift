import Foundation
import XCTest
import Postbox
import SwiftSignalKit
import RealGramCore
@testable import TelegramCore

/// RealGram keeps a deleted incoming message as a local copy in the same chat, before Telegram deletes it.
final class RealGramDeletionArchiverTests: XCTestCase {
    private let peerId = PeerId(namespace: Namespaces.Peer.CloudUser, id: PeerId.Id._internalFromInt64Value(2001))
    private var postbox: Postbox!
    private var directory: URL!

    override func setUpWithError() throws {
        initializeAccountManagement()
        directory = FileManager.default.temporaryDirectory.appendingPathComponent("realgram-archiver-tests-" + UUID().uuidString)
        let encryption = ValueBoxEncryptionParameters(forceEncryptionIfNoSet: false, key: try XCTUnwrap(.init(data: Data(count: 32))), salt: try XCTUnwrap(.init(data: Data(count: 16))))
        let opened = try value(openPostbox(basePath: directory.path, seedConfiguration: telegramPostboxSeedConfiguration, encryptionParameters: encryption, timestampForAbsoluteTimeBasedOperations: Int32(Date().timeIntervalSince1970), isMainProcess: true, isTemporary: false, isReadOnly: false, useCopy: false, useCaches: true, removeDatabaseOnError: false)
            |> filter { result in
                if case .upgrading = result { return false }
                return true
            })
        guard case let .postbox(postbox) = opened else {
            throw NSError(domain: "RealGramDeletionArchiverTests", code: 1)
        }
        self.postbox = postbox
    }

    override func tearDownWithError() throws {
        if let postbox = postbox {
            let _ = try value(postbox.transaction { _ in })
            postbox.mediaBox.dataQueue.sync {}
        }
        postbox = nil
        Postbox.sharedQueue.sync {}
        if let directory = directory {
            try? FileManager.default.removeItem(at: directory)
        }
    }

    private func value<T>(_ signal: Signal<T, NoError>, file: StaticString = #filePath, line: UInt = #line) throws -> T {
        let completed = expectation(description: "signal completed")
        let result = Atomic<T?>(value: nil)
        let disposable = (signal |> take(1)).start(next: { value in
            let _ = result.swap(value)
        }, completed: { completed.fulfill() })
        defer { disposable.dispose() }
        wait(for: [completed], timeout: 15)
        return try XCTUnwrap(result.with { $0 }, file: file, line: line)
    }

    private func storeMessage(id: Int32, incoming: Bool, text: String, media: [Media] = []) -> StoreMessage {
        return StoreMessage(id: MessageId(peerId: self.peerId, namespace: Namespaces.Message.Cloud, id: id), customStableId: nil, globallyUniqueId: nil, groupingKey: nil, threadId: nil, timestamp: 1000 + id, flags: incoming ? [.Incoming] : [], tags: [], globalTags: [], localTags: [], forwardInfo: nil, authorId: incoming ? self.peerId : nil, text: text, attributes: [], media: media)
    }

    private func archive(_ messages: [StoreMessage], ids: [MessageId], settings: RealGramSettingsValues = .defaults) throws -> (RealGramDeletionArchiveResult, [Message]) {
        return try value(self.postbox.transaction { transaction -> (RealGramDeletionArchiveResult, [Message]) in
            let _ = transaction.addMessages(messages, location: .Random)
            let result = RealGramDeletionArchiver.archive(transaction: transaction, ids: ids, now: 5000, settings: settings)
            let copies = result.localIds.compactMap { transaction.getMessage($0) }
            return (result, copies)
        })
    }

    func testIncomingDeletedMessageIsArchived() throws {
        let original = MessageId(peerId: self.peerId, namespace: Namespaces.Message.Cloud, id: 10)
        let (result, copies) = try archive([storeMessage(id: 10, incoming: true, text: "hello")], ids: [original])
        XCTAssertEqual(result.archivedPeerIds, [self.peerId])
        XCTAssertEqual(copies.count, 1)
        let copy = try XCTUnwrap(copies.first)
        XCTAssertEqual(copy.id.peerId, self.peerId)
        XCTAssertEqual(copy.id.namespace, Namespaces.Message.Local)
        XCTAssertEqual(copy.text, "hello")
        XCTAssertEqual(copy.timestamp, 1010)
        XCTAssertTrue(copy.flags.contains(.Incoming))
        XCTAssertEqual(copy.realGramDeletedAttribute?.originalId, original)
        XCTAssertEqual(copy.realGramDeletedAttribute?.deletedAt, 5000)
    }

    func testOutgoingIsNotArchived() throws {
        let (result, copies) = try archive([storeMessage(id: 11, incoming: false, text: "mine")], ids: [MessageId(peerId: self.peerId, namespace: Namespaces.Message.Cloud, id: 11)])
        XCTAssertTrue(result.archivedPeerIds.isEmpty)
        XCTAssertTrue(copies.isEmpty)
    }

    func testServiceIsNotArchived() throws {
        let service = TelegramMediaAction(action: .historyScreenshot)
        let (result, _) = try archive([storeMessage(id: 12, incoming: true, text: "", media: [service])], ids: [MessageId(peerId: self.peerId, namespace: Namespaces.Message.Cloud, id: 12)])
        XCTAssertTrue(result.archivedPeerIds.isEmpty)
        XCTAssertTrue(result.localIds.isEmpty)
    }

    func testArchiverIgnoresUnknownIds() throws {
        let (result, _) = try archive([], ids: [MessageId(peerId: self.peerId, namespace: Namespaces.Message.Cloud, id: 99)])
        XCTAssertTrue(result.archivedPeerIds.isEmpty)
        XCTAssertTrue(result.localIds.isEmpty)
    }

    func testLocalCopyIsNotArchivedAgain() throws {
        let original = MessageId(peerId: self.peerId, namespace: Namespaces.Message.Cloud, id: 13)
        let (first, _) = try archive([storeMessage(id: 13, incoming: true, text: "once")], ids: [original])
        let localId = try XCTUnwrap(first.localIds.first)
        let (second, _) = try archive([], ids: [localId])
        XCTAssertTrue(second.archivedPeerIds.isEmpty)
        XCTAssertTrue(second.localIds.isEmpty)
    }

    func testDisabledSettingArchivesNothing() throws {
        var settings = RealGramSettingsValues.defaults
        settings.saveDeletedMessages = false
        let (result, copies) = try archive([storeMessage(id: 14, incoming: true, text: "gone")], ids: [MessageId(peerId: self.peerId, namespace: Namespaces.Message.Cloud, id: 14)], settings: settings)
        XCTAssertTrue(result.archivedPeerIds.isEmpty)
        XCTAssertTrue(copies.isEmpty)
    }

    func testCopiesDoNotCountAsUnread() throws {
        let original = MessageId(peerId: self.peerId, namespace: Namespaces.Message.Cloud, id: 16)
        let localUnread = try value(self.postbox.transaction { transaction -> Int32 in
            let _ = transaction.addMessages([self.storeMessage(id: 16, incoming: true, text: "unread?")], location: .Random)
            let _ = RealGramDeletionArchiver.archive(transaction: transaction, ids: [original], now: 5000, settings: .defaults)
            return transaction.getPeerReadStates(self.peerId)?.first(where: { $0.0 == Namespaces.Message.Local })?.1.count ?? 0
        })
        XCTAssertEqual(localUnread, 0)
    }

    func testCopyIsNotPinned() throws {
        let original = MessageId(peerId: self.peerId, namespace: Namespaces.Message.Cloud, id: 17)
        let pinned = StoreMessage(id: original, customStableId: nil, globallyUniqueId: nil, groupingKey: nil, threadId: nil, timestamp: 1017, flags: [.Incoming], tags: [.pinned], globalTags: [], localTags: [], forwardInfo: nil, authorId: self.peerId, text: "pinned", attributes: [], media: [])
        let (_, copies) = try archive([pinned], ids: [original])
        let copy = try XCTUnwrap(copies.first)
        XCTAssertFalse(copy.tags.contains(.pinned))
    }

    func testExpiredAutoremoveMessageIsNotArchived() throws {
        let original = MessageId(peerId: self.peerId, namespace: Namespaces.Message.Cloud, id: 18)
        let expiring = StoreMessage(id: original, customStableId: nil, globallyUniqueId: nil, groupingKey: nil, threadId: nil, timestamp: 1018, flags: [.Incoming], tags: [], globalTags: [], localTags: [], forwardInfo: nil, authorId: self.peerId, text: "self-destructs", attributes: [AutoremoveTimeoutMessageAttribute(timeout: 60, countdownBeginTime: 4000)], media: [])
        let (result, copies) = try archive([expiring], ids: [original])
        XCTAssertTrue(result.archivedPeerIds.isEmpty)
        XCTAssertTrue(copies.isEmpty)
    }

    func testDeletionFoundByHistoryCheckIsArchived() throws {
        let original = MessageId(peerId: self.peerId, namespace: Namespaces.Message.Cloud, id: 19)
        let copyText = try value(self.postbox.transaction { transaction -> String? in
            let _ = transaction.addMessages([self.storeMessage(id: 19, incoming: true, text: "gone while offline")], location: .Random)
            deleteStoredMessagesAsReceivedDeletion(transaction: transaction, mediaBox: self.postbox.mediaBox, accountPeerId: PeerId(namespace: Namespaces.Peer.CloudUser, id: PeerId.Id._internalFromInt64Value(1)), ids: [original])
            guard let index = transaction.getTopPeerMessageIndex(peerId: self.peerId, namespace: Namespaces.Message.Local) else {
                return nil
            }
            return transaction.getMessage(index.id)?.text
        })
        XCTAssertEqual(copyText, "gone while offline")
    }

    func testAttributeRoundTripsThroughCoding() {
        let original = MessageId(peerId: self.peerId, namespace: Namespaces.Message.Cloud, id: 15)
        let encoder = PostboxEncoder()
        RealGramDeletedMessageAttribute(originalId: original, deletedAt: 77).encode(encoder)
        let decoded = RealGramDeletedMessageAttribute(decoder: PostboxDecoder(buffer: encoder.makeReadBufferAndReset()))
        XCTAssertEqual(decoded.originalId, original)
        XCTAssertEqual(decoded.deletedAt, 77)
    }
}
