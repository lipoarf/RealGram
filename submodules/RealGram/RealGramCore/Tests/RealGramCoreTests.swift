import Foundation
import XCTest
@testable import RealGramCore

private func freshDefaults(_ name: String = #function) -> UserDefaults {
    let suiteName = "realgram.tests.\(name).\(UUID().uuidString)"
    let defaults = UserDefaults(suiteName: suiteName)!
    defaults.removePersistentDomain(forName: suiteName)
    return defaults
}

private func temporaryPath() -> String {
    return NSTemporaryDirectory() + "realgram-edits-\(UUID().uuidString).sqlite"
}

final class RealGramSettingsTests: XCTestCase {
    func testDefaults() {
        let settings = RealGramSettings(defaults: freshDefaults())
        XCTAssertEqual(settings.values, .defaults)
        let d = RealGramSettingsValues.defaults
        XCTAssertTrue(d.saveDeletedMessages)
        XCTAssertTrue(d.saveDeletedMedia)
        XCTAssertTrue(d.saveEditHistory)
        XCTAssertTrue(d.sendDeletionNotice)
        XCTAssertFalse(d.sendDeletionNoticeInGroups)
        XCTAssertFalse(d.ghostEnabled)
        XCTAssertFalse(d.ghostNoReadReceipts)
        XCTAssertFalse(d.ghostNoOnline)
        XCTAssertFalse(d.ghostNoTyping)
        XCTAssertFalse(d.ghostNoStoryViews)
        XCTAssertFalse(d.isGhostActive)
        XCTAssertTrue(d.bypassCopyProtection)
        XCTAssertTrue(d.backgroundNotifications)
        XCTAssertTrue(d.keepSelfDestructingMedia)
        XCTAssertTrue(d.hideSponsoredMessages)
        XCTAssertTrue(d.unlimitedPins)
        XCTAssertTrue(d.profileV2Style)
        XCTAssertTrue(d.settingsV2Style)
    }

    func testLocalPinsPerAccount() {
        let pins = RealGramLocalPins(defaults: freshDefaults())
        pins.add(accountPeerId: 1, groupId: 0, peerId: 10)
        pins.add(accountPeerId: 1, groupId: 0, peerId: 11)
        pins.add(accountPeerId: 2, groupId: 0, peerId: 20)
        XCTAssertEqual(pins.peerIds(accountPeerId: 1, groupId: 0), [10, 11])
        XCTAssertEqual(pins.peerIds(accountPeerId: 2, groupId: 0), [20])
        pins.remove(accountPeerId: 1, groupId: 0, peerId: 10)
        XCTAssertEqual(pins.peerIds(accountPeerId: 1, groupId: 0), [11])
        XCTAssertEqual(pins.peerIds(accountPeerId: 1, groupId: 1), [])
    }

    func testAIConfigDefaultsAndAutoReply() {
        let settings = RealGramAISettings(defaults: freshDefaults())
        XCTAssertEqual(settings.config.endpoint, RealGramAIConfig.defaultEndpoint)
        XCTAssertEqual(settings.config.model, RealGramAIConfig.defaultModel)
        XCTAssertFalse(settings.isAutoReplyEnabled(accountPeerId: 1, peerId: 5))
        settings.setAutoReply(accountPeerId: 1, peerId: 5, enabled: true)
        XCTAssertTrue(settings.isAutoReplyEnabled(accountPeerId: 1, peerId: 5))
        XCTAssertFalse(settings.isAutoReplyEnabled(accountPeerId: 2, peerId: 5))
        settings.setAutoReply(accountPeerId: 1, peerId: 5, enabled: false)
        XCTAssertFalse(settings.isAutoReplyEnabled(accountPeerId: 1, peerId: 5))
    }

    func testUpdatePersists() {
        let defaults = freshDefaults()
        let settings = RealGramSettings(defaults: defaults)
        settings.update { $0.ghostEnabled = true }
        XCTAssertTrue(settings.values.ghostNoOnline)
        XCTAssertTrue(settings.values.isGhostActive)
        XCTAssertTrue(RealGramSettings(defaults: defaults).values.ghostNoOnline)
    }

    func testOneSwitchTurnsEveryPartOff() {
        let settings = RealGramSettings(defaults: freshDefaults())
        settings.update {
            $0.ghostEnabled = true
            $0.ghostHidesTyping = false
        }
        XCTAssertTrue(settings.values.ghostNoReadReceipts)
        XCTAssertFalse(settings.values.ghostNoTyping)
        settings.update { $0.ghostEnabled = false }
        XCTAssertFalse(settings.values.ghostNoReadReceipts)
        XCTAssertFalse(settings.values.ghostNoOnline)
        XCTAssertFalse(settings.values.ghostNoStoryViews)
        XCTAssertFalse(settings.values.isGhostActive)
    }

    func testLegacySwitchesCarryOver() {
        let defaults = freshDefaults()
        defaults.set(true, forKey: "realgram.ghostNoOnline")
        let values = RealGramSettings(defaults: defaults).values
        XCTAssertTrue(values.ghostEnabled)
        XCTAssertTrue(values.ghostNoOnline)
        XCTAssertFalse(values.ghostNoReadReceipts)
        XCTAssertFalse(values.ghostNoTyping)
    }

