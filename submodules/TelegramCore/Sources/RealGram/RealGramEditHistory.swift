import Foundation
import Postbox
import SwiftSignalKit
import RealGramCore

/// The account's store of earlier message texts (beside its Postbox media directory).
func realGramEditHistoryStore(mediaBox: MediaBox) -> RealGramEditHistoryStore? {
    return RealGramEditHistoryStore.shared(containerPath: mediaBox.basePath)
}

public func realGramEditHistoryStore(account: Account) -> RealGramEditHistoryStore? {
    return realGramEditHistoryStore(mediaBox: account.postbox.mediaBox)
}

/// Records `previous`'s text as an earlier version when an edit changes it (cloud messages only, when enabled).
func realGramRecordEdit(mediaBox: MediaBox, previous: Message, updatedText: String, settings: RealGramSettingsValues = RealGramSettings.shared.values) {
    guard settings.saveEditHistory, previous.id.namespace == Namespaces.Message.Cloud, previous.text != updatedText else {
        return
    }
    var date = previous.timestamp
    for attribute in previous.attributes {
        if let attribute = attribute as? EditedMessageAttribute {
            date = attribute.date
        }
    }
    let id = previous.id
    let text = previous.text
    Queue.concurrentDefaultQueue().async {
        realGramEditHistoryStore(mediaBox: mediaBox)?.record(peerKey: id.peerId.toInt64(), namespace: id.namespace, messageId: id.id, date: date, text: text)
    }
}
