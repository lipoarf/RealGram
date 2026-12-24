import Foundation
import UIKit
import Display
import SwiftSignalKit
import TelegramCore
import TelegramPresentationData
import TelegramUIPreferences
import AccountContext
import RealGramSeasons

/// What of a season theme the user wants to see over the app.
enum RealGramSeasonSettings {
    static let didChangeNotification = Notification.Name("RealGramSeasonSettingsDidChange")

    private static let fallingOffKey = "realgram.season.fallingOff"
    private static let branchesOffKey = "realgram.season.branchesOff"

    static var isFalling: Bool {
        get {
            return !UserDefaults.standard.bool(forKey: RealGramSeasonSettings.fallingOffKey)
        }
        set {
            UserDefaults.standard.set(!newValue, forKey: RealGramSeasonSettings.fallingOffKey)
            NotificationCenter.default.post(name: RealGramSeasonSettings.didChangeNotification, object: nil)
        }
    }

    static var hasBranches: Bool {
        get {
            return !UserDefaults.standard.bool(forKey: RealGramSeasonSettings.branchesOffKey)
        }
        set {
            UserDefaults.standard.set(!newValue, forKey: RealGramSeasonSettings.branchesOffKey)
            NotificationCenter.default.post(name: RealGramSeasonSettings.didChangeNotification, object: nil)
        }
    }
}

/// Puts the chosen theme's season over the app: above every screen, below what is presented over them (menus, alerts,
/// photos and videos, the passcode). It follows the theme that really shows, so a theme changed in Telegram's own
/// Appearance takes its petals away too. Nothing falls with Reduce Motion or in Low Power Mode. Main queue only.
public final class RealGramSeasonOverlay {
    public static let shared = RealGramSeasonOverlay()

    private var view: RealGramSeasonView?
    private let disposable = MetaDisposable()

    private init() {
    }

    /// Called for every account; the window and the theme are the same for all of them.
    public func start(context: AccountContext) {
        guard self.view == nil, let window = context.sharedContext.mainWindow else {
            return
        }
        let view = RealGramSeasonView()
        self.view = view
        let container = window.hostView.containerView
        if let root = window.viewController?.view, root.superview === container {
            container.insertSubview(view, aboveSubview: root)
        } else {
            // The window puts its root at the very bottom, below this.
            container.insertSubview(view, at: 0)
        }
        view.translatesAutoresizingMaskIntoConstraints = false
        NSLayoutConstraint.activate([
            view.leadingAnchor.constraint(equalTo: container.leadingAnchor),
            view.trailingAnchor.constraint(equalTo: container.trailingAnchor),
            view.topAnchor.constraint(equalTo: container.topAnchor),
            view.bottomAnchor.constraint(equalTo: container.bottomAnchor)
        ])

        let theme = combineLatest(queue: .mainQueue(),
            context.sharedContext.presentationData,
            context.sharedContext.accountManager.sharedData(keys: Set([ApplicationSpecificSharedDataKeys.presentationThemeSettings]))
        )
        |> map { presentationData, sharedData -> RealGramSeason? in
            let settings = sharedData.entries[ApplicationSpecificSharedDataKeys.presentationThemeSettings]?.get(PresentationThemeSettings.self) ?? PresentationThemeSettings.defaultSettings
            return RealGramTheme.shown(settings: settings, isDark: presentationData.theme.overallDarkAppearance)?.season
        }
        |> distinctUntilChanged
        self.disposable.set(combineLatest(queue: .mainQueue(),
            theme,
            realGramChanges(RealGramSeasonSettings.didChangeNotification),
            realGramChanges(UIAccessibility.reduceMotionStatusDidChangeNotification),
            realGramChanges(Notification.Name.NSProcessInfoPowerStateDidChange)
        ).startStrict(next: { [weak self] season, _, _, _ in
            let isMoving = !UIAccessibility.isReduceMotionEnabled && !ProcessInfo.processInfo.isLowPowerModeEnabled
            self?.view?.update(RealGramSeasonView.Content(season: season, isFalling: RealGramSeasonSettings.isFalling && isMoving, hasBranches: RealGramSeasonSettings.hasBranches, isMoving: isMoving))
        }))
    }
}