    func testObserveDeliversCurrentAndUpdates() {
        let settings = RealGramSettings(defaults: freshDefaults())
        var received: [Bool] = []
        let disposable = settings.observe { received.append($0.ghostNoTyping) }
        settings.update { $0.ghostEnabled = true }
        disposable.dispose()
        settings.update { $0.ghostEnabled = false }
        XCTAssertEqual(received, [false, true])
    }
}

final class RealGramTextsTests: XCTestCase {
    func testExactTexts() {
        XCTAssertEqual(RealGramTexts.deletionNotice, "Удалённое сообщение сохранено через систему RealGram · разработал Masezev")
        XCTAssertEqual(RealGramTexts.credit, "RealGram · разработал Masezev")
    }

    func testDeletedLabel() {
        XCTAssertEqual(RealGramTexts.deletedLabel(languageCode: "ru"), "удалено")
        XCTAssertEqual(RealGramTexts.deletedLabel(languageCode: "ru-RU"), "удалено")
        XCTAssertEqual(RealGramTexts.deletedLabel(languageCode: "en"), "deleted")
        XCTAssertEqual(RealGramTexts.deletedLabel(languageCode: "de"), "deleted")
    }
}

final class RealGramArchivePolicyTests: XCTestCase {
    func testShouldArchive() {
        XCTAssertTrue(RealGramArchivePolicy.shouldArchive(isIncoming: true, namespace: 0, isService: false, isSecretChat: false))
        XCTAssertFalse(RealGramArchivePolicy.shouldArchive(isIncoming: false, namespace: 0, isService: false, isSecretChat: false))
        XCTAssertFalse(RealGramArchivePolicy.shouldArchive(isIncoming: true, namespace: 1, isService: false, isSecretChat: false))
        XCTAssertFalse(RealGramArchivePolicy.shouldArchive(isIncoming: true, namespace: 0, isService: true, isSecretChat: false))
        XCTAssertFalse(RealGramArchivePolicy.shouldArchive(isIncoming: true, namespace: 0, isService: false, isSecretChat: true))
    }

    func testShouldNotify() {
        var s = RealGramSettingsValues.defaults
        XCTAssertTrue(RealGramArchivePolicy.shouldNotify(kind: .privateChat, canWrite: true, settings: s))
        XCTAssertFalse(RealGramArchivePolicy.shouldNotify(kind: .group, canWrite: true, settings: s))
        XCTAssertFalse(RealGramArchivePolicy.shouldNotify(kind: .channel, canWrite: true, settings: s))
        XCTAssertFalse(RealGramArchivePolicy.shouldNotify(kind: .privateChat, canWrite: false, settings: s))
        s.sendDeletionNoticeInGroups = true
        XCTAssertTrue(RealGramArchivePolicy.shouldNotify(kind: .group, canWrite: true, settings: s))
        XCTAssertFalse(RealGramArchivePolicy.shouldNotify(kind: .channel, canWrite: true, settings: s))
        s.sendDeletionNotice = false
        XCTAssertFalse(RealGramArchivePolicy.shouldNotify(kind: .privateChat, canWrite: true, settings: s))
        XCTAssertTrue(RealGramArchivePolicy.shouldNotify(kind: .group, canWrite: true, settings: s))
    }
}

final class RealGramNoticeThrottleTests: XCTestCase {
    func testThrottleBatches() {
        let throttle = RealGramNoticeThrottle()
        var results: [Double?] = []
        for i in 0 ..< 100 {
            results.append(throttle.register(peerKey: 1, now: Double(i) * 0.029))
        }
        XCTAssertEqual(results[0], 3.0)
        XCTAssertTrue(results.dropFirst().allSatisfy { $0 == nil })
    }

    func testThrottleMinInterval() {
        let throttle = RealGramNoticeThrottle()
        XCTAssertEqual(throttle.register(peerKey: 1, now: 0), 3.0)
        throttle.markSent(peerKey: 1, at: 3)
        // Within 30 s of the last notice a deletion is kept silently: no notice now, none later.
        XCTAssertNil(throttle.register(peerKey: 1, now: 10))
        XCTAssertNil(throttle.register(peerKey: 1, now: 32.9))
        XCTAssertEqual(throttle.register(peerKey: 2, now: 10), 13.0)
        XCTAssertEqual(throttle.register(peerKey: 1, now: 40), 43.0)
    }
}

final class RealGramPendingNoticesTests: XCTestCase {
    func testPendingNoticesSurviveReloadAndDrainOnce() {
        let defaults = freshDefaults()
        let pending = RealGramPendingNotices(defaults: defaults)
        pending.add(peerKey: 5)
        pending.add(peerKey: 5)
        pending.add(peerKey: 7)
        let reloaded = RealGramPendingNotices(defaults: defaults)
        XCTAssertEqual(Set(reloaded.drain()), Set([5, 7]))
        XCTAssertEqual(reloaded.drain(), [])
        XCTAssertEqual(pending.drain(), [])
    }

