import UIKit
import AVFoundation
import Intents

@main
final class AppDelegate: UIResponder, UIApplicationDelegate {

    func application(_ application: UIApplication,
                     didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]?) -> Bool {
        // Playback keeps running in the background (Info.plist has UIBackgroundModes: audio).
        AudioSessionSetup.configure()
        // Touch the singletons early so state is loaded and lock-screen commands are registered.
        _ = Store.shared
        _ = Player.shared
        // 让系统知道这个 App 是「听音乐」的地方：Siri 说「播放一些音乐」时会把它算进候选。
        // 资料库数量取本地收藏 + 最近播放的条数，没有付费订阅。
        let ctx = INMediaUserContext()
        ctx.numberOfLibraryItems = Store.shared.state.favorites.count + Store.shared.state.recent.count
        ctx.subscriptionStatus = .unknown
        ctx.becomeCurrent()
        return true
    }

    /// Siri / 快捷指令的媒体意图在 App 内直接处理（iOS 14+，不需要 Intents 扩展）。
    /// Info.plist 的 INIntentsSupported 已声明 INPlayMediaIntent，系统才会问到这里。
    func application(_ application: UIApplication, handlerFor intent: INIntent) -> Any? {
        if intent is INPlayMediaIntent { return SiriMediaHandler() }
        return nil
    }

    func application(_ application: UIApplication,
                     configurationForConnecting connectingSceneSession: UISceneSession,
                     options: UIScene.ConnectionOptions) -> UISceneConfiguration {
        let cfg = UISceneConfiguration(name: "Default Configuration", sessionRole: connectingSceneSession.role)
        cfg.delegateClass = SceneDelegate.self
        return cfg
    }
}
