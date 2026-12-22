import Foundation
import UIKit
import Display
import SwiftSignalKit
import TelegramCore
import TelegramPresentationData
import TelegramUIPreferences
import ItemListUI
import PresentationDataUtils
import AccountContext
import RealGramIcons

/// One of RealGram's own themes: an accent colour, outgoing message colours and an animated four-colour gradient
/// behind chats, in a light and a dark variant. A light variant is Telegram's Day theme recoloured, a dark one Night
/// (Tinted), so everything the app draws follows it.
struct RealGramTheme {
    struct Variant {
        let accent: UInt32
        let bubbles: [UInt32]
        let wallpaper: [UInt32]
    }

    let id: String
    let russianName: String
    let englishName: String
    let light: Variant
    let dark: Variant

    static let all: [RealGramTheme] = [
        RealGramTheme(id: "realgram", russianName: "RealGram", englishName: "RealGram",
            light: Variant(accent: 0xff7b5cff, bubbles: [0xffe6dcff, 0xffd5c6ff], wallpaper: [0xc9b8ff, 0xead9ff, 0xb4c6ff, 0xf3d6f5]),
            dark: Variant(accent: 0xff9d84ff, bubbles: [0xff5b3fd6, 0xff7a4fe0], wallpaper: [0x1b1240, 0x2a1658, 0x101a3d, 0x2c0f3f])),
        RealGramTheme(id: "neon", russianName: "Неон", englishName: "Neon",
            light: Variant(accent: 0xff0091ea, bubbles: [0xffd8fbff, 0xffebd8ff], wallpaper: [0xb5f4ff, 0xe2c6ff, 0xc4fff0, 0xd6d0ff]),
            dark: Variant(accent: 0xff00e5ff, bubbles: [0xff6a00f4, 0xff0091ea], wallpaper: [0x0a0016, 0x12002b, 0x00121f, 0x0b0b2a])),
        RealGramTheme(id: "aurora", russianName: "Аврора", englishName: "Aurora",
            light: Variant(accent: 0xff00a884, bubbles: [0xffd3f8ec, 0xffc7f0ff], wallpaper: [0x9be7d8, 0xb8e0ff, 0xd5f5c8, 0x8fd3f4]),
            dark: Variant(accent: 0xff2ee6b6, bubbles: [0xff0f6b5c, 0xff1a5c7a], wallpaper: [0x062b2b, 0x0b2340, 0x0c3324, 0x041b2e])),
        RealGramTheme(id: "ocean", russianName: "Океан", englishName: "Ocean",
            light: Variant(accent: 0xff1e88e5, bubbles: [0xffdceeff, 0xffcfe3ff], wallpaper: [0xa8d8ff, 0xbfc8ff, 0x9fe8f0, 0xc7e3ff]),
            dark: Variant(accent: 0xff4fa8ff, bubbles: [0xff1c4f8c, 0xff24407a], wallpaper: [0x07162e, 0x0a2346, 0x061e2a, 0x101538])),
        RealGramTheme(id: "sunset", russianName: "Закат", englishName: "Sunset",
            light: Variant(accent: 0xfff0603c, bubbles: [0xffffe3d3, 0xffffd6e0], wallpaper: [0xffc9a8, 0xffb3c7, 0xffe0a3, 0xf7a8b8]),
            dark: Variant(accent: 0xffff8a65, bubbles: [0xff8a3324, 0xff7a2850], wallpaper: [0x2e0f12, 0x3a1426, 0x2b1a0a, 0x1f0b1e])),
        RealGramTheme(id: "sakura", russianName: "Сакура", englishName: "Sakura",
            light: Variant(accent: 0xffe0508f, bubbles: [0xffffe1ee, 0xfff6ddff], wallpaper: [0xffc7dd, 0xf0d0ff, 0xffdde6, 0xe6c9f5]),
            dark: Variant(accent: 0xffff7eb6, bubbles: [0xff7a2350, 0xff5c2a78], wallpaper: [0x2a0c1c, 0x24102f, 0x300f22, 0x1a0b26])),
        RealGramTheme(id: "forest", russianName: "Лес", englishName: "Forest",
            light: Variant(accent: 0xff2e9b4f, bubbles: [0xffe2f5d6, 0xffd4efc7], wallpaper: [0xc5e6b0, 0xa9d9a0, 0xe0eec0, 0xb7dcb4]),
            dark: Variant(accent: 0xff5fd37f, bubbles: [0xff2a5e33, 0xff1f4d3a], wallpaper: [0x0b1d10, 0x132a16, 0x0d2018, 0x172612])),
        RealGramTheme(id: "graphite", russianName: "Графит", englishName: "Graphite",
            light: Variant(accent: 0xff4f5d6e, bubbles: [0xffe4e8ee], wallpaper: [0xd9dee5, 0xc9cfd8, 0xe3e6ea, 0xcdd3db]),
            dark: Variant(accent: 0xffa0aec0, bubbles: [0xff3a4250, 0xff2f3642], wallpaper: [0x14171c, 0x1c2027, 0x101317, 0x181b21]))
    ]