    func testPendingNoticesAreScopedPerAccount() {
        let defaults = freshDefaults()
        RealGramPendingNotices.forAccount(accountPeerKey: 1, defaults: defaults).add(peerKey: 5)
        RealGramPendingNotices.forAccount(accountPeerKey: 2, defaults: defaults).add(peerKey: 6)
        XCTAssertEqual(RealGramPendingNotices.forAccount(accountPeerKey: 1, defaults: defaults).drain(), [5])
        XCTAssertEqual(RealGramPendingNotices.forAccount(accountPeerKey: 2, defaults: defaults).drain(), [6])
    }
}

final class RealGramEditHistoryStoreTests: XCTestCase {
    func testSameTextIsNotRecorded() throws {
        let store = try RealGramEditHistoryStore(path: temporaryPath())
        store.record(peerKey: 1, namespace: 0, messageId: 10, date: 1, text: "a")
        store.record(peerKey: 1, namespace: 0, messageId: 10, date: 2, text: "a")
        store.record(peerKey: 1, namespace: 0, messageId: 10, date: 3, text: "b")
        XCTAssertEqual(store.versions(peerKey: 1, namespace: 0, messageId: 10).map(\.text), ["a", "b"])
    }

    func testVersionsOrdered() throws {
        let store = try RealGramEditHistoryStore(path: temporaryPath())
        store.record(peerKey: 1, namespace: 0, messageId: 10, date: 5, text: "later")
        store.record(peerKey: 1, namespace: 0, messageId: 10, date: 3, text: "earlier")
        XCTAssertEqual(store.versions(peerKey: 1, namespace: 0, messageId: 10), [
            RealGramEditVersion(date: 3, text: "earlier"),
            RealGramEditVersion(date: 5, text: "later")
        ])
    }

    func testVersionsAreKeyedByMessage() throws {
        let path = temporaryPath()
        let store = try RealGramEditHistoryStore(path: path)
        store.record(peerKey: 1, namespace: 0, messageId: 10, date: 1, text: "x")
        store.record(peerKey: 2, namespace: 0, messageId: 10, date: 1, text: "y")
        XCTAssertEqual(store.versions(peerKey: 1, namespace: 0, messageId: 10).map(\.text), ["x"])
        XCTAssertEqual(store.versions(peerKey: 1, namespace: 0, messageId: 11), [])
        XCTAssertEqual(try RealGramEditHistoryStore(path: path).versions(peerKey: 2, namespace: 0, messageId: 10).map(\.text), ["y"])
    }

    func testVersionsAreCappedKeepingTheNewest() throws {
        let store = try RealGramEditHistoryStore(path: temporaryPath())
        for i in 0 ..< RealGramEditHistoryStore.maxVersionsPerMessage + 10 {
            store.record(peerKey: 1, namespace: 0, messageId: 10, date: Int32(i), text: "v\(i)")
        }
        let versions = store.versions(peerKey: 1, namespace: 0, messageId: 10)
        XCTAssertEqual(versions.count, RealGramEditHistoryStore.maxVersionsPerMessage)
        XCTAssertEqual(versions.first?.text, "v10")
        XCTAssertEqual(versions.last?.text, "v\(RealGramEditHistoryStore.maxVersionsPerMessage + 9)")
    }

    func testHasVersions() throws {
        let store = try RealGramEditHistoryStore(path: temporaryPath())
        XCTAssertFalse(store.hasVersions(peerKey: 1, namespace: 0, messageId: 10))
        store.record(peerKey: 1, namespace: 0, messageId: 10, date: 1, text: "x")
        XCTAssertTrue(store.hasVersions(peerKey: 1, namespace: 0, messageId: 10))
        XCTAssertFalse(store.hasVersions(peerKey: 1, namespace: 0, messageId: 11))
    }
}

final class RealGramUpdatesTests: XCTestCase {
    func testEveryBuildHasItsVersion() {
        XCTAssertFalse(RealGramRelease.embedded.isEmpty)
        XCTAssertEqual(RealGramRelease.embedded.map { $0.number }, RealGramRelease.embedded.map { $0.number }.sorted(by: >))
    }

    func testPuttingOffAVersion() {
        let updates = RealGramUpdates(defaults: UserDefaults(suiteName: "realgram.tests.postpone.\(UUID().uuidString)")!)
        let now = Date(timeIntervalSince1970: 1_797_600_000)
        XCTAssertFalse(updates.isPostponed(number: 9, for: 86400.0, now: now))
        updates.postpone(number: 9, at: now)
        XCTAssertTrue(updates.isPostponed(number: 9, for: 86400.0, now: now.addingTimeInterval(3600.0)))
        XCTAssertFalse(updates.isPostponed(number: 9, for: 86400.0, now: now.addingTimeInterval(86401.0)))
        XCTAssertFalse(updates.isPostponed(number: 10, for: 86400.0, now: now.addingTimeInterval(3600.0)))
    }

