import UIKit

final class PhoneSceneDelegate: UIResponder, UIWindowSceneDelegate {
    var window: UIWindow?

    func scene(
        _ scene: UIScene,
        willConnectTo session: UISceneSession,
        options connectionOptions: UIScene.ConnectionOptions
    ) {
        guard let windowScene = scene as? UIWindowScene else { return }
        let win = UIWindow(windowScene: windowScene)
        let nav = UINavigationController(rootViewController: PhoneSettingsViewController())
        win.rootViewController = nav
        win.makeKeyAndVisible()
        self.window = win

        if let activity = connectionOptions.userActivities.first {
            handleUserActivity(activity)
        }
        if let urlCtx = connectionOptions.urlContexts.first {
            handleIncomingURL(urlCtx.url)
        }
    }

    func sceneDidBecomeActive(_ scene: UIScene) {
        CarPlayVoiceBridge.shared.checkPendingTriggerIfNeeded()
    }

    func scene(_ scene: UIScene, openURLContexts URLContexts: Set<UIOpenURLContext>) {
        if let url = URLContexts.first?.url {
            handleIncomingURL(url)
        }
    }

    private func handleIncomingURL(_ url: URL) {
        if url.scheme?.lowercased() == "luxcar", url.host?.lowercased() == "voice" {
            CarPlayVoiceBridge.shared.triggerVoiceFromCarPlay()
        }
    }

    func scene(_ scene: UIScene, continue userActivity: NSUserActivity) {
        handleUserActivity(userActivity)
    }

    private func handleUserActivity(_ activity: NSUserActivity) {
        NotificationCenter.default.post(
            name: Notification.Name("LuxCarSiriActivityReceived"),
            object: activity.activityType
        )
    }
}
