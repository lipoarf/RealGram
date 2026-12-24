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
import RealGramSeasons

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
    /// What falls over the app and grows along its edges under this theme.
    var season: RealGramSeason? = nil

    /// New ones go at the end: a theme's place here is part of how it is stored (`accentIndex`).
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
            dark: Variant(accent: 0xffff7eb6, bubbles: [0xff7a2350, 0xff5c2a78], wallpaper: [0x2a0c1c, 0x24102f, 0x300f22, 0x1a0b26]), season: .sakura),
        RealGramTheme(id: "forest", russianName: "Лес", englishName: "Forest",
            light: Variant(accent: 0xff2e9b4f, bubbles: [0xffe2f5d6, 0xffd4efc7], wallpaper: [0xc5e6b0, 0xa9d9a0, 0xe0eec0, 0xb7dcb4]),
            dark: Variant(accent: 0xff5fd37f, bubbles: [0xff2a5e33, 0xff1f4d3a], wallpaper: [0x0b1d10, 0x132a16, 0x0d2018, 0x172612])),
        RealGramTheme(id: "graphite", russianName: "Графит", englishName: "Graphite",
            light: Variant(accent: 0xff4f5d6e, bubbles: [0xffe4e8ee], wallpaper: [0xd9dee5, 0xc9cfd8, 0xe3e6ea, 0xcdd3db]),
            dark: Variant(accent: 0xffa0aec0, bubbles: [0xff3a4250, 0xff2f3642], wallpaper: [0x14171c, 0x1c2027, 0x101317, 0x181b21])),
        RealGramTheme(id: "winter", russianName: "Зима", englishName: "Winter",
            light: Variant(accent: 0xff2f7fd6, bubbles: [0xffdcecff, 0xffe9f4ff], wallpaper: [0xc4ddf7, 0xe6f1fb, 0xb3d3f2, 0xd9e6fa]),
            dark: Variant(accent: 0xff7cc0ff, bubbles: [0xff1f4d86, 0xff2b5f96], wallpaper: [0x0a1a30, 0x10203a, 0x0c2440, 0x0a1526]), season: .winter),
        RealGramTheme(id: "autumn", russianName: "Осень", englishName: "Autumn",
            light: Variant(accent: 0xffd9641e, bubbles: [0xffffe6cc, 0xffffd9c2], wallpaper: [0xf8d6a6, 0xf1b98a, 0xfbe3b5, 0xe9a98a]),
            dark: Variant(accent: 0xffffa04d, bubbles: [0xff7a3a16, 0xff6b2b22], wallpaper: [0x241207, 0x2e170c, 0x2a1a06, 0x1d0d0a]), season: .autumn),
        RealGramTheme(id: "lavender", russianName: "Лаванда", englishName: "Lavender",
            light: Variant(accent: 0xff8a63d2, bubbles: [0xffece3ff, 0xfff6e6ff], wallpaper: [0xd7c8f7, 0xecdcfb, 0xc9c3f5, 0xf2e0f5]),
            dark: Variant(accent: 0xffb79cff, bubbles: [0xff4d3a86, 0xff5f3d80], wallpaper: [0x17112b, 0x201537, 0x141331, 0x23122c])),
        RealGramTheme(id: "mint", russianName: "Мята", englishName: "Mint",
            light: Variant(accent: 0xff12a594, bubbles: [0xffd5f7ef, 0xffe3fbe3], wallpaper: [0xb4ead9, 0xd6f5df, 0xa5e3dd, 0xe6f8e0]),
            dark: Variant(accent: 0xff5eead4, bubbles: [0xff14564f, 0xff1b5f4a], wallpaper: [0x07211e, 0x0b2a22, 0x061d20, 0x0f2a1c])),
        RealGramTheme(id: "space", russianName: "Космос", englishName: "Space",
            light: Variant(accent: 0xff4b5bd6, bubbles: [0xffdfe3ff, 0xffeadfff], wallpaper: [0xc2c9f7, 0xddd0f7, 0xb3c4f2, 0xe6dcf8]),
            dark: Variant(accent: 0xff8fa2ff, bubbles: [0xff2a2f7a, 0xff4a2a80], wallpaper: [0x05060f, 0x0d0b24, 0x070d20, 0x140a22])),
        RealGramTheme(id: "coffee", russianName: "Кофе", englishName: "Coffee",
            light: Variant(accent: 0xff8a5a3b, bubbles: [0xfff3e5d8, 0xffecd9c6], wallpaper: [0xe3cdb5, 0xd3b69a, 0xf0e0cb, 0xdcc3a5]),
            dark: Variant(accent: 0xffd9a679, bubbles: [0xff5a3c2a, 0xff4b3324], wallpaper: [0x19110c, 0x241811, 0x1e140d, 0x130d09])),
        RealGramTheme(id: "ruby", russianName: "Рубин", englishName: "Ruby",
            light: Variant(accent: 0xffc81e3c, bubbles: [0xffffdfe3, 0xffffe6da], wallpaper: [0xf7bcc4, 0xf9cfc0, 0xf2aebd, 0xfbdcd6]),
            dark: Variant(accent: 0xffff6b81, bubbles: [0xff7a1c30, 0xff6a1a3c], wallpaper: [0x26070d, 0x300a18, 0x210808, 0x1a0714])),
        RealGramTheme(id: "gold", russianName: "Золото", englishName: "Gold",
            light: Variant(accent: 0xffb7860b, bubbles: [0xfffff3cf, 0xffffe9bd], wallpaper: [0xf7e3a6, 0xf3d28c, 0xfbeec4, 0xecca8e]),
            dark: Variant(accent: 0xfff5c542, bubbles: [0xff5f4a10, 0xff6b4412], wallpaper: [0x1c1505, 0x261b07, 0x16120a, 0x20160a])),
        RealGramTheme(id: "peach", russianName: "Персик", englishName: "Peach",
            light: Variant(accent: 0xffef6f5e, bubbles: [0xffffe5dc, 0xffffeacb], wallpaper: [0xffd2bf, 0xffc2b3, 0xffe4c4, 0xfbc7c0]),
            dark: Variant(accent: 0xffff9e86, bubbles: [0xff7d3d30, 0xff74442a], wallpaper: [0x28120d, 0x2f1611, 0x231509, 0x1f0e10]))
    ]

    /// Indices of their own, apart from Telegram's colours (10…) and presets (101…), so each keeps its wallpaper.
    private static let firstAccentIndex = 900

    static func accentIndex(_ themeIndex: Int, isDark: Bool) -> Int32 {
        return Int32(RealGramTheme.firstAccentIndex + themeIndex * 2 + (isDark ? 1 : 0))
    }

    /// The theme the app really shows, if it is one of these.
    static func shown(settings: PresentationThemeSettings, isDark: Bool) -> RealGramTheme? {
        let reference = isDark ? realGramDarkThemeReference : realGramLightThemeReference
        if settings.currentModeTheme != reference && settings.currentModeAutomaticThemeSwitchSetting.theme != reference {
            return nil
        }
        guard let accent = settings.themeSpecificAccentColors[reference.index] else {
            return nil
        }
        return RealGramTheme.all.indices.first(where: { RealGramTheme.accentIndex($0, isDark: isDark) == accent.index }).map { RealGramTheme.all[$0] }
    }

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
    let lightAccent = realGramAccentColor(theme.light, index: RealGramTheme.accentIndex(themeIndex, isDark: false))
    let darkAccent = realGramAccentColor(theme.dark, index: RealGramTheme.accentIndex(themeIndex, isDark: true))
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
    let setFalling: (Bool) -> Void
    let setBranches: (Bool) -> Void
    let reset: () -> Void

    init(selectTheme: @escaping (RealGramTheme) -> Void, selectMode: @escaping (RealGramThemeMode) -> Void, setFalling: @escaping (Bool) -> Void, setBranches: @escaping (Bool) -> Void, reset: @escaping () -> Void) {
        self.selectTheme = selectTheme
        self.selectMode = selectMode
        self.setFalling = setFalling
        self.setBranches = setBranches
        self.reset = reset
    }
}