    func testPackageComesOnlyFromTheUpdatesRepository() {
        func url(_ string: String) -> URL? {
            return RealGramUpdateManifest(releases: [], package: RealGramUpdateManifest.Package(number: 99, url: string, size: 1), aiRules: nil).packageURL
        }
        XCTAssertNotNil(url("https://github.com/lipoarf/RealGram-updates/releases/download/v9/RealGram-9.ipa"))
        XCTAssertNil(url("http://github.com/lipoarf/RealGram-updates/releases/download/v9/RealGram-9.ipa"))
        XCTAssertNil(url("https://example.com/lipoarf/RealGram-updates/releases/download/v9/RealGram-9.ipa"))
        XCTAssertNil(url("https://github.com/someone/else/releases/download/v9/RealGram-9.ipa"))
    }
}

final class RealGramAutopilotTests: XCTestCase {
    func testSlotsAreSpreadAndInTheFuture() {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(secondsFromGMT: 5 * 3600)!
        let now = Date(timeIntervalSince1970: 1_797_600_000)
        for frequency in RealGramAutopilotConfig.frequencies {
            var config = RealGramAutopilotConfig()
            config.postsPerWeek = frequency
            let slots = config.slots(count: min(7, frequency), now: now, calendar: calendar)
            XCTAssertEqual(slots.count, min(7, frequency))
            XCTAssertEqual(slots, slots.sorted())
            XCTAssertEqual(Set(slots).count, slots.count)
            XCTAssertTrue(slots.allSatisfy { $0 > now.addingTimeInterval(3599.0) })
        }
    }

    func testParseLeavesOutWhatTelegramRefuses() {
        let posts = RealGramAutopilotConfig.parse("<think>x</think>{\"posts\": [{\"title\": \"A\", \"text\": \"b\", \"options\": []}, {\"title\": \"\", \"text\": \"q?\", \"options\": [\"one\"]}, {\"title\": \"\", \"text\": \"q?\", \"options\": [\"one\", \"two\"]}]}")
        XCTAssertEqual(posts.count, 2)
        XCTAssertEqual(posts.last?.options, ["one", "two"])
        XCTAssertTrue(RealGramAutopilotConfig.parse("sorry").isEmpty)
    }
}

final class RealGramMemoryTests: XCTestCase {
    func testAutomaticNotesGoFirstAndNeverReplaceTheUsers() {
        let memory = RealGramAIMemory(defaults: freshDefaults())
        memory.add(accountPeerId: 1, peerId: 2, text: "Кот Барсик")
        memory.add(accountPeerId: 1, peerId: 2, text: "кот барсик.", isAutomatic: true)
        XCTAssertEqual(memory.notes(accountPeerId: 1, peerId: 2).map { $0.text }, ["Кот Барсик"])
        for index in 0 ..< RealGramAIMemory.maxNotes + 5 {
            memory.add(accountPeerId: 1, peerId: 2, text: "fact \(index)", isAutomatic: true)
        }
        let notes = memory.notes(accountPeerId: 1, peerId: 2)
        XCTAssertEqual(notes.count, RealGramAIMemory.maxNotes)
        XCTAssertEqual(notes.first?.text, "Кот Барсик")
        XCTAssertEqual(memory.peerIds(accountPeerId: 1), [2])
    }

    func testPromptNotesKeepTheirNumbers() {
        let memory = RealGramAIMemory(defaults: freshDefaults())
        for index in 1 ... 40 {
            memory.add(accountPeerId: 1, peerId: nil, text: "\(index) " + String(repeating: "a", count: 300), isAutomatic: true)
        }
        let (notes, omitted) = memory.promptNotes(accountPeerId: 1, peerId: nil)
        XCTAssertEqual(notes.count + omitted, 40)
        XCTAssertGreaterThan(omitted, 0)
        XCTAssertEqual(notes.last?.number, 40)
        XCTAssertTrue(notes.allSatisfy { $0.note.text.hasPrefix("\($0.number) ") })
    }

    func testBackupLeavesTheKeyOut() throws {
        let source = freshDefaults("source")
        source.set("secret", forKey: "realgram.ai.apiKey")
        source.set("short", forKey: "realgram.ai.persona")
        let data = try XCTUnwrap(RealGramBackup.make(defaults: source))
        XCTAssertFalse(String(decoding: data, as: UTF8.self).contains("secret"))
        let target = freshDefaults("target")
        target.set("mine", forKey: "realgram.ai.apiKey")
        XCTAssertTrue(RealGramBackup.restore(data, defaults: target))
        XCTAssertEqual(target.string(forKey: "realgram.ai.persona"), "short")
        XCTAssertEqual(target.string(forKey: "realgram.ai.apiKey"), "mine")
        XCTAssertFalse(RealGramBackup.restore(Data("no".utf8), defaults: target))
    }

    func testGuestCommands() {
        XCTAssertEqual(RealGramGuestAI.command("/ии реши 2+2"), .ask("реши 2+2"))
        XCTAssertEqual(RealGramGuestAI.command("ИИ, помоги"), .ask("помоги"))
        XCTAssertEqual(RealGramGuestAI.command("/ai"), .ask(""))
        XCTAssertEqual(RealGramGuestAI.command("/ии стоп"), .stop)
        XCTAssertEqual(RealGramGuestAI.command("/стоп"), .stop)
        XCTAssertNil(RealGramGuestAI.command("ии это круто"))
        XCTAssertNil(RealGramGuestAI.command("/aim"))
        XCTAssertNil(RealGramGuestAI.command("ИИ-помощник\nОтвет"))
    }