    func name(_ presentationData: PresentationData) -> String {
        return RealGramStrings.t(presentationData, self.russianName, self.englishName)
    }

    var swatch: UIImage {
        return RealGramIcons.themeSwatch(colors: self.light.wallpaper.map { UIColor(rgb: $0) }, bubble: UIColor(argb: self.light.accent))
    }
}

/// When the app is light or dark under a RealGram theme.
enum RealGramThemeMode: Int {
    /// Light by day, dark while the phone is in dark mode.
    case system = 0
    case light = 1
    case dark = 2
}

/// The theme and mode last chosen here (Telegram's own theme settings may have changed it since).
private enum RealGramThemeChoice {
    private static let themeKey = "realgram.theme.id"
    private static let modeKey = "realgram.theme.mode"

    static var themeId: String? {
        get {
            return UserDefaults.standard.string(forKey: RealGramThemeChoice.themeKey)
        }
        set {
            UserDefaults.standard.set(newValue, forKey: RealGramThemeChoice.themeKey)
        }
    }

    static var mode: RealGramThemeMode {
        get {
            return RealGramThemeMode(rawValue: UserDefaults.standard.integer(forKey: RealGramThemeChoice.modeKey)) ?? .system
        }
        set {
            UserDefaults.standard.set(newValue.rawValue, forKey: RealGramThemeChoice.modeKey)
        }
    }
}

private let realGramLightThemeReference: PresentationThemeReference = .builtin(.day)
private let realGramDarkThemeReference: PresentationThemeReference = .builtin(.nightAccent)

private func realGramAccentColor(_ variant: RealGramTheme.Variant, index: Int32) -> PresentationThemeAccentColor {
    let wallpaper: TelegramWallpaper = .gradient(TelegramWallpaper.Gradient(id: nil, colors: variant.wallpaper, settings: WallpaperSettings()))
    return PresentationThemeAccentColor(index: index, baseColor: .preset, accentColor: variant.accent, bubbleColors: variant.bubbles, wallpaper: wallpaper)
}

/// Makes `theme` the app's theme: its light variant as Day and its dark one as Night (Tinted), with their wallpapers,
/// and `mode` deciding which one shows.
func realGramApplyTheme(context: AccountContext, theme: RealGramTheme, mode: RealGramThemeMode) {
    guard let themeIndex = RealGramTheme.all.firstIndex(where: { $0.id == theme.id }) else {
        return
    }
    RealGramThemeChoice.themeId = theme.id
    RealGramThemeChoice.mode = mode
    // Indices of their own, apart from Telegram's colours (10…) and presets (101…), so each keeps its wallpaper.
    let lightAccent = realGramAccentColor(theme.light, index: Int32(900 + themeIndex * 2))
    let darkAccent = realGramAccentColor(theme.dark, index: Int32(901 + themeIndex * 2))
    let _ = updatePresentationThemeSettingsInteractively(accountManager: context.sharedContext.accountManager, { current in
        var updated = current
        updated.themeSpecificAccentColors[realGramLightThemeReference.index] = lightAccent
        updated.themeSpecificAccentColors[realGramDarkThemeReference.index] = darkAccent
        if let wallpaper = lightAccent.wallpaper {
            updated.themeSpecificChatWallpapers[coloredThemeIndex(reference: realGramLightThemeReference, accentColor: lightAccent)] = wallpaper
        }
        if let wallpaper = darkAccent.wallpaper {
            updated.themeSpecificChatWallpapers[coloredThemeIndex(reference: realGramDarkThemeReference, accentColor: darkAccent)] = wallpaper
        }
        var automatic = updated.currentModeAutomaticThemeSwitchSetting
        automatic.force = false
        automatic.theme = realGramDarkThemeReference
        switch mode {
        case .system:
            updated.currentModeTheme = realGramLightThemeReference
            automatic.trigger = .system
        case .light:
            updated.currentModeTheme = realGramLightThemeReference
            automatic.trigger = .explicitNone
        case .dark:
            updated.currentModeTheme = realGramDarkThemeReference
            automatic.trigger = .explicitNone
        }
        updated.currentModeAutomaticThemeSwitchSetting = automatic
        return updated
    }).startStandalone()
}

