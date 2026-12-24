import RealGramSeasons
import UIKit

// A made-up chat list and chat with a season over them, for a screenshot: <sakura|winter|autumn> <dark|light> <list|chat>.
private let words = Array(CommandLine.arguments.dropFirst())
private let season = RealGramSeason(rawValue: words.first ?? "") ?? .sakura
private let isDark = words.count > 1 && words[1] == "dark"
private let isChat = words.count > 2 && words[2] == "chat"

private final class ViewController: UIViewController {
    private let seasonView = RealGramSeasonView()

    override func viewDidLoad() {
        super.viewDidLoad()

        let accents: [RealGramSeason: (UInt32, UInt32)] = [.sakura: (0xe0508f, 0xff7eb6), .winter: (0x2f7fd6, 0x7cc0ff), .autumn: (0xd9641e, 0xffa04d)]
        let backs: [RealGramSeason: (UInt32, UInt32)] = [.sakura: (0xffc7dd, 0x2a0c1c), .winter: (0xc4ddf7, 0x0a1a30), .autumn: (0xf8d6a6, 0x241207)]
        func color(_ value: UInt32) -> UIColor {
            return UIColor(red: CGFloat((value >> 16) & 0xff) / 255.0, green: CGFloat((value >> 8) & 0xff) / 255.0, blue: CGFloat(value & 0xff) / 255.0, alpha: 1.0)
        }
        let accent = color(isDark ? accents[season]!.1 : accents[season]!.0)
        let text: UIColor = isDark ? .white : .black
        self.view.backgroundColor = isChat ? color(isDark ? backs[season]!.1 : backs[season]!.0) : (isDark ? UIColor(white: 0.06, alpha: 1.0) : .white)

        let width = UIScreen.main.bounds.width
        for index in 0 ..< 10 {
            let y = 130.0 + CGFloat(index) * 74.0
            if isChat {
                let isOwn = index % 3 == 1
                let bubble = UILabel(frame: CGRect(x: isOwn ? width - 232.0 : 12.0, y: y, width: 220.0, height: 40.0))
                bubble.text = isOwn ? "  Думаю, к семи освобожусь" : "  Привет! Ты во сколько?"
                bubble.textColor = isOwn ? .white : text
                bubble.backgroundColor = isOwn ? accent : (isDark ? UIColor(white: 0.16, alpha: 1.0) : .white)
                bubble.layer.cornerRadius = 18.0
                bubble.clipsToBounds = true
                self.view.addSubview(bubble)
            } else {
                let avatar = UIView(frame: CGRect(x: 12.0, y: y, width: 60.0, height: 60.0))
                avatar.backgroundColor = UIColor(hue: CGFloat(index) / 10.0, saturation: 0.55, brightness: 0.9, alpha: 1.0)
                avatar.layer.cornerRadius = 30.0
                self.view.addSubview(avatar)
                for (line, content) in ["Аня", "Хорошо, тогда договорились"].enumerated() {
                    let label = UILabel(frame: CGRect(x: 84.0, y: y + 8.0 + CGFloat(line) * 22.0, width: 240.0, height: 22.0))
                    label.text = content
                    label.font = line == 0 ? .boldSystemFont(ofSize: 17.0) : .systemFont(ofSize: 15.0)
                    label.textColor = line == 0 ? text : .gray
                    self.view.addSubview(label)
                }
                let time = UILabel(frame: CGRect(x: width - 62.0, y: y + 8.0, width: 50.0, height: 20.0))
                time.text = "12:4\(index)"
                time.font = .systemFont(ofSize: 14.0)
                time.textColor = accent
                time.textAlignment = .right
                self.view.addSubview(time)
            }
        }
        self.view.addSubview(self.seasonView)
        self.seasonView.update(RealGramSeasonView.Content(season: season, isFalling: true, hasBranches: true, isMoving: true))
    }

    override func viewDidLayoutSubviews() {
        super.viewDidLayoutSubviews()

        self.seasonView.frame = self.view.bounds
    }
}

private final class SceneDelegate: UIResponder, UIWindowSceneDelegate {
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

private final class AppDelegate: UIResponder, UIApplicationDelegate {
    func application(_ application: UIApplication, configurationForConnecting connectingSceneSession: UISceneSession, options: UIScene.ConnectionOptions) -> UISceneConfiguration {
        let configuration = UISceneConfiguration(name: nil, sessionRole: connectingSceneSession.role)
        configuration.delegateClass = SceneDelegate.self
        return configuration
    }
}

UIApplicationMain(CommandLine.argc, CommandLine.unsafeArgv, nil, NSStringFromClass(AppDelegate.self))