    func testWatchdogMatchesWordBeginnings() {
        XCTAssertTrue(RealGramWatchdogStore.matches("Билеты в продаже!", stems: ["билет"]))
        XCTAssertFalse(RealGramWatchdogStore.matches("перебилетил", stems: ["билет"]))
        XCTAssertTrue(RealGramWatchdogStore.matches("Ёлка куплена", stems: ["елк"]))
        XCTAssertFalse(RealGramWatchdogStore.matches("что угодно", stems: []))
        XCTAssertEqual(RealGramWatchdogStore.fallbackStems("сообщи, если появятся билеты"), ["билет"])
    }

    func testRecapCounts() {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(secondsFromGMT: 0)!
        var tally = RealGramRecapTally(year: 2026)
        // 5 January 2026, a Monday, 10:00.
        let start: Int32 = 1767607200
        var messages: [RealGramRecap.Message] = []
        for index in 0 ..< 12 {
            messages.append(RealGramRecap.Message(timestamp: start + Int32(index * 60), isOwn: index % 2 == 0, text: "картошка 😂"))
        }
        messages.append(RealGramRecap.Message(timestamp: start + 86400, isOwn: true, text: "привет", isAutomatic: true))
        messages.append(RealGramRecap.Message(timestamp: start + 86400 * 2, isOwn: true, kind: .voice, duration: 30, text: ""))
        messages.append(RealGramRecap.Message(timestamp: start + 86400 * 2 + 60, isOwn: false, kind: .call, duration: 600, text: ""))
        tally.add(peerId: 1, title: "А", messages: messages, calendar: calendar)
        tally.add(peerId: 2, title: "Б", messages: [], calendar: calendar)
        // Kept on disk between chats.
        guard let data = try? JSONEncoder().encode(tally), let restored = try? JSONDecoder().decode(RealGramRecapTally.self, from: data) else {
            return XCTFail("The tally does not survive being saved")
        }
        XCTAssertEqual(restored.counted, [1, 2])
        let recap = restored.finished(at: 5, calendar: calendar)
        XCTAssertEqual(recap.total, 15)
        XCTAssertEqual(recap.sent, 8)
        XCTAssertEqual(recap.startedByUser, 2)
        XCTAssertEqual(recap.longest?.count, 12)
        XCTAssertEqual(recap.hours[10], 7)
        XCTAssertEqual(recap.weekdays, [12, 1, 2, 0, 0, 0, 0])
        XCTAssertEqual(recap.busiestMonth, 0)
        XCTAssertEqual(recap.streak?.days, 3)
        XCTAssertEqual(recap.activeDays, 3)
        XCTAssertEqual(recap.busiestDay?.count, 12)
        XCTAssertEqual(recap.busiestDay?.timestamp, start + 2 * 3600)
        XCTAssertEqual(recap.automatic, 1)
        XCTAssertEqual(recap.voiceSeconds, 30)
        XCTAssertEqual(recap.callSeconds, 600)
        XCTAssertEqual(recap.words.first?.text, "картошка")
        XCTAssertEqual(recap.emoji.first?.count, 6)
    }

    func testManners() {
        let manners = RealGramManners(defaults: freshDefaults())
        XCTAssertEqual(manners.prompt(accountPeerId: 1, peerId: 5), "")
        manners.save(accountPeerId: 1, group: RealGramManners.Group(id: 1, name: "Работа", manner: "на вы", mood: .calm))
        manners.save(accountPeerId: 1, group: RealGramManners.Group(id: 2, name: "Друзья", manner: "на ты"))
        manners.setGroup(accountPeerId: 1, peerId: 5, groupId: 2)
        manners.setGroup(accountPeerId: 1, peerId: 5, groupId: 1)
        XCTAssertEqual(manners.groups(accountPeerId: 1).map { $0.peerIds }, [[5], []])
        XCTAssertEqual(manners.effectiveMood(accountPeerId: 1, peerId: 5), .calm)
        XCTAssertTrue(manners.prompt(accountPeerId: 1, peerId: 5).contains("на вы"))
        manners.setMood(accountPeerId: 1, peerId: 5, mood: RealGramManners.ChatMood(mood: .quarrel))
        XCTAssertEqual(manners.effectiveMood(accountPeerId: 1, peerId: 5), .quarrel)
        XCTAssertEqual(manners.effectiveMood(accountPeerId: 2, peerId: 5), .usual)
    }

    func testEffectsAreKept() {
        let defaults = freshDefaults()
        let effects = RealGramEffects(defaults: defaults)
        XCTAssertEqual(effects.values, .defaults)
        effects.update {
            $0.voice = .demon
            $0.mask = .fox
        }
        XCTAssertEqual(RealGramEffects(defaults: defaults).values.activeVoice, .demon)
        effects.recordingBegins()
        XCTAssertEqual(effects.values.activeMask, .fox)

        // Not offered, they are not on either: there would be no way to take them off.
        effects.update { $0.offersMasks = false }
        XCTAssertEqual(effects.values.activeMask, RealGramFaceMask.none)
        XCTAssertEqual(effects.values.mask, .fox)
    }

