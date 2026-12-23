import Foundation

/// What a voice is turned into while it is recorded. Everybody hears it, on any Telegram: the message itself carries it.
public enum RealGramVoiceEffect: String, CaseIterable {
    case none
    case robot
    case demon
    case radio
    case helium

    public var title: String {
        switch self {
        case .none:
            return "Обычный"
        case .robot:
            return "Робот"
        case .demon:
            return "Демон"
        case .radio:
            return "Рация"
        case .helium:
            return "Гелий"
        }
    }

    public func title(isRussian: Bool) -> String {
        if isRussian {
            return self.title
        }
        switch self {
        case .none:
            return "Normal"
        case .robot:
            return "Robot"
        case .demon:
            return "Demon"
        case .radio:
            return "Radio"
        case .helium:
            return "Helium"
        }
    }
}

/// A mask worn on the face in a round video. The raw value is also the name of its shape and picture.
public enum RealGramFaceMask: String, CaseIterable {
    case none
    case robot
    case demon
    case skull
    case neon
    case fox
    case alien
    case gas
    case boss

    public var title: String {
        switch self {
        case .none:
            return "Без маски"
        case .robot:
            return "Робот"
        case .demon:
            return "Демон"
        case .skull:
            return "Череп"
        case .neon:
            return "Неон"
        case .fox:
            return "Лис"
        case .alien:
            return "Пришелец"
        case .gas:
            return "Сталкер"
        case .boss:
            return "Босс"
        }
    }

    public func title(isRussian: Bool) -> String {
        if isRussian {
            return self.title
        }
        switch self {
        case .none:
            return "No Mask"
        case .robot:
            return "Robot"
        case .demon:
            return "Demon"
        case .skull:
            return "Skull"
        case .neon:
            return "Neon"
        case .fox:
            return "Fox"
        case .alien:
            return "Alien"
        case .gas:
            return "Stalker"
        case .boss:
            return "Boss"
        }
    }

    /// Leaves a part of the face uncovered.
    public var isHalf: Bool {
        return self == .fox || self == .boss
    }
}

public struct RealGramEffectsValues: Equatable {
    /// Whether a recording offers voices, and a round video masks.
    public var offersVoices: Bool
    public var offersMasks: Bool
    /// A chosen voice and mask stay for the next recordings; otherwise each starts as it is.
    public var remembersChoice: Bool
    public var voice: RealGramVoiceEffect
    public var mask: RealGramFaceMask

    public static let defaults = RealGramEffectsValues(offersVoices: true, offersMasks: true, remembersChoice: true, voice: .none, mask: .none)

    public init(offersVoices: Bool, offersMasks: Bool, remembersChoice: Bool, voice: RealGramVoiceEffect, mask: RealGramFaceMask) {
        self.offersVoices = offersVoices
        self.offersMasks = offersMasks
        self.remembersChoice = remembersChoice
        self.voice = voice
        self.mask = mask
    }

    /// The voice and mask that recordings get: none of those that are not offered, or there would be no way to take
    /// them off.
    public var activeVoice: RealGramVoiceEffect {
        return self.offersVoices ? self.voice : .none
    }

    public var activeMask: RealGramFaceMask {
        return self.offersMasks ? self.mask : .none
    }
}

/// The chosen voice and mask, in the app group's defaults. Read from any thread: the recorders do on theirs.
public final class RealGramEffects: @unchecked Sendable {
    private enum Key {
        static let offersVoices = "realgram.effects.offersVoices"
        static let offersMasks = "realgram.effects.offersMasks"
        static let remembersChoice = "realgram.effects.remembersChoice"
        static let voice = "realgram.effects.voice"
        static let mask = "realgram.effects.mask"
    }

    public static let shared = RealGramEffects(defaults: RealGramSettings.sharedDefaults())
    /// Posted on the main queue after every change.
    public static let didChangeNotification = Notification.Name("realgram.effectsChanged")

    private let defaults: UserDefaults
    private let lock = NSLock()
    private var current: RealGramEffectsValues

    public init(defaults: UserDefaults) {
        self.defaults = defaults
        self.current = RealGramEffects.load(defaults)
    }

    public var values: RealGramEffectsValues {
        self.lock.lock()
        defer { self.lock.unlock() }
        return self.current
    }

    public func update(_ f: (inout RealGramEffectsValues) -> Void) {
        self.lock.lock()
        var updated = self.current
        f(&updated)
        let isChanged = updated != self.current
        self.current = updated
        if isChanged {
            self.defaults.set(updated.offersVoices, forKey: Key.offersVoices)
            self.defaults.set(updated.offersMasks, forKey: Key.offersMasks)
            self.defaults.set(updated.remembersChoice, forKey: Key.remembersChoice)
            self.defaults.set(updated.voice.rawValue, forKey: Key.voice)
            self.defaults.set(updated.mask.rawValue, forKey: Key.mask)
        }
        self.lock.unlock()
        if isChanged {
            DispatchQueue.main.async {
                NotificationCenter.default.post(name: RealGramEffects.didChangeNotification, object: nil)
            }
        }
    }

    /// A new recording starts without a voice or a mask, unless the choice is to stay.
    public func recordingBegins() {
        self.update { values in
            if !values.remembersChoice {
                values.voice = .none
                values.mask = .none
            }
        }
    }

    /// Reads the stored values again, after a backup has replaced them.
    func reload() {
        let values = RealGramEffects.load(self.defaults)
        self.update { $0 = values }
    }

    private static func load(_ defaults: UserDefaults) -> RealGramEffectsValues {
        let d = RealGramEffectsValues.defaults
        let flag: (String, Bool) -> Bool = { key, fallback in
            return defaults.object(forKey: key) == nil ? fallback : defaults.bool(forKey: key)
        }
        return RealGramEffectsValues(
            offersVoices: flag(Key.offersVoices, d.offersVoices),
            offersMasks: flag(Key.offersMasks, d.offersMasks),
            remembersChoice: flag(Key.remembersChoice, d.remembersChoice),
            voice: defaults.string(forKey: Key.voice).flatMap(RealGramVoiceEffect.init(rawValue:)) ?? d.voice,
            mask: defaults.string(forKey: Key.mask).flatMap(RealGramFaceMask.init(rawValue:)) ?? d.mask
        )
    }
}