/// Back to Telegram's own look: Classic by day, Night in dark mode.
private func realGramResetTheme(context: AccountContext) {
    RealGramThemeChoice.themeId = nil
    let _ = updatePresentationThemeSettingsInteractively(accountManager: context.sharedContext.accountManager, { current in
        var updated = current
        updated.themeSpecificAccentColors[realGramLightThemeReference.index] = nil
        updated.themeSpecificAccentColors[realGramDarkThemeReference.index] = nil
        updated.currentModeTheme = .builtin(.dayClassic)
        var automatic = updated.currentModeAutomaticThemeSwitchSetting
        automatic.force = false
        automatic.trigger = .system
        automatic.theme = .builtin(.night)
        updated.currentModeAutomaticThemeSwitchSetting = automatic
        return updated
    }).startStandalone()
}

private final class RealGramThemesArguments {
    let selectTheme: (RealGramTheme) -> Void
    let selectMode: (RealGramThemeMode) -> Void
    let reset: () -> Void

    init(selectTheme: @escaping (RealGramTheme) -> Void, selectMode: @escaping (RealGramThemeMode) -> Void, reset: @escaping () -> Void) {
        self.selectTheme = selectTheme
        self.selectMode = selectMode
        self.reset = reset
    }
}

private enum RealGramThemesSection: Int32 {
    case themes
    case mode
    case reset
}

private enum RealGramThemesEntry: ItemListNodeEntry {
    case hero(RealGramHero)
    case themesHeader(String)
    case theme(Int32, String, String, Bool)
    case themesFooter(String)
    case modeHeader(String)
    case mode(Int32, String, Bool)
    case reset(String)
    case resetFooter(String)

    var section: ItemListSectionId {
        switch self {
        case .hero, .themesHeader, .theme, .themesFooter:
            return RealGramThemesSection.themes.rawValue
        case .modeHeader, .mode:
            return RealGramThemesSection.mode.rawValue
        case .reset, .resetFooter:
            return RealGramThemesSection.reset.rawValue
        }
    }

    var stableId: Int32 {
        switch self {
        case .hero:
            return -1
        case .themesHeader:
            return 0
        case let .theme(index, _, _, _):
            return 1 + index
        case .themesFooter:
            return 99
        case .modeHeader:
            return 100
        case let .mode(index, _, _):
            return 101 + index
        case .reset:
            return 200
        case .resetFooter:
            return 201
        }
    }

    static func <(lhs: RealGramThemesEntry, rhs: RealGramThemesEntry) -> Bool {
        return lhs.stableId < rhs.stableId
    }

    func item(presentationData: ItemListPresentationData, arguments: Any) -> ListViewItem {
        let arguments = arguments as! RealGramThemesArguments
        switch self {
        case let .hero(hero):
            return RealGramHeroItem(presentationData: presentationData, context: nil, hero: hero, sectionId: self.section)
        case let .themesHeader(text), let .modeHeader(text):
            return ItemListSectionHeaderItem(presentationData: presentationData, text: text, sectionId: self.section)
        case let .themesFooter(text), let .resetFooter(text):
            return ItemListTextItem(presentationData: presentationData, text: .plain(text), sectionId: self.section)
        case let .theme(index, _, title, checked):
            let theme = RealGramTheme.all[Int(index)]
            return ItemListCheckboxItem(presentationData: presentationData, systemStyle: .glass, icon: theme.swatch, title: title, style: .right, checked: checked, zeroSeparatorInsets: false, sectionId: self.section, action: {
                arguments.selectTheme(theme)
            })
        case let .mode(index, title, checked):
            return ItemListCheckboxItem(presentationData: presentationData, systemStyle: .glass, title: title, style: .left, checked: checked, zeroSeparatorInsets: false, sectionId: self.section, action: {
                arguments.selectMode(RealGramThemeMode(rawValue: Int(index)) ?? .system)
            })
        case let .reset(title):
            return ItemListActionItem(presentationData: presentationData, systemStyle: .glass, title: title, kind: .generic, alignment: .natural, sectionId: self.section, style: .blocks, action: {
                arguments.reset()
            })
        }
    }
}