    func testEffectsOfOneRecording() {
        let effects = RealGramEffects(defaults: freshDefaults())
        effects.update {
            $0.remembersChoice = false
            $0.voice = .helium
            $0.mask = .robot
        }
        XCTAssertEqual(effects.values.activeVoice, .helium)
        effects.recordingBegins()
        XCTAssertEqual(effects.values.voice, RealGramVoiceEffect.none)
        XCTAssertEqual(effects.values.mask, RealGramFaceMask.none)
        XCTAssertTrue(effects.values.offersVoices)
    }

    func testGroupReplyDefaultsAndPersists() {
        let defaults = freshDefaults()
        let settings = RealGramAISettings(defaults: defaults)
        XCTAssertEqual(settings.groupReply(accountPeerId: 1, peerId: 5), RealGramGroupReply(answersMentions: true, joinsConversation: false, pace: .usual))
        settings.updateGroupReply(accountPeerId: 1, peerId: 5) {
            $0.answersMentions = false
            $0.joinsConversation = true
            $0.pace = .often
        }
        XCTAssertFalse(settings.groupReply(accountPeerId: 1, peerId: 5).isSilent)
        XCTAssertTrue(settings.groupReply(accountPeerId: 1, peerId: 6).answersMentions)
        settings.updateGroupReply(accountPeerId: 1, peerId: 5) { $0.joinsConversation = false }
        XCTAssertTrue(settings.groupReply(accountPeerId: 1, peerId: 5).isSilent)
        XCTAssertEqual(RealGramAISettings(defaults: defaults).groupReply(accountPeerId: 1, peerId: 5).pace, .often)
    }

    private func digestLine(_ index: Int, _ text: String, isOwn: Bool = false) -> RealGramChatDigest.Line {
        return RealGramChatDigest.Line(timestamp: Int32(1000 + index), isOwn: isOwn, text: text)
    }

    func testDigestOfAShortChatKeepsItsOrder() {
        let lines = [
            self.digestLine(3, "завтра поедем смотреть квартиру"),
            self.digestLine(1, "ок"),
            self.digestLine(2, "я работаю врачом в детской больнице"),
            self.digestLine(4, "я работаю врачом в детской больнице"),
            self.digestLine(5, "пароль от почты qwerty123 запомни")
        ]
        let selected = RealGramChatDigest.select(lines, maxCharacters: 1000)
        XCTAssertEqual(selected.map { $0.text }, ["я работаю врачом в детской больнице", "завтра поедем смотреть квартиру"])
    }

    func testDigestOfALongChatIsShortAndTelling() {
        let talk = ["ну да вот так как то", "а потом что было то", "ладно давай тогда так", "и что он на это сказал"]
        var lines = (0 ..< 20_000).map { self.digestLine($0, talk[$0 % talk.count] + " " + String(repeating: "а", count: $0 % 7) + "х \($0)") }
        let facts = [600: "у меня аллергия на орехи, запомни", 9000: "моя сестра живёт в Казани", 19_500: "мой день рождения 14 марта"]
        for (index, text) in facts {
            lines[index] = self.digestLine(index, text)
        }
        let start = Date()
        let selected = RealGramChatDigest.select(lines, maxCharacters: 14_000)
        XCTAssertLessThan(Date().timeIntervalSince(start), 20.0)
        XCTAssertLessThanOrEqual(selected.reduce(0) { $0 + $1.text.count + 22 }, 14_000)
        XCTAssertGreaterThan(selected.count, 100)
        for text in facts.values {
            XCTAssertTrue(selected.contains(where: { $0.text == text }), text)
        }
        XCTAssertEqual(selected.map { $0.timestamp }, selected.map { $0.timestamp }.sorted())
        // Every twelfth of the chat has its share.
        for period in 0 ..< 12 {
            let range = Int32(1000 + period * 20_000 / 12) ..< Int32(1000 + (period + 1) * 20_000 / 12)
            XCTAssertTrue(selected.contains(where: { range.contains($0.timestamp) }))
        }
    }

    func testPeaceCommands() {
        XCTAssertEqual(RealGramPeace.command("/мир"), .call)
        XCTAssertEqual(RealGramPeace.command("/Мир!"), .call)
        XCTAssertEqual(RealGramPeace.command("/мир запиши я тебя люблю, давай выдохнем."), .save("я тебя люблю, давай выдохнем."))
        XCTAssertEqual(RealGramPeace.command("/peace save: I love you"), .save("I love you"))
        XCTAssertEqual(RealGramPeace.command("/мир запиши"), .help)
        XCTAssertEqual(RealGramPeace.command("/мир слова"), .words)
        XCTAssertEqual(RealGramPeace.command("/мир удали 2"), .remove(2))
        XCTAssertEqual(RealGramPeace.command("/мир труд май"), .help)
        XCTAssertEqual(RealGramPeace.command("/мир стоп"), .stop)
        XCTAssertEqual(RealGramPeace.command("/стоп"), .stop)
        XCTAssertNil(RealGramPeace.command("/мирись"))
        XCTAssertNil(RealGramPeace.command("мир"))
        XCTAssertNil(RealGramPeace.command("ИИ-помощник · Мирный режим\n/мир"))
        XCTAssertTrue(RealGramPeace.isNotice("ИИ-помощник · Мирный режим\nПривет"))
        XCTAssertFalse(RealGramPeace.isNotice("ИИ-помощник\nМирный режим"))
        XCTAssertFalse(RealGramPeace.isNotice("Мирный режим"))
    }

