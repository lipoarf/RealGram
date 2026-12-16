import Foundation

public enum RealGramChatKind {
    case privateChat
    case group
    case channel
}

/// Which deleted messages RealGram keeps, and in which chats it posts the deletion notice.
public enum RealGramArchivePolicy {
    /// The cloud message namespace (`Namespaces.Message.Cloud`); the local copies RealGram keeps are in another one.
    public static let cloudNamespace: Int32 = 0

    public static func shouldArchive(isIncoming: Bool, namespace: Int32, isService: Bool, isSecretChat: Bool) -> Bool {
        return isIncoming && namespace == cloudNamespace && !isService && !isSecretChat
    }

    public static func shouldNotify(kind: RealGramChatKind, canWrite: Bool, settings: RealGramSettingsValues) -> Bool {
        guard canWrite else {
            return false
        }
        switch kind {
        case .privateChat:
            return settings.sendDeletionNotice
        case .group:
            return settings.sendDeletionNoticeInGroups
        case .channel:
            return false
        }
    }
}
