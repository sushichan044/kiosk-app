import UIKit

@main
final class KioskApp: UIResponder, UIApplicationDelegate {}

final class KioskScene: UIResponder, UIWindowSceneDelegate {
    var window: UIWindow?
    private let kiosk = KioskViewController()

    func scene(_ scene: UIScene, willConnectTo session: UISceneSession, options: UIScene.ConnectionOptions) {
        guard let windowScene = scene as? UIWindowScene else { return }
        let window = UIWindow(windowScene: windowScene)
        window.rootViewController = kiosk
        self.window = window
        window.makeKeyAndVisible()
    }

    func sceneDidBecomeActive(_ scene: UIScene) {
        UIApplication.shared.isIdleTimerDisabled = true
        kiosk.setActive(true)
    }

    func sceneWillResignActive(_ scene: UIScene) {
        UIApplication.shared.isIdleTimerDisabled = false
        kiosk.setActive(false)
    }
}