    func testPeaceNeedsAClearYes() {
        XCTAssertEqual(RealGramPeace.consent("Согласна!", isReplyToInvitation: false), true)
        XCTAssertEqual(RealGramPeace.consent("да, согласен", isReplyToInvitation: false), true)
        XCTAssertEqual(RealGramPeace.consent("Не согласна", isReplyToInvitation: false), false)
        XCTAssertEqual(RealGramPeace.consent("I don't agree", isReplyToInvitation: false), false)
        XCTAssertNil(RealGramPeace.consent("согласна, пошли в кино", isReplyToInvitation: false))
        XCTAssertNil(RealGramPeace.consent("да", isReplyToInvitation: false))
        XCTAssertEqual(RealGramPeace.consent("да", isReplyToInvitation: true), true)
        XCTAssertEqual(RealGramPeace.consent("Нет", isReplyToInvitation: true), false)
        XCTAssertNil(RealGramPeace.consent("а что это?", isReplyToInvitation: true))
    }

    func testPeaceWords() {
        let peace = RealGramPeace(defaults: freshDefaults("peace"))
        XCTAssertTrue(peace.addWord(accountPeerId: 1, peerId: 2, isMine: true, text: " Я тебя **люблю** "))
        XCTAssertFalse(peace.addWord(accountPeerId: 1, peerId: 2, isMine: true, text: "Я тебя люблю"))
        XCTAssertFalse(peace.addWord(accountPeerId: 1, peerId: 2, isMine: true, text: "  "))
        XCTAssertTrue(peace.addWord(accountPeerId: 1, peerId: 2, isMine: true, text: "Давай выдохнем"))
        XCTAssertTrue(peace.addWord(accountPeerId: 1, peerId: 2, isMine: false, text: "Обними меня"))
        XCTAssertEqual(peace.chat(accountPeerId: 1, peerId: 2).words.map { $0.text }, ["Я тебя люблю", "Давай выдохнем", "Обними меня"])
        XCTAssertEqual(peace.chat(accountPeerId: 1, peerId: 3), RealGramPeace.Chat())
        peace.update(accountPeerId: 1, peerId: 2) { $0.words[0].usedAt = 100 }
        XCTAssertEqual(RealGramPeace.rotated(peace.chat(accountPeerId: 1, peerId: 2).words).map { $0.text }, ["Давай выдохнем", "Обними меня"])
        for word in peace.chat(accountPeerId: 1, peerId: 2).words {
            peace.setWord(accountPeerId: 1, peerId: 2, id: word.id, text: "")
        }
        XCTAssertTrue(peace.chats(accountPeerId: 1).isEmpty)
    }

    func testPeaceSignsOfAQuarrel() {
        func looks(_ texts: [String], apart: Int32 = 20) -> Bool {
            return RealGramPeace.looksLikeQuarrel(texts.enumerated().map { (text: $0.element, timestamp: 1000 + Int32($0.offset) * apart) })
        }
        XCTAssertTrue(looks(["ты опять не пришёл", "Ты никогда меня не слушаешь", "отстань от меня", "тебе всё равно"]))
        XCTAssertTrue(looks(["You always do this", "leave me alone"]))
        XCTAssertFalse(looks(["привет", "как день прошёл?", "нормально, устал", "пойдём гулять"]))
        XCTAssertFalse(looks(["отстань ахахах", "ненавижу тебя))", "сама такая хахах"]))
        XCTAssertFalse(looks(["ненавижу понедельники"]))
        XCTAssertFalse(looks(["ты никогда не слушаешь", "отстань"], apart: 3600))
        XCTAssertFalse(looks([]))
        XCTAssertTrue(RealGramPeace.hasThreat("Я тебя убью"))
        XCTAssertFalse(RealGramPeace.hasThreat("убьют время"))
    }

    func testPeaceVerdict() {
        XCTAssertEqual(RealGramPeace.verdict("```json\n{\"state\": \"quarrel\", \"words\": [1, 3]}\n```"), .quarrel([1, 3]))
        XCTAssertEqual(RealGramPeace.verdict("{\"state\": \"quarrel\"}"), .quarrel([]))
        XCTAssertEqual(RealGramPeace.verdict("{\"state\": \"calm\", \"words\": []}"), .calm)
        XCTAssertEqual(RealGramPeace.verdict("{\"state\": \"danger\"}"), .danger)
        XCTAssertNil(RealGramPeace.verdict("не знаю"))
    }

    func testReleasesAreInOrder() throws {
        let releases = try XCTUnwrap(JSONSerialization.jsonObject(with: Data(realGramReleasesJSON.utf8)) as? [[String: Any]])
        let numbers = releases.compactMap { $0["number"] as? Int }
        XCTAssertEqual(numbers.count, releases.count)
        XCTAssertEqual(numbers, Array(numbers.sorted().reversed()))
    }