private func realGramThemesEntries(presentationData: PresentationData, themeId: String?, mode: RealGramThemeMode) -> [RealGramThemesEntry] {
    let t: (String, String) -> String = { russian, english in
        return RealGramStrings.t(presentationData, russian, english)
    }
    var entries: [RealGramThemesEntry] = []
    entries.append(.hero(RealGramHero(picture: .icon("paintpalette.fill", RealGramIcons.violet), title: t("Темы RealGram", "RealGram Themes"), text: t("Цвета всего приложения и анимированный фон чатов.", "Colours of the whole app and animated chat backgrounds."))))
    entries.append(.themesHeader(t("ФИРМЕННЫЕ ТЕМЫ", "REALGRAM THEMES")))
    for (index, theme) in RealGramTheme.all.enumerated() {
        entries.append(.theme(Int32(index), theme.id, theme.name(presentationData), theme.id == themeId))
    }
    entries.append(.themesFooter(t("Тема меняет всё приложение: цвет кнопок и значков, ваши сообщения и анимированный градиентный фон чатов. У каждой есть светлый и тёмный вариант.", "A theme changes the whole app: buttons and icons, your messages and the animated gradient behind chats. Each has a light and a dark variant.")))

    entries.append(.modeHeader(t("СВЕТЛАЯ ИЛИ ТЁМНАЯ", "LIGHT OR DARK")))
    entries.append(.mode(Int32(RealGramThemeMode.system.rawValue), t("Как в системе", "Like the System"), mode == .system))
    entries.append(.mode(Int32(RealGramThemeMode.light.rawValue), t("Всегда светлая", "Always Light"), mode == .light))
    entries.append(.mode(Int32(RealGramThemeMode.dark.rawValue), t("Всегда тёмная", "Always Dark"), mode == .dark))

    entries.append(.reset(t("Вернуть тему Telegram", "Back to Telegram's Theme")))
    entries.append(.resetFooter(t("Свои цвета и фоны по-прежнему настраиваются в «Оформлении».", "Your own colours and backgrounds are still set in Appearance.")))
    return entries
}

private struct RealGramThemesState: Equatable {
    var themeId: String?
    var mode: RealGramThemeMode

    static var current: RealGramThemesState {
        return RealGramThemesState(themeId: RealGramThemeChoice.themeId, mode: RealGramThemeChoice.mode)
    }
}

/// Settings ▸ RealGram ▸ Themes.
public func realGramThemesController(context: AccountContext) -> ViewController {
    let choice = ValuePromise<RealGramThemesState>(RealGramThemesState.current, ignoreRepeated: false)

    let arguments = RealGramThemesArguments(selectTheme: { theme in
        realGramApplyTheme(context: context, theme: theme, mode: RealGramThemeChoice.mode)
        choice.set(RealGramThemesState.current)
    }, selectMode: { mode in
        RealGramThemeChoice.mode = mode
        if let themeId = RealGramThemeChoice.themeId, let theme = RealGramTheme.all.first(where: { $0.id == themeId }) {
            realGramApplyTheme(context: context, theme: theme, mode: mode)
        } else if let theme = RealGramTheme.all.first {
            realGramApplyTheme(context: context, theme: theme, mode: mode)
        }
        choice.set(RealGramThemesState.current)
    }, reset: {
        realGramResetTheme(context: context)
        choice.set(RealGramThemesState.current)
    })

    let signal = combineLatest(queue: .mainQueue(),
        context.sharedContext.presentationData,
        choice.get()
    )
    |> map { presentationData, choice -> (ItemListControllerState, (ItemListNodeState, Any)) in
        let title = RealGramStrings.t(presentationData, "Темы RealGram", "RealGram Themes")
        let controllerState = ItemListControllerState(presentationData: ItemListPresentationData(presentationData), title: .text(title), leftNavigationButton: nil, rightNavigationButton: nil, backNavigationButton: ItemListBackButton(title: presentationData.strings.Common_Back))
        let listState = ItemListNodeState(presentationData: ItemListPresentationData(presentationData), entries: realGramThemesEntries(presentationData: presentationData, themeId: choice.themeId, mode: choice.mode), style: .blocks, animateChanges: false)
        return (controllerState, (listState, arguments))
    }

    return ItemListController(context: context, state: signal)
}
