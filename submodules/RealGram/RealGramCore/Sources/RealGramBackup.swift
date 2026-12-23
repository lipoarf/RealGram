import Foundation

/// RealGram's settings, the AI's memory and instructions, the auto-reply's chats and the channel autopilot as one file,
/// to carry over when the app is installed anew. The AI key is never in it: the file may be sent somewhere; nor is the
/// address the key goes to, which a file from someone else must not change. Neither are
/// the conversations with the assistant, the kept messages, or what belongs to this installation only.
public enum RealGramBackup {
    private static let format = "RealGram backup"
    private static let prefix = "realgram."

    private static func isKept(_ key: String) -> Bool {
        if !key.hasPrefix(RealGramBackup.prefix) || key == "realgram.ai.apiKey" || key == "realgram.ai.endpoint" {
            return false
        }
        for excluded in ["realgram.ai.chat.", "realgram.ai.autoReplyJournal.", "realgram.ai.autoReplyLog.", "realgram.updates.", "realgram.watchdog.hits.", "realgram.recap.", "realgram.card.", "realgram.pendingNotices", "realgram.storage."] where key.hasPrefix(excluded) {
            return false
        }
        return true
    }

    public static func make(defaults: UserDefaults = RealGramSettings.sharedDefaults()) -> Data? {
        let values = defaults.dictionaryRepresentation().filter { RealGramBackup.isKept($0.key) }
        let file: [String: Any] = ["format": RealGramBackup.format, "version": 1, "values": values]
        return try? PropertyListSerialization.data(fromPropertyList: file, format: .xml, options: 0)
    }

    /// Puts a backup's values in place of the present ones; false when the data is not a backup.
    public static func restore(_ data: Data, defaults: UserDefaults = RealGramSettings.sharedDefaults()) -> Bool {
        guard let object = try? PropertyListSerialization.propertyList(from: data, options: [], format: nil), let file = object as? [String: Any], file["format"] as? String == RealGramBackup.format, let values = file["values"] as? [String: Any] else {
            return false
        }
        let restored = values.filter { RealGramBackup.isKept($0.key) }
        if restored.isEmpty {
            return false
        }
        for key in defaults.dictionaryRepresentation().keys where RealGramBackup.isKept(key) {
            defaults.removeObject(forKey: key)
        }
        for (key, value) in restored {
            defaults.set(value, forKey: key)
        }
        RealGramSettings.shared.reload()
        RealGramAISettings.shared.reload()
        RealGramEffects.shared.reload()
        return true
    }
}