    func testInstallThatDidNotHappen() {
        let updates = RealGramUpdates(defaults: UserDefaults(suiteName: "realgram.tests.install.\(UUID().uuidString)")!)
        let now = Date()
        XCTAssertNil(updates.failedInstall(current: 13, now: now))
        updates.installStarted(number: 14, at: now)
        // The new version may still be on its way.
        XCTAssertNil(updates.failedInstall(current: 13, now: now.addingTimeInterval(30.0)))
        XCTAssertEqual(updates.failedInstall(current: 13, now: now.addingTimeInterval(300.0)), 14)
        XCTAssertNil(updates.failedInstall(current: 14, now: now.addingTimeInterval(300.0)))
        XCTAssertNil(updates.failedInstall(current: 15, now: now.addingTimeInterval(300.0)))
    }
}

final class RealGramUsageTests: XCTestCase {
    private let utc = TimeZone(identifier: "UTC")!

    private func date(_ text: String) -> Date {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = self.utc
        formatter.dateFormat = "yyyy-MM-dd HH:mm"
        return formatter.date(from: text)!
    }

    func testTheDayIsNamedByTheCounters() {
        XCTAssertEqual(RealGramUsage.day(for: self.date("2026-12-30 23:30"), timeZone: self.utc), "2026-12-30")
        XCTAssertEqual(RealGramUsage.day(for: self.date("2026-12-30 23:30"), timeZone: TimeZone(identifier: "Europe/Moscow")!), "2026-12-31")
    }

    func testTheInstallAndTheDayAreCountedOnce() {
        var paths: [String] = []
        let usage = RealGramUsage(defaults: freshDefaults(), timeZone: self.utc, now: { self.date("2026-12-30 12:00") }, request: { path, completion in
            paths.append(path)
            completion(1)
        })
        usage.report()
        usage.report()
        XCTAssertEqual(paths, ["hit/realgram.lipoarf/installs", "hit/realgram.lipoarf/active-2026-12-30"])
    }

    func testTheNextDayIsCountedAgain() {
        var now = self.date("2026-12-30 23:00")
        var paths: [String] = []
        let usage = RealGramUsage(defaults: freshDefaults(), timeZone: self.utc, now: { now }, request: { path, completion in
            paths.append(path)
            completion(1)
        })
        usage.report()
        now = self.date("2026-12-31 09:00")
        usage.report()
        XCTAssertEqual(paths.filter { $0.contains("/active-") }, ["hit/realgram.lipoarf/active-2026-12-30", "hit/realgram.lipoarf/active-2026-12-31"])
    }

    func testADayWithoutAnAnswerIsCountedLater() {
        var answers = false
        var paths: [String] = []
        let usage = RealGramUsage(defaults: freshDefaults(), timeZone: self.utc, now: { self.date("2026-12-30 12:00") }, request: { path, completion in
            paths.append(path)
            completion(answers ? 1 : nil)
        })
        usage.report()
        answers = true
        usage.report()
        XCTAssertEqual(paths, ["hit/realgram.lipoarf/installs", "hit/realgram.lipoarf/active-2026-12-30", "hit/realgram.lipoarf/installs", "hit/realgram.lipoarf/active-2026-12-30"])
    }

    func testStatsAddUpTheWeek() {
        let opened: [String: Int] = ["2026-12-30": 5, "2026-12-29": 4, "2026-12-24": 1]
        var asked: [String] = []
        let usage = RealGramUsage(defaults: freshDefaults(), timeZone: self.utc, now: { self.date("2026-12-30 12:00") }, request: { path, completion in
            asked.append(path)
            let key = String(path.dropFirst("get/realgram.lipoarf/".count))
            completion(key == "installs" ? 100 : (opened[String(key.dropFirst("active-".count))] ?? 0))
        })
        let done = self.expectation(description: "stats")
        var stats: RealGramUsage.Stats?
        usage.stats(completion: { value in
            stats = value
            done.fulfill()
        })
        self.wait(for: [done], timeout: 5.0)
        XCTAssertEqual(stats?.installs, 100)
        XCTAssertEqual(stats?.today, 5)
        XCTAssertEqual(stats?.yesterday, 4)
        XCTAssertEqual(stats?.week, 10)
        XCTAssertEqual(asked.count, 8)
    }

    func testTheLastNumbersStayWhenTheCountersAreSilent() {
        var answers = true
        let usage = RealGramUsage(defaults: freshDefaults(), timeZone: self.utc, now: { self.date("2026-12-30 12:00") }, request: { _, completion in
            completion(answers ? 7 : nil)
        })
        let first = self.expectation(description: "first")
        usage.stats(completion: { _ in
            first.fulfill()
        })
        self.wait(for: [first], timeout: 5.0)
        answers = false
        let second = self.expectation(description: "second")
        var stats: RealGramUsage.Stats?
        usage.stats(force: true, completion: { value in
            stats = value
            second.fulfill()
        })
        self.wait(for: [second], timeout: 5.0)
        XCTAssertEqual(stats?.installs, 7)
        XCTAssertEqual(stats?.today, 7)
    }
}
