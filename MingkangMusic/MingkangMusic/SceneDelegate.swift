import UIKit

final class SceneDelegate: UIResponder, UIWindowSceneDelegate {
    var window: UIWindow?

    func scene(_ scene: UIScene, willConnectTo session: UISceneSession,
               options connectionOptions: UIScene.ConnectionOptions) {
        guard let ws = scene as? UIWindowScene else { return }
        let win = UIWindow(windowScene: ws)
        win.overrideUserInterfaceStyle = .light
        win.backgroundColor = .page
        win.rootViewController = NavController(rootViewController: MainViewController())
        window = win
        win.makeKeyAndVisible()
    }
}

/// Navigation controller with the system bar hidden; pushed pages bring their own back button,
/// and the edge-swipe back gesture stays available.
final class NavController: UINavigationController, UIGestureRecognizerDelegate, UINavigationControllerDelegate {
    override func viewDidLoad() {
        super.viewDidLoad()
        setNavigationBarHidden(true, animated: false)
        delegate = self
        interactivePopGestureRecognizer?.delegate = self
        interactivePopGestureRecognizer?.isEnabled = true
    }

    /// 隐藏系统导航栏后，转场进行中再触发侧滑会卡死：推入动画期间先关掉手势，转场结束再打开。
    override func pushViewController(_ viewController: UIViewController, animated: Bool) {
        if animated { interactivePopGestureRecognizer?.isEnabled = false }
        super.pushViewController(viewController, animated: animated)
    }

    func navigationController(_ navigationController: UINavigationController, didShow viewController: UIViewController, animated: Bool) {
        interactivePopGestureRecognizer?.isEnabled = navigationController.viewControllers.count > 1
    }

    override var preferredStatusBarStyle: UIStatusBarStyle { .darkContent }
    override var childForStatusBarStyle: UIViewController? { topViewController }

    func gestureRecognizerShouldBegin(_ gestureRecognizer: UIGestureRecognizer) -> Bool {
        return viewControllers.count > 1 && transitionCoordinator == nil
    }
}
