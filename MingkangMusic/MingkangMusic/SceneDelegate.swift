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

    func sceneDidBecomeActive(_ scene: UIScene) {
        // 回到应用内：不清空 / 不注销 Now Playing，只切换为「前台暂停态」发布（速率 0），
        // 既让 App 内灵动岛不常驻正在播放卡片，又保留系统对「本 App 是 Now Playing App」的归属，
        // 保证之后在 App 外点击灵动岛 / 锁屏卡片能回到本 App。
        Player.shared.setNowPlayingVisible(false)
        // 自动清理 15 天以上没有播放过的歌曲缓存，已下载歌曲不受影响
        CacheManager.shared.autoCleanExpiredIfNeeded(playingPath: Player.shared.currentLocalPlaybackPath)
        // 后台 / 锁屏期间暂停了播放页背景模糊与迷你播放器刷新，回到前台统一补齐
        DispatchQueue.main.async {
            NotificationCenter.default.post(name: .playerState, object: nil)
        }
    }

    func sceneWillResignActive(_ scene: UIScene) {
        // 即将离开 App（锁屏 / 控制中心 / 切换多任务）：立即按真实播放状态完整发布媒体信息，
        // 系统把本 App 作为 Now Playing App，锁屏 / 灵动岛卡片可点击打开 App。
        Player.shared.setNowPlayingVisible(true)
    }

    func sceneDidEnterBackground(_ scene: UIScene) {
        // 再次确认发布（幂等）：退出应用 / 锁屏后锁屏、控制中心、灵动岛显示媒体卡片，
        // 在 App 外点击灵动岛 / 锁屏卡片即可回到本 App。
        Player.shared.setNowPlayingVisible(true)
        // 状态写入是防抖异步的，退到后台时立即落盘
        Store.shared.flush()
    }
}

/// Navigation controller with the system bar hidden; pushed pages bring their own back button,
/// and the edge-swipe back gesture stays available.
final class NavController: UINavigationController, UIGestureRecognizerDelegate, UINavigationControllerDelegate {
    private let configuredScrollViews = NSHashTable<UIScrollView>.weakObjects()

    override func viewDidLoad() {
        super.viewDidLoad()
        // 播放页展开 / 收起时首页会缩放露出后面，这里给导航容器铺上同款页面底色，避免露出黑边
        view.backgroundColor = .page
        setNavigationBarHidden(true, animated: false)
        delegate = self
        interactivePopGestureRecognizer?.delegate = self
        interactivePopGestureRecognizer?.isEnabled = true
    }

    override func viewDidAppear(_ animated: Bool) {
        super.viewDidAppear(animated)
        syncPopGesture()
    }

    /// 不再在 push 时粗暴把手势关掉：转场是否可开始交给 gestureRecognizerShouldBegin 判断，
    /// 避免某些路径下 didShow 没及时回调导致侧滑永久失效。
    func navigationController(_ navigationController: UINavigationController, didShow viewController: UIViewController, animated: Bool) {
        syncPopGesture()
        if navigationController.viewControllers.count > 1 {
            yieldScrollGestures(in: viewController.view)
        }
    }

    private func syncPopGesture() {
        guard let g = interactivePopGestureRecognizer else { return }
        // 只在非根页面开启；根页面交给主界面自己的页内返回手势
        g.isEnabled = viewControllers.count > 1
    }

    /// 页面出现后，让它里面的滚动视图把左边缘手势优先让给系统侧滑返回。
    /// 屏幕边缘上侧滑时返回手势优先；其余区域的上下滚动不受影响。
    private func yieldScrollGestures(in view: UIView?) {
        guard let view = view, let pop = interactivePopGestureRecognizer else { return }
        for scroll in scrollViews(in: view) where !configuredScrollViews.contains(scroll) {
            configuredScrollViews.add(scroll)
            scroll.panGestureRecognizer.require(toFail: pop)
        }
    }

    /// 只收集最外层的滚动视图（本身是滚动视图就不再往子视图找）。
    private func scrollViews(in view: UIView) -> [UIScrollView] {
        if let s = view as? UIScrollView { return [s] }
        var result: [UIScrollView] = []
        for sub in view.subviews {
            result.append(contentsOf: scrollViews(in: sub))
        }
        return result
    }

    override var preferredStatusBarStyle: UIStatusBarStyle { .darkContent }
    override var childForStatusBarStyle: UIViewController? { topViewController }

    func gestureRecognizerShouldBegin(_ gestureRecognizer: UIGestureRecognizer) -> Bool {
        guard gestureRecognizer === interactivePopGestureRecognizer else { return true }
        // 转场中（push / 已有侧滑）不再响应，防止导航栈卡死
        return viewControllers.count > 1 && transitionCoordinator == nil
    }
}
