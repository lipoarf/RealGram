import ComponentFlow
import RealGramCore
import RealGramEffectsUI
import UIKit

// Shows the pickers on a screen of the size asked for, for a screenshot:
// round <width> <height> <keyboard> <dark|light> <mask> <voice>, or voice <width> 0 0 <dark|light> none <voice>.
private struct Scene {
    var isRound: Bool
    var size: CGSize
    var keyboard: CGFloat
    var isDark: Bool
    var mask: RealGramFaceMask
    var voice: RealGramVoiceEffect

    init() {
        let words = Array(CommandLine.arguments.dropFirst())
        let word: (Int, String) -> String = { index, fallback in
            return index < words.count ? words[index] : fallback
        }
        self.isRound = word(0, "round") == "round"
        self.size = CGSize(width: Double(word(1, "402")) ?? 402.0, height: Double(word(2, "874")) ?? 874.0)
        self.keyboard = Double(word(3, "0")).map { CGFloat($0) } ?? 0.0
        self.isDark = word(4, "dark") == "dark"
        self.mask = RealGramFaceMask(rawValue: word(5, "none")) ?? RealGramFaceMask.none
        self.voice = RealGramVoiceEffect(rawValue: word(6, "none")) ?? RealGramVoiceEffect.none
    }
}

private final class ViewController: UIViewController {
    override var prefersStatusBarHidden: Bool {
        return true
    }