private enum RealGramThemesSection: Int32 {
    case seasons
    case themes
    case mode
    case reset
}

private enum RealGramThemesEntry: ItemListNodeEntry {
    case hero(RealGramHero)
    case seasonsHeader(String)
    case falling(String, Bool)
    case branches(String, Bool)
    case seasonsFooter(String)
    case themesHeader(String)
    case theme(Int32, String, String, Bool)
    case themesFooter(String)
    case modeHeader(String)
    case mode(Int32, String, Bool)
    case reset(String)
    case resetFooter(String)

    var section: ItemListSectionId {
        switch self {
        case .hero, .seasonsHeader, .falling, .branches, .seasonsFooter:
            return RealGramThemesSection.seasons.rawValue
        case let .theme(index, _, _, _):
            return (RealGramTheme.all[Int(index)].season == nil ? RealGramThemesSection.themes : RealGramThemesSection.seasons).rawValue
        case .themesHeader, .themesFooter:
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
        case .seasonsHeader:
            return 0
        case let .theme(index, _, _, _):
            return (RealGramTheme.all[Int(index)].season == nil ? 51 : 1) + index
        case .falling:
            return 47
        case .branches:
            return 48
        case .seasonsFooter:
            return 49
        case .themesHeader:
            return 50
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
        case let .seasonsHeader(text), let .themesHeader(text), let .modeHeader(text):
            return ItemListSectionHeaderItem(presentationData: presentationData, text: text, sectionId: self.section)
        case let .seasonsFooter(text), let .themesFooter(text), let .resetFooter(text):
            return ItemListTextItem(presentationData: presentationData, text: .plain(text), sectionId: self.section)
        case let .falling(title, value):
            return ItemListSwitchItem(presentationData: presentationData, systemStyle: .glass, title: title, value: value, sectionId: self.section, style: .blocks, updated: { value in
                arguments.setFalling(value)
            })
        case let .branches(title, value):
            return ItemListSwitchItem(presentationData: presentationData, systemStyle: .glass, title: title, value: value, sectionId: self.section, style: .blocks, updated: { value in
                arguments.setBranches(value)
            })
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
    entries.append(.seasonsHeader(t("ЖИВЫЕ ТЕМЫ", "LIVE THEMES")))
    for (index, theme) in RealGramTheme.all.enumerated() where theme.season != nil {
        entries.append(.theme(Int32(index), theme.id, theme.name(presentationData), theme.id == themeId))
    }
    entries.append(.falling(t("Лепестки, снег и листья", "Petals, Snow and Leaves"), RealGramSeasonSettings.isFalling))
    entries.append(.branches(t("Ветки по краям", "Branches Along the Edges"), RealGramSeasonSettings.hasBranches))
    entries.append(.seasonsFooter(t("Лепестки сакуры, снег или осенние листья летят поверх всего приложения, по краям ветки. Нажатиям они не мешают. В режиме энергосбережения и с «Уменьшением движения» ничего не падает.", "Cherry petals, snow or autumn leaves fall over the whole app, with branches along its edges. They never get in the way of a tap. Nothing falls in Low Power Mode or with Reduce Motion.")))
    entries.append(.themesHeader(t("ФИРМЕННЫЕ ТЕМЫ", "REALGRAM THEMES")))
    for (index, theme) in RealGramTheme.all.enumerated() where theme.season == nil {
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
    }, setFalling: { value in
        RealGramSeasonSettings.isFalling = value
        choice.set(RealGramThemesState.current)
    }, setBranches: { value in
        RealGramSeasonSettings.hasBranches = value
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
