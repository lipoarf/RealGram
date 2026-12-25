import UIKit

// A small app to learn whether a phone can run RealGram's assistant by itself: downloads a language model, puts Russian
// commands to it, and writes down the answers, the speed and the memory.

final class AppDelegate: UIResponder, UIApplicationDelegate {
    func application(_ application: UIApplication, didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]?) -> Bool {
        if let model = ProcessInfo.processInfo.environment["PROBE_CHECK"] {
            // In a simulator: a few questions on the processor.
            Task.detached(operation: {
                do {
                    let _ = try await examine(model: model, backend: .cpu(), isShort: true, progress: { _ in })
                    print("CHECK FINISHED")
                } catch let error {
                    print("CHECK FAILED: \(error)")
                }
                exit(0)
            })
        }
        return true
    }

    func application(_ application: UIApplication, configurationForConnecting session: UISceneSession, options: UIScene.ConnectionOptions) -> UISceneConfiguration {
        let configuration = UISceneConfiguration(name: nil, sessionRole: session.role)
        configuration.delegateClass = SceneDelegate.self
        return configuration
    }

    func application(_ application: UIApplication, handleEventsForBackgroundURLSession identifier: String, completionHandler: @escaping () -> Void) {
        ModelFile.shared.backgroundCompletion = completionHandler
        ModelFile.shared.restore()
    }

    func applicationWillTerminate(_ application: UIApplication) {
        Journal.shared.step = nil
        Journal.shared.add("приложение закрыто")
    }
}

final class SceneDelegate: UIResponder, UIWindowSceneDelegate {
    var window: UIWindow?

    func scene(_ scene: UIScene, willConnectTo session: UISceneSession, options connectionOptions: UIScene.ConnectionOptions) {
        guard let scene = scene as? UIWindowScene else {
            return
        }
        let window = UIWindow(windowScene: scene)
        window.rootViewController = ProbeController()
        window.makeKeyAndVisible()
        self.window = window
    }

    func sceneDidEnterBackground(_ scene: UIScene) {
        Journal.shared.add("приложение свёрнуто")
    }
}

UIApplicationMain(CommandLine.argc, CommandLine.unsafeArgv, nil, NSStringFromClass(AppDelegate.self))