    override func viewDidLoad() {
        super.viewDidLoad()

        let scene = Scene()
        let appearance = RealGramEffectsAppearance(isDark: scene.isDark, foreground: scene.isDark ? .white : UIColor(white: 0.1, alpha: 1.0))
        self.view.backgroundColor = .gray

        let screen = UIView(frame: CGRect(origin: CGPoint(), size: scene.isRound ? scene.size : CGSize(width: scene.size.width, height: 200.0)))
        screen.clipsToBounds = true
        self.view.addSubview(screen)
        let backdrop = CAGradientLayer()
        backdrop.frame = screen.bounds
        backdrop.colors = (scene.isDark ? [UIColor(red: 0.10, green: 0.13, blue: 0.20, alpha: 1.0), UIColor(red: 0.05, green: 0.06, blue: 0.10, alpha: 1.0)] : [UIColor(red: 0.80, green: 0.88, blue: 0.80, alpha: 1.0), UIColor(red: 0.67, green: 0.80, blue: 0.78, alpha: 1.0)]).map { $0.cgColor }
        screen.layer.addSublayer(backdrop)

        if !scene.isRound {
            let panel = UIView(frame: CGRect(x: 8.0, y: 140.0, width: scene.size.width - 64.0, height: 40.0))
            panel.backgroundColor = UIColor(white: scene.isDark ? 0.18 : 1.0, alpha: 1.0)
            panel.layer.cornerRadius = 20.0
            screen.addSubview(panel)
            let microphone = UIView(frame: CGRect(x: scene.size.width - 82.0, y: 110.0, width: 100.0, height: 100.0))
            microphone.backgroundColor = UIColor(red: 0.0, green: 0.48, blue: 1.0, alpha: 1.0)
            microphone.layer.cornerRadius = 50.0
            screen.addSubview(microphone)
            let strip = RealGramVoiceStrip(voice: scene.voice, isRussian: true)
            strip.frame = CGRect(x: 8.0, y: 92.0, width: scene.size.width - 8.0 - 74.0, height: 40.0)
            screen.addSubview(strip)
            strip.update(size: strip.bounds.size, style: .row, alignment: .leading, appearance: appearance, transition: .immediate)
            return
        }

        let isHomeButton = scene.size.height < 700.0
        let panelTop = scene.size.height - (scene.keyboard > 0.0 ? scene.keyboard + 52.0 : (isHomeButton ? 42.0 : 76.0))
        let side = min(369.0, scene.size.width - 24.0)
        let status: CGFloat = isHomeButton ? 20.0 : 59.0
        let circleFrame = CGRect(x: (scene.size.width - side) / 2.0, y: max(status, (scene.size.height - scene.keyboard) * 0.4 - side / 2.0), width: side, height: side)
        let circle = UIView(frame: circleFrame)
        circle.backgroundColor = UIColor(red: 0.42, green: 0.36, blue: 0.33, alpha: 1.0)
        circle.layer.cornerRadius = side / 2.0
        screen.addSubview(circle)

        let container = CGSize(width: scene.size.width, height: panelTop)
        let sideInset: CGFloat = scene.keyboard > 0.0 ? 8.0 : 26.0
        for x in [sideInset, sideInset + 51.0] {
            let button = UIView(frame: CGRect(x: x, y: container.height - 48.0, width: 40.0, height: 40.0))
            button.backgroundColor = UIColor(white: scene.isDark ? 0.25 : 1.0, alpha: 1.0)
            button.layer.cornerRadius = 20.0
            screen.addSubview(button)
        }
        let trailing = UIView(frame: CGRect(x: container.width - sideInset - 40.0, y: container.height - 150.0, width: 40.0, height: 142.0))
        trailing.backgroundColor = UIColor(white: scene.isDark ? 0.25 : 1.0, alpha: 0.6)
        trailing.layer.cornerRadius = 20.0
        screen.addSubview(trailing)
        let panel = UIView(frame: CGRect(x: 0.0, y: panelTop, width: container.width, height: scene.size.height - panelTop))
        panel.backgroundColor = UIColor(white: scene.isDark ? 0.12 : 0.93, alpha: 1.0)
        screen.addSubview(panel)

        let layout = videoMessageCameraEffectsLayout(containerSize: container, previewFrame: circleFrame, safeInsets: UIEdgeInsets(), controlsMaxX: sideInset + 91.0, offersMasks: true, offersVoices: true)
        if let masks = layout.masks {
            let carousel = RealGramMaskCarousel(mask: scene.mask, isRussian: true, icon: { mask in
                guard let path = Bundle.main.path(forResource: "mask-\(mask.rawValue)@3x", ofType: "png"), let data = FileManager.default.contents(atPath: path) else {
                    return nil
                }
                return UIImage(data: data, scale: 3.0)
            })
            carousel.frame = masks.frame
            screen.addSubview(carousel)
            carousel.update(size: masks.frame.size, side: masks.side, showsTitle: masks.showsTitle, appearance: appearance)
        }
        if let voices = layout.voices {
            let strip = RealGramVoiceStrip(voice: scene.voice, isRussian: true)
            strip.frame = voices.frame
            screen.addSubview(strip)
            strip.update(size: voices.frame.size, style: voices.isRow ? .row : .button, alignment: voices.isCentered ? .center : .leading, appearance: appearance, transition: .immediate)
        }
    }
}

final class SceneDelegate: UIResponder, UIWindowSceneDelegate {
    var window: UIWindow?

    func scene(_ scene: UIScene, willConnectTo session: UISceneSession, options connectionOptions: UIScene.ConnectionOptions) {
        guard let scene = scene as? UIWindowScene else {
            return
        }
        let window = UIWindow(windowScene: scene)
        window.rootViewController = ViewController()
        window.makeKeyAndVisible()
        self.window = window
    }
}

final class AppDelegate: UIResponder, UIApplicationDelegate {
    func application(_ application: UIApplication, configurationForConnecting connectingSceneSession: UISceneSession, options: UIScene.ConnectionOptions) -> UISceneConfiguration {
        let configuration = UISceneConfiguration(name: nil, sessionRole: connectingSceneSession.role)
        configuration.delegateClass = SceneDelegate.self
        return configuration
    }
}

UIApplicationMain(CommandLine.argc, CommandLine.unsafeArgv, nil, NSStringFromClass(AppDelegate.self))
