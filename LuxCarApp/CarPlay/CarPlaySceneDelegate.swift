import CarPlay
import UIKit

final class CarPlaySceneDelegate: UIResponder, CPTemplateApplicationSceneDelegate {
    private var interfaceController: CPInterfaceController?
    private var carWindow: CPWindow?
    private var dashboardVC: SplitDashboardViewController?

    func templateApplicationScene(
        _ templateApplicationScene: CPTemplateApplicationScene,
        didConnect interfaceController: CPInterfaceController,
        to window: CPWindow
    ) {
        self.interfaceController = interfaceController
        self.carWindow = window

        let vc = SplitDashboardViewController()
        self.dashboardVC = vc
        window.rootViewController = vc
        window.makeKeyAndVisible()
    }

    func templateApplicationScene(
        _ templateApplicationScene: CPTemplateApplicationScene,
        didDisconnect interfaceController: CPInterfaceController,
        from window: CPWindow
    ) {
        dashboardVC?.handleCarPlayDisconnect()
        dashboardVC = nil
        self.interfaceController = nil
        self.carWindow = nil
    }
}
