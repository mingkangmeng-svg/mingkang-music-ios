import Foundation
import UIKit
import AVFoundation
import AVKit
import MediaPlayer

/// 音频会话统一配置。
/// 使用 `.longFormAudio` 路由策略（音乐 / 播客 / 有声书这类长音频的标准做法）：
/// AirPlay 2 会使用更大的缓冲，网络抖动时不容易断断续续，选路也走系统统一的路由；
/// 若系统拒绝该策略（极少数情况），自动退回普通 playback，保证一定能出声。
enum AudioSessionSetup {
    private static var longFormUnsupported = false

    /// 只配置类别与长音频路由策略，不激活会话。
    /// 这样 App 启动时不会抢占其他应用正在播放的音频；真正播放在 `activate()` 里再激活。
    static func configure() {
        let session = AVAudioSession.sharedInstance()
        if !longFormUnsupported {
            if session.category != .playback || session.routeSharingPolicy != .longFormAudio {
                do {
                    try session.setCategory(.playback, mode: .default, policy: .longFormAudio, options: [])
                } catch {
                    longFormUnsupported = true
                    try? session.setCategory(.playback, mode: .default, options: [])
                }
            }
        } else if session.category != .playback {
            try? session.setCategory(.playback, mode: .default, options: [])
        }
    }

    /// 准备播放、接来电恢复或响应远程播放命令时调用：配置会话并激活。
    static func activate() {
        configure()
        try? AVAudioSession.sharedInstance().setActive(true)
    }
}

/// 播放引擎：AVPlayer 队列播放 + 后台播放 + 锁屏/控制中心控制。
///
/// 线程约定：整个类由 @MainActor 隔离，所有状态变更、通知、锁屏信息更新都在主线程完成。
///
/// 这是「点歌就闪退」的根因所在：
/// 旧实现里 `start()` 用 `Task { await playCurrent() }` 启动播放，而 `playCurrent()`
/// 是一个 nonisolated 的 async 方法。Swift 会把 nonisolated async 方法调度到全局并发队列，
/// 于是 `Store` 写入、`.playerState` / `.libraryChanged` 通知、迷你播放器刷新（改 UIImageView、
/// 重建 stack view）全部跑到后台线程执行，UIKit 在后台线程被改 → EXC_BAD_ACCESS 闪退。
/// 现在把类整体标记为 @MainActor，网络等耗时操作在 await 时仍然会自动切到后台执行。
/// 锁屏 / AirPlay 封面内存缓存：
/// 提前为下一首准备好「已降采样、已转成不透明 sRGB 方形」的封面，切歌时锁屏能立刻换图，
/// 不用等网络和解码，避免展开封面时模糊背景长时间停在旧图后突然重建。
private enum ArtworkMemoryCache {
    final class Entry: @unchecked Sendable {
        let image: UIImage
        private let lock = NSLock()
        private var resizedCache: [Int: UIImage] = [:]
        private var jpegCache: Data?

        init(image: UIImage) {
            self.image = image
        }

        /// 已经编码好的 JPEG（不触发编码）：主线程只读这个，不会卡在 1024 大图编码上
        var jpegIfReady: Data? {
            lock.lock()
            defer { lock.unlock() }
            return jpegCache
        }

        /// 第一次用到时才编码并缓存（编码 1024 大图要几十毫秒，调用方应放在后台线程）
        var jpeg: Data? {
            lock.lock()
            if let hit = jpegCache { lock.unlock(); return hit }
            lock.unlock()
            let encoded = image.jpegData(compressionQuality: 0.85)
            lock.lock()
            jpegCache = encoded
            lock.unlock()
            return encoded
        }

        /// 按系统请求的尺寸返回缩放后的图：锁屏 / 控制中心在小尺寸展示时不必反复缩放整张 1024 大图，
        /// 也减少系统为模糊背景准备的大位图内存带宽；同一尺寸结果缓存复用，闭包可能在后台线程被调用。
        func image(forRequestedSize size: CGSize) -> UIImage {
            let sourceSide = max(image.size.width, image.size.height)
            let requested = max(size.width, size.height)
            guard requested > 0, sourceSide > 0 else { return image }
            let target = Int(min(sourceSide, max(64, ceil(requested * 3))))
            if target >= Int(sourceSide) { return image }
            lock.lock()
            if let hit = resizedCache[target] {
                lock.unlock()
                return hit
            }
            lock.unlock()
            let fmt = UIGraphicsImageRendererFormat()
            fmt.scale = 1
            fmt.opaque = true
            fmt.preferredRange = .standard
            let out = UIGraphicsImageRenderer(size: CGSize(width: target, height: target), format: fmt).image { _ in
                image.draw(in: CGRect(x: 0, y: 0, width: target, height: target))
            }
            lock.lock()
            if resizedCache.count > 8 { resizedCache.removeAll() }
            resizedCache[target] = out
            lock.unlock()
            return out
        }

        /// 系统在锁屏 / 控制中心 / AirPlay 请求封面时按需取合适尺寸，而不是每次都返回同一张 1024 大图。
        func makeArtwork() -> MPMediaItemArtwork {
            let fallback = image
            return MPMediaItemArtwork(boundsSize: fallback.size) { [weak self] requested in
                guard let self = self else { return fallback }
                return self.image(forRequestedSize: requested)
            }
        }
    }
    /// 缓存容器：不用 NSCache。
    /// NSCache 在后台 / 锁屏时会被系统的内存压力整体清空，结果就是锁屏切歌时下一首封面必然 miss，
    /// 又要重新走网络下载 + 解码 + JPEG 编码，表现为「锁屏封面迟迟不换」。
    /// 这里用强引用的 LRU，只按条数与总字节数淘汰，不受系统 purge 影响。
    final class LRU: @unchecked Sendable {
        private let lock = NSLock()
        private var map: [String: Entry] = [:]
        private var costs: [String: Int] = [:]
        private var order: [String] = []
        private var totalCost = 0
        let countLimit: Int
        let costLimit: Int

        init(countLimit: Int, costLimit: Int) {
            self.countLimit = countLimit
            self.costLimit = costLimit
        }

        func object(forKey key: String) -> Entry? {
            lock.lock()
            defer { lock.unlock() }
            guard let entry = map[key] else { return nil }
            if let i = order.firstIndex(of: key) { order.remove(at: i) }
            order.append(key)
            return entry
        }

        func setObject(_ entry: Entry, forKey key: String, cost: Int) {
            lock.lock()
            defer { lock.unlock() }
            if let old = costs[key] { totalCost -= old }
            map[key] = entry
            costs[key] = cost
            totalCost += cost
            if let i = order.firstIndex(of: key) { order.remove(at: i) }
            order.append(key)
            while order.count > countLimit || (totalCost > costLimit && order.count > 2) {
                let old = order.removeFirst()
                totalCost -= costs.removeValue(forKey: old) ?? 0
                map.removeValue(forKey: old)
            }
        }
    }
    static let shared = LRU(countLimit: 12, costLimit: 56 * 1024 * 1024)
}

@MainActor
final class Player {
    static let shared = Player()

    let av = AVPlayer()
    private(set) var queue: [Song] = []
    private(set) var index = -1

    private var statusObs: NSKeyValueObservation?
    private var timeControlObs: NSKeyValueObservation?
    private var endObs: NSObjectProtocol?
    private var failObs: NSObjectProtocol?
    private var interruptionObs: NSObjectProtocol?
    private var routeObs: NSObjectProtocol?
    private var favoritesObs: NSObjectProtocol?

    private var retried = false
    /// 播放失败后的降级阶段：0 原音质 → 1 极高 → 2 标准 → 3 放弃跳歌
    private var retryStage = 0
    private var consecutiveFailures = 0
    /// 切换播放音质后重新加载当前歌曲时，用来恢复进度与播放状态
    private var resumeAfterReload: (time: Double, active: Bool)?
    private var token = 0
    /// 随机模式的播放历史，「上一首」回到真正听过的上一首
    private var history: [Int] = []
    /// 已经决定好的下一首（随机模式也提前定下，预加载才能对上）
    private var plannedNext: Int?
    /// 预解析好的播放地址，切歌时直接用，省掉等接口的时间
    private var urlCache: [String: (url: String, at: Date)] = [:]
    private var artworkKey = ""
    /// 当前真正挂到 AVPlayer 上的歌曲 key：封面 / 路由元数据只写到对应播放项，避免切歌解析期间误改上一首
    private var attachedSongKey = ""
    private var artworkImage: UIImage?
    private var artworkTask: Task<Void, Never>?
    /// 播放地址解析 / 失败兜底下载任务：切歌时取消，未下完的无损 FLAC 不会继续占流量
    private var playTask: Task<Void, Never>?
    /// 当前封面的缓存条目：AirPlay 元数据要的 JPEG 由它按需编码并缓存，
    /// 主线程不再同步编码 1024 大图（那会明显卡住切歌与路由切换）
    private var artworkEntry: ArtworkMemoryCache.Entry?
    /// 交给系统的 MPMediaItemArtwork 实例按封面复用，避免每次刷新 nowPlayingInfo 都新建对象触发系统重新处理封面
    private var nowPlayingArtwork: MPMediaItemArtwork?
    private var nowPlayingArtworkKey = ""
    private var lastRepublish = Date.distantPast
    private var timeObs: Any?
    /// 多首歌的歌词内存缓存（最近播放过的歌切回来秒出）
    private var lyricCache: [String: [LyricLine]] = [:]
    private var lyricCacheOrder: [String] = []
    private var lyricInflight: [String: Task<[LyricLine], Never>] = [:]
    /// 当前播放歌曲的歌词，用来把「正在唱的那一句」同步到锁屏 / AirPlay / 车机
    private var nowLyricLines: [LyricLine] = []
    private var nowLyricText = ""
    /// 切歌后封面刚换上的过渡窗口（秒级时间戳）：这段时间内不把歌词行写进锁屏元数据，
    /// 否则系统正在生成新封面的模糊背景时又被整份 nowPlayingInfo（连带封面）刷新打断，背景过渡会卡顿。
    private var artworkLockUntil: TimeInterval = 0
    private var lyricPublishDeferred = false
    /// 是否允许向系统提交 Now Playing 信息（锁屏 / 控制中心 / 灵动岛来源）。
    /// 只在退到后台 / 锁屏时才发布；App 在前台时彻底注销 Now Playing 身份，
    /// 系统就不会在灵动岛里常驻媒体卡片（前台保留身份的话，灵动岛会在应用内一直显示）。
    private var publishNowPlaying = false
    /// 当前是否已经把 Now Playing 身份彻底注销。
    /// 前台每次切歌 / 歌词刷新 / 封面到达都会走到 updateNowPlaying，注销必须幂等，
    /// 否则会反复读写系统的 nowPlayingInfo（系统读回时会复制 / 规范化其中的对象，开销不小）。
    private var nowPlayingCleared = false
    /// 上一次真正写进 MPNowPlayingInfoCenter 的字典。
    /// 不再每次从系统读回来当基底：系统会复制 / 规范化其中的对象（尤其 MPMediaItemArtwork），
    /// 读回来再比较几乎永远「不相等」，导致每次刷新都整份重写、连带封面被系统重新处理，
    /// 锁屏封面与模糊背景反复重建，还会被系统节流，表现为「封面 / 歌词迟迟不更新」。
    private var publishedInfo: [String: Any] = [:]
    /// 当前歌词请求归属的歌曲，避免 attach / 切歌重复发起
    private var lyricSongKey = ""
    private var lyricLoadTask: Task<Void, Never>?

    /// 当前是否接着会把 Now Playing 信息显示出来的外部设备（AirPlay / 车机）。
    /// 这些接收端读的是 MPNowPlayingInfoCenter，而不是 AVPlayerItem.externalMetadata
    /// （音频走系统路由时 externalMetadata 根本不会送到接收端），所以只要接着它们，
    /// 即使 App 在前台也必须发布，否则接收端一直显示「未知音频」。
    private var hasExternalDisplayRoute: Bool {
        AVAudioSession.sharedInstance().currentRoute.outputs.contains { port in
            switch port.portType {
            case .airPlay, .carAudio:
                return true
            default:
                return false
            }
        }
    }

    /// 真正决定要不要发布完整信息：后台 / 锁屏，或者接着 AirPlay / 车机
    private var shouldPublishNowPlaying: Bool {
        publishNowPlaying || hasExternalDisplayRoute
    }

    private init() {
        av.volume = Float(max(0, min(1, Store.shared.state.settings.volume)))
        av.automaticallyWaitsToMinimizeStalling = true
        av.actionAtItemEnd = .pause
        // 纯音频播放不走“外部视频播放”：否则 Apple TV / 电视会切到系统自己的播放布局，
        // 而不是一比一镜像手机画面。歌名 / 歌手 / 封面 / 歌词改由 nowPlayingInfo 提供。
        av.allowsExternalPlayback = false
        timeObs = av.addPeriodicTimeObserver(forInterval: CMTime(seconds: 0.5, preferredTimescale: 600),
                                             queue: .main) { [weak self] _ in
            Task { @MainActor in self?.refreshLyricLine(force: false) }
        }
        setupRemoteCommands()
        observeNotifications()
        observeTimeControl()
    }

    // MARK: - 对外状态

    var currentSong: Song? {
        guard index >= 0, index < queue.count else { return nil }
        return queue[index]
    }

    var playing: Bool { av.timeControlStatus == .playing }

    /// 给界面用的「正在播（含缓冲中）」，避免缓冲瞬间播放/暂停图标来回跳。
    var isActive: Bool { av.timeControlStatus != .paused }

    /// 当前播放项对应的本地文件路径（清缓存时用来跳过正在播放的文件）
    var currentLocalPlaybackPath: String? {
        (av.currentItem?.asset as? AVURLAsset)?.url.path
    }

    var currentTime: Double {
        let s = av.currentTime().seconds
        return s.isFinite && s > 0 ? s : 0
    }

    var duration: Double {
        if let d = av.currentItem?.duration.seconds, d.isFinite, d > 0 { return d }
        if let song = currentSong, song.duration > 0 { return Double(song.duration) / 1000.0 }
        return 0
    }

    func setVolume(_ v: Double) {
        av.volume = Float(max(0, min(1, v)))
    }

    /// 确保音频会话可用（回到前台、被来电打断后重新播放都需要）。
    private func activateSession() {
        AudioSessionSetup.activate()
    }

    // MARK: - 通知 / 远程控制

    private func observeNotifications() {
        endObs = NotificationCenter.default.addObserver(forName: .AVPlayerItemDidPlayToEndTime,
                                                        object: nil, queue: .main) { [weak self] note in
            guard let self = self, let item = note.object as? AVPlayerItem else { return }
            Task { @MainActor in
                guard self.av.currentItem === item else { return }
                self.next(auto: true)
            }
        }

        failObs = NotificationCenter.default.addObserver(forName: .AVPlayerItemFailedToPlayToEndTime,
                                                         object: nil, queue: .main) { [weak self] note in
            guard let self = self, let item = note.object as? AVPlayerItem else { return }
            Task { @MainActor in
                guard self.av.currentItem === item else { return }
                self.handleFailure()
            }
        }

        interruptionObs = NotificationCenter.default.addObserver(forName: AVAudioSession.interruptionNotification,
                                                                 object: nil, queue: .main) { [weak self] note in
            guard let self = self,
                  let info = note.userInfo,
                  let raw = info[AVAudioSessionInterruptionTypeKey] as? UInt,
                  let type = AVAudioSession.InterruptionType(rawValue: raw) else { return }
            let optsRaw = info[AVAudioSessionInterruptionOptionKey] as? UInt ?? 0
            let shouldResume = AVAudioSession.InterruptionOptions(rawValue: optsRaw).contains(.shouldResume)
            Task { @MainActor in
                if type == .ended {
                    self.activateSession()
                    if shouldResume { self.av.play() }
                }
                self.postState()
            }
        }

        // 拔耳机自动暂停，避免突然外放；AirPlay 网络抖动掉线不算拔耳机，不能暂停本机播放。
        routeObs = NotificationCenter.default.addObserver(forName: AVAudioSession.routeChangeNotification,
                                                           object: nil, queue: .main) { [weak self] note in
            guard let self = self,
                  let info = note.userInfo,
                  let raw = info[AVAudioSessionRouteChangeReasonKey] as? UInt,
                  let reason = AVAudioSession.RouteChangeReason(rawValue: raw) else { return }
            let previous = info[AVAudioSessionRouteChangePreviousRouteKey] as? AVAudioSessionRouteDescription
            let previousPorts = previous?.outputs ?? []
            let wasAirPlay = previousPorts.contains { $0.portType == .airPlay }
            let wasPrivateOutput = previousPorts.contains { port in
                switch port.portType {
                case .headphones, .bluetoothA2DP, .bluetoothHFP, .bluetoothLE, .usbAudio:
                    return true
                default:
                    return false
                }
            }
            Task { @MainActor in
                if reason == .oldDeviceUnavailable {
                    // 只有上一个输出是耳机 / 蓝牙等私密设备时才暂停；AirPlay 断开继续用本机扬声器播放
                    if wasPrivateOutput && !wasAirPlay {
                        self.av.pause()
                        self.postState()
                    }
                }
                // 路由变化可能发生在 sceneDidBecomeActive 之后，所以这里要按「当前路由」重新决定：
                // 接着 AirPlay / 车机 → 必须立刻把歌名 / 封面 / 歌词发过去（接收端读的是 nowPlayingInfo，
                // 之前这里一律清空，AirPlay 端就长期停在「未知音频」）。
                // 没有外部显示设备且 App 在前台 → 注销身份，灵动岛不在应用内常驻。
                if self.shouldPublishNowPlaying {
                    // republishMetadata 内部会 force 写入；这里的 0.6 秒去重保留，
                    // 避免路由变化连发多条通知时反复重设元数据
                    self.republishMetadata()
                } else {
                    // 刚断开 AirPlay / 车机：前台不能留着上一轮发布的身份，否则灵动岛会一直显示
                    self.updateNowPlaying()
                }
            }
        }

        // App 内点 ♡ 收藏 / 取消收藏后，锁屏 / 控制中心 / 灵动岛上的收藏按钮要跟着变
        favoritesObs = NotificationCenter.default.addObserver(forName: .favoritesChanged,
                                                              object: nil, queue: .main) { [weak self] _ in
            Task { @MainActor in self?.syncLikeCommandState() }
        }
    }

    private func observeTimeControl() {
        timeControlObs = av.observe(\.timeControlStatus, options: [.new]) { [weak self] _, _ in
            guard let self = self else { return }
            Task { @MainActor in
                self.updateNowPlaying()
                self.postState()
            }
        }
    }

    private func setupRemoteCommands() {
        let cc = MPRemoteCommandCenter.shared()

        cc.playCommand.addTarget { [weak self] _ in
            guard let self = self else { return .commandFailed }
            Task { @MainActor in
                self.activateSession()
                self.av.play()
                self.postState()
            }
            return .success
        }
        cc.pauseCommand.addTarget { [weak self] _ in
            guard let self = self else { return .commandFailed }
            Task { @MainActor in
                self.av.pause()
                self.postState()
            }
            return .success
        }
        cc.togglePlayPauseCommand.addTarget { [weak self] _ in
            guard let self = self else { return .commandFailed }
            Task { @MainActor in
                if self.playing {
                    self.av.pause()
                } else {
                    self.activateSession()
                    self.av.play()
                }
                self.postState()
            }
            return .success
        }
        cc.nextTrackCommand.addTarget { [weak self] _ in
            guard let self = self else { return .commandFailed }
            Task { @MainActor in self.next(auto: false) }
            return .success
        }
        cc.previousTrackCommand.addTarget { [weak self] _ in
            guard let self = self else { return .commandFailed }
            Task { @MainActor in self.prev() }
            return .success
        }
        cc.changePlaybackPositionCommand.addTarget { [weak self] event in
            guard let e = event as? MPChangePlaybackPositionCommandEvent else { return .commandFailed }
            let position = e.positionTime
            guard let self = self else { return .commandFailed }
            Task { @MainActor in self.seek(to: position) }
            return .success
        }
        // 收藏按钮：锁屏 / 控制中心 / 灵动岛展开后的那排按钮里会出现一颗心。
        // isActive 决定它是「空心」还是「已收藏高亮」，切歌和收藏变化时都要同步一次。
        let like = cc.likeCommand
        like.localizedTitle = "收藏"
        like.localizedShortTitle = "收藏"
        like.addTarget { [weak self] _ in
            guard let self = self, self.currentSong != nil else { return .commandFailed }
            Task { @MainActor in self.toggleFavoriteFromRemote() }
            return .success
        }
        // 显式打开锁屏 / 控制中心 / 车机用到的命令，拖动锁屏进度条才会生效
        let commands: [MPRemoteCommand] = [cc.playCommand, cc.pauseCommand, cc.togglePlayPauseCommand,
                                           cc.nextTrackCommand, cc.previousTrackCommand,
                                           cc.changePlaybackPositionCommand, like]
        commands.forEach { $0.isEnabled = true }
        // 没接的命令明确关掉：系统才知道展开的卡片里不该出现「不喜欢 / 书签」这些按钮
        cc.dislikeCommand.isEnabled = false
        cc.bookmarkCommand.isEnabled = false
        cc.ratingCommand.isEnabled = false
        syncLikeCommandState()
        // 明确声明接收远程控制事件：这是成为「Now Playing App」的资格条件之一，
        // 点击灵动岛 / 锁屏标题能否激活 App 也依赖这个身份。
        UIApplication.shared.beginReceivingRemoteControlEvents()
    }

    /// 把当前歌曲的收藏状态同步给系统的收藏按钮（空心 / 高亮）。
    /// 没有在播放时不改，避免系统把上一首的高亮状态留在卡片上。
    private func syncLikeCommandState() {
        let like = MPRemoteCommandCenter.shared().likeCommand
        guard let song = currentSong else {
            if like.isActive { like.isActive = false }
            return
        }
        let on = Store.shared.isFav(song)
        if like.isActive != on { like.isActive = on }
    }

    /// 用户在锁屏 / 控制中心 / 灵动岛点了收藏：与 App 内点 ♡ 完全等价。
    private func toggleFavoriteFromRemote() {
        guard let song = currentSong else { return }
        let on = !Store.shared.isFav(song)
        Store.shared.setFavorite(song, on: on)
        // setFavorite 会发 .favoritesChanged，App 内列表与播放页的 ♥ 跟着刷新；
        // 这里再同步一次系统按钮状态（iOS 17.1+ 才有切换动画）。
        syncLikeCommandState()
        postState()
        if song.source == 0 && Store.shared.neteaseLoggedIn {
            let cookie = Store.shared.state.cookie
            Task { _ = try? await NeteaseAPI.likeSong(id: song.id, like: on, cookie: cookie) }
        }
    }

    private func postState() {
        NotificationCenter.default.post(name: .playerState, object: nil)
    }

    // MARK: - 队列控制

    func start(queue list: [Song], at startIndex: Int) {
        guard !list.isEmpty else { return }
        queue = list
        history.removeAll()
        plannedNext = nil
        index = max(0, min(startIndex, list.count - 1))
        retried = false; retryStage = 0
        consecutiveFailures = 0
        resumeAfterReload = nil
        schedulePlay()
    }

    private func schedulePlay() {
        playTask?.cancel()
        playTask = Task { [weak self] in
            guard let self = self else { return }
            await self.playCurrent()
        }
    }

    func playCurrent() async {
        guard let song = currentSong else { return }
        token += 1
        let myToken = token
        retried = false; retryStage = 0
        resumeAfterReload = nil

        activateSession()
        prepareNowPlaying(for: song)
        // 把「用户在听什么」告诉系统：系统据此学习收听习惯，积累多了就会在连上耳机、
        // 锁屏、控制中心主动建议「继续用我的音乐播放」。代码无法直接触发这个建议，只能靠捐赠。
        SiriMediaHandler.donatePlayback(song: song)
        Store.shared.addRecent(song)
        postOnMain(.libraryChanged)
        postState()

        let item = await makeItem(for: song)
        guard myToken == token, !Task.isCancelled else { return }
        guard let item = item else {
            postState()
            return
        }
        attach(item, for: song)
    }

    /// 换歌的第一时间就刷新锁屏 / 控制中心：先显示新歌歌名和歌手，并行去拉封面，不必等播放地址解析完。
    /// 注意：切歌时不再先把 nowPlayingInfo 里的封面清空——清空会让锁屏上已经展开的封面和毛玻璃背景
    /// 整个塌掉再重建，紧接着新封面到达又要重建一次，表现为展开封面后切歌背景变化卡顿。
    /// 现在保留旧封面，等新封面就绪后一次性替换；下一首封面已提前缓存在内存里，通常能立即换上新图。
    private func prepareNowPlaying(for song: Song) {
        nowLyricLines = []
        nowLyricText = ""
        lyricPublishDeferred = false
        if artworkKey != song.key + "|" + song.pic {
            artworkTask?.cancel()
            artworkTask = nil
            artworkKey = song.key + "|" + song.pic
            if let hit = ArtworkMemoryCache.shared.object(forKey: artworkKey) {
                artworkImage = hit.image
                artworkEntry = hit
                nowPlayingArtwork = hit.makeArtwork()
                nowPlayingArtworkKey = artworkKey
                // 新封面马上要交给系统做锁屏模糊背景，接下来约 0.4 秒内推迟歌词行刷新
                artworkLockUntil = ProcessInfo.processInfo.systemUptime + 0.4
            } else {
                artworkImage = nil
                artworkEntry = nil
                nowPlayingArtwork = nil
                nowPlayingArtworkKey = ""
            }
        }
        // 播放项还是上一首的，时长 / 进度直接按新歌的元数据写入，避免读到上一首的进度和时长后再覆盖
        let metaDuration = song.duration > 0 ? Double(song.duration) / 1000.0 : 0
        // force：切歌必须立刻把新歌名 / 歌手推给锁屏与 AirPlay 接收端
        updateNowPlaying(durationOverride: metaDuration, elapsedOverride: 0, force: true)
        // 换歌后系统收藏按钮的高亮状态要跟着换成新歌的收藏状态
        syncLikeCommandState()
        loadArtwork(for: song)
        // 歌词在换歌的第一时间就开始拉：以前要等 attach()（播放地址解析完，无损还要整首下载完）
        // 才开始请求，锁屏歌词因此经常晚几秒甚至几十秒才出现。
        loadNowPlayingLyrics(for: song)
    }

    private func makeItem(for song: Song, level: String? = nil) async -> AVPlayerItem? {
        if let local = Store.shared.localAudioPath(for: song) {
            return AVPlayerItem(url: URL(fileURLWithPath: local))
        }
        let lv = song.source == 1 ? "standard" : (level ?? Store.shared.state.settings.quality)
        // 命中播放缓存（无损落盘 / 之前流式失败兜底保存的）直接播本地文件
        if let cached = CacheManager.shared.cachedAudio(for: song, level: lv) {
            return AVPlayerItem(url: cached)
        }
        do {
            let ck = song.key + "|" + lv
            let urlString: String
            if let c = urlCache[ck], Date().timeIntervalSince(c.at) < 600 {
                urlString = c.url
                urlCache[ck] = nil   // 只用一次，失败重试时重新解析
            } else {
                urlString = try await Services.resolveUrl(for: song, level: level)
            }
            if Task.isCancelled { return nil }
            guard !urlString.isEmpty, let url = URL(string: urlString) else {
                Toast.show("这首歌暂时拿不到播放地址")
                return nil
            }
            // 无损 FLAC 文件大，AVPlayer 边下边播容易报「资源超出最大大小」：直接先落盘再播。
            // 波点现在和网易云一样走流式边下边播，流式失败时 handleFailure 会自动改成先下载再播
            if Services.trialKeys.remove(song.key) != nil {
                Toast.show("这首歌版权受限，仅能播放试听片段")
            }
            let isFlac = url.path.lowercased().hasSuffix(".flac")
            if isFlac || (song.source != 1 && lv == "lossless") {
                if CacheManager.shared.cachedAudio(for: song, level: lv) == nil {
                    Toast.show("正在缓冲无损音质…")
                }
                if let d = await makeDownloadedItem(for: song, level: lv, urlString: urlString) { return d }
            }
            let headers = HTTP.audioHeaders(for: urlString)
            let asset = AVURLAsset(url: url, options: ["AVURLAssetHTTPHeaderFieldsKey": headers])
            return AVPlayerItem(asset: asset)
        } catch is CancellationError {
            return nil
        } catch {
            if Task.isCancelled { return nil }
            Toast.show("无法播放：\(HTTP.friendlyMessage(error))")
            return nil
        }
    }

    /// AirPlay / 外部播放：接收端读的是 AVPlayerItem.externalMetadata，而不是锁屏的 nowPlayingInfo，
    /// 所以必须在播放项上带上歌名、歌手、专辑和封面，AirPlay 设备才会显示。
    private func metadataItems(for song: Song, artworkData: Data?) -> [AVMetadataItem] {
        func make(_ id: AVMetadataIdentifier, _ value: NSCopying & NSObjectProtocol) -> AVMetadataItem {
            let m = AVMutableMetadataItem()
            m.identifier = id
            m.value = value
            m.extendedLanguageTag = "und"
            return m
        }
        var items = [make(.commonIdentifierTitle, song.name as NSString),
                     make(.commonIdentifierArtist, (song.artist.isEmpty ? "未知歌手" : song.artist) as NSString)]
        if !song.album.isEmpty { items.append(make(.commonIdentifierAlbumName, song.album as NSString)) }
        if let data = artworkData {
            let m = AVMutableMetadataItem()
            m.identifier = .commonIdentifierArtwork
            m.value = data as NSData
            m.dataType = kCMMetadataBaseDataType_JPEG as String   // 缺这一项时 AirPlay 接收端不显示封面
            m.extendedLanguageTag = "und"
            items.append(m)
        }
        return items
    }

    /// 把歌名 / 歌手 / 专辑 / 封面写进播放项的 externalMetadata。
    /// 封面 JPEG（1024 大图，编码要几十毫秒）在后台线程编码，主线程不再卡顿；
    /// 还没编码好时先不发，等后台编码完成再补写一次，避免 AirPlay 端封面闪一下又消失。
    private func applyExternalMetadata(for song: Song) {
        guard attachedSongKey == song.key else { return }
        guard let entry = artworkEntry else {
            av.currentItem?.externalMetadata = metadataItems(for: song, artworkData: nil)
            return
        }
        if let ready = entry.jpegIfReady {
            av.currentItem?.externalMetadata = metadataItems(for: song, artworkData: ready)
            return
        }
        let key = song.key
        Task.detached(priority: .utility) { [weak self] in
            let data = entry.jpeg
            await MainActor.run {
                guard let self = self, self.attachedSongKey == key,
                      self.artworkEntry === entry else { return }
                self.av.currentItem?.externalMetadata = self.metadataItems(for: song, artworkData: data)
            }
        }
    }

    private func attach(_ item: AVPlayerItem, for song: Song) {
        statusObs?.invalidate()
        statusObs = nil
        attachedSongKey = song.key
        let sameArt = artworkKey == song.key + "|" + song.pic
        // 换歌时先只带文字元数据：封面往往还没到，等封面就绪后由 applyArtwork 补写，
        // 不在这里同步编码 1024 大图
        item.externalMetadata = metadataItems(for: song,
                                              artworkData: sameArt ? artworkEntry?.jpegIfReady : nil)
        // 锁屏封面不在换歌时清空，避免展开的封面 / 模糊背景被拆掉重建；新封面就绪后直接替换
        av.replaceCurrentItem(with: item)
        if item.status == .readyToPlay { startPlaying() }

        // 只订阅 .new：.initial 会在替换播放项的过程中同步回调，容易造成重入。
        statusObs = item.observe(\.status, options: [.new]) { [weak self] observed, _ in
            guard let self = self else { return }
            Task { @MainActor in
                guard self.av.currentItem === observed else { return }
                switch observed.status {
                case .readyToPlay: self.startPlaying()
                case .failed: self.handleFailure()
                default: break
                }
            }
        }
        loadNowPlayingLyrics(for: song)   // 幂等：换歌时已在 prepareNowPlaying 里先发起
        updateNowPlaying()
        loadArtwork(for: song)
    }

    private func startPlaying() {
        activateSession()
        if let r = resumeAfterReload {
            resumeAfterReload = nil
            let target = CMTime(seconds: max(0, r.time), preferredTimescale: 600)
            av.seek(to: target, toleranceBefore: .zero, toleranceAfter: .zero) { [weak self] _ in
                Task { @MainActor in
                    guard let self = self else { return }
                    if r.active { self.av.play() }
                    self.updateNowPlaying(forceElapsed: true)
                    self.postState()
                }
            }
        } else {
            av.play()
        }
        consecutiveFailures = 0
        updateNowPlaying()
        ensureArtwork()
        postState()
        prefetchNext()
    }

    /// 播放音质切换后，用新音质重新解析当前歌曲，保留进度与播放/暂停状态（本地歌曲不受影响）。
    func reloadCurrentForQualityChange() {
        guard let song = currentSong else { return }
        guard Store.shared.localAudioPath(for: song) == nil else { return }
        let wasActive = isActive
        let pos = currentTime
        token += 1
        let myToken = token
        retried = false; retryStage = 0
        consecutiveFailures = 0
        playTask?.cancel()
        playTask = Task { [weak self] in
            guard let self = self else { return }
            let item = await self.makeItem(for: song)
            guard myToken == self.token, !Task.isCancelled else { return }
            guard let item = item else {
                self.postState()
                return
            }
            self.resumeAfterReload = (pos, wasActive)
            self.attach(item, for: song)
        }
    }

    private func handleFailure() {
        guard let song = currentSong else { return }
        consecutiveFailures += 1
        if consecutiveFailures >= 3 {
            consecutiveFailures = 0
            Toast.show("连续播放失败，请检查网络后重试")
            postState()
            return
        }
        let isLocal = Store.shared.localAudioPath(for: song) != nil
        retryStage += 1
        // 在线播放失败（如「资源超出最大大小」这类系统流式加载错误）：
        // 先把整首歌下载到本地再播，绕开 AVPlayer 的网络加载；仍不行再逐级降音质重试
        let ladder: [String] = {
            if song.source == 1 { return ["standard"] }
            let q = Store.shared.state.settings.quality
            switch q {
            case "lossless": return ["lossless", "exhigh", "standard"]
            case "exhigh": return ["exhigh", "higher", "standard"]
            default: return ["standard"]
            }
        }()
        if !isLocal, retryStage <= ladder.count {
            let level = ladder[retryStage - 1]
            token += 1
            let myToken = token
            playTask?.cancel()
            playTask = Task { [weak self] in
                guard let self = self else { return }
                let item = await self.makeDownloadedItem(for: song, level: level)
                guard myToken == self.token, !Task.isCancelled else { return }
                if let item = item {
                    self.attach(item, for: song)
                } else {
                    self.handleFailure()
                }
            }
            return
        }
        skipAfterFailure()
    }

    /// 无损 / 流式失败兜底：整首音频落盘到播放缓存目录（流式落盘，不占内存），
    /// 按真实文件头决定扩展名；同一首歌同音质再次播放时直接复用缓存。
    private func makeDownloadedItem(for song: Song, level: String, urlString known: String? = nil) async -> AVPlayerItem? {
        do {
            let cache = CacheManager.shared
            if let cached = cache.cachedAudio(for: song, level: level) {
                return AVPlayerItem(url: cached)
            }
            let urlString: String
            if let k = known { urlString = k } else { urlString = try await Services.resolveUrl(for: song, level: level) }
            guard !urlString.isEmpty else { return nil }
            let fm = FileManager.default
            let dir = cache.audioCacheDir
            try fm.createDirectory(at: dir, withIntermediateDirectories: true)
            let tmp = dir.appendingPathComponent(UUID().uuidString + ".part")
            defer { try? fm.removeItem(at: tmp) }
            try Task.checkCancellation()
            let resp = try await HTTP.downloadFile(url: urlString, headers: [:], to: tmp, timeout: 300)
            try Task.checkCancellation()
            let size = ((try? fm.attributesOfItem(atPath: tmp.path))?[.size] as? NSNumber)?.intValue ?? 0
            if size < 10240 { return nil }
            let head = AudioFormat.head(path: tmp.path, length: 64)
            let ext = AudioFormat.extensionFor(data: head,
                                               contentType: resp.value(forHTTPHeaderField: "Content-Type") ?? "",
                                               url: urlString)
            let final = cache.cacheDestination(for: song, level: level, ext: ext)
            cache.removeOldAudio(for: song, level: level, keeping: final)
            try? fm.removeItem(at: final)
            try fm.moveItem(at: tmp, to: final)
            cache.trimAudioCacheIfNeeded(playingPath: final.path)
            return AVPlayerItem(url: final)
        } catch is CancellationError {
            return nil
        } catch {
            return nil
        }
    }

    private func skipAfterFailure() {
        Toast.show("播放失败，已跳到下一首")
        if queue.count > 1 { next(auto: true) } else { postState() }
    }

    func toggle() {
        guard !queue.isEmpty, index >= 0 else {
            Toast.show("先选一首歌播放")
            return
        }
        guard let item = av.currentItem else {
            schedulePlay()
            return
        }
        if item.status == .failed {
            retried = false; retryStage = 0
            schedulePlay()
            return
        }
        if playing {
            av.pause()
        } else {
            activateSession()
            if item.status == .readyToPlay {
                av.play()
            } else {
                schedulePlay()
            }
        }
        postState()
    }

    func next(auto: Bool) {
        guard !queue.isEmpty else { return }
        let mode = PlayMode(rawValue: Store.shared.state.settings.mode) ?? .order
        if auto && mode == .one {
            activateSession()
            seek(to: 0)
            av.play()
            return
        }
        retried = false; retryStage = 0
        if mode == .shuffle && queue.count > 1 {
            history.append(index)
            if history.count > 100 { history.removeFirst() }
            index = planNext() ?? index
        } else {
            index = (index + 1) % queue.count
        }
        plannedNext = nil
        schedulePlay()
    }

    /// 下一首是哪首：顺序模式就是下一个，随机模式提前抽好并记住；单曲循环不需要。
    private func planNext() -> Int? {
        guard queue.count > 1 else { return nil }
        let mode = PlayMode(rawValue: Store.shared.state.settings.mode) ?? .order
        switch mode {
        case .one: return nil
        case .shuffle:
            if let p = plannedNext, p < queue.count, p != index { return p }
            var n = index
            while n == index { n = Int.random(in: 0..<queue.count) }
            plannedNext = n
            return n
        default:
            return (index + 1) % queue.count
        }
    }

    /// 当前歌曲开始播放后，提前解析下一首的地址、封面与歌词，切歌几乎没有等待。
    private func prefetchNext() {
        guard let n = planNext(), n < queue.count else { return }
        let song = queue[n]
        let ownerKey = currentSong?.key ?? ""
        // 封面与歌词是锁屏最显眼的两项，后台也立即预取（图片下载解码都在后台线程，不抢主线程）；
        // 只有播放地址预解析在后台略微错开，避免和系统过渡动画抢资源。
        let deferUrlForBackground = UIApplication.shared.applicationState != .active
        Task { [weak self] in
            // 提前把下一首封面缓存在内存（已是锁定尺寸的 sRGB 图），切歌时锁屏封面与模糊背景可立即替换
            if ArtworkMemoryCache.shared.object(forKey: song.key + "|" + song.pic) == nil {
                let localArt = Store.shared.localArtPath(for: song)
                Task.detached(priority: .utility) {
                    _ = await Player.fetchArtwork(for: song, localPath: localArt)
                }
            }
            // 歌词也提前拉好放进缓存，切歌后锁屏歌词几乎立即出现
            Task.detached(priority: .utility) { [weak self] in
                _ = await self?.lyrics(for: song)
            }
            guard let self = self, !Task.isCancelled, self.currentSong?.key == ownerKey else { return }
            if Store.shared.localAudioPath(for: song) != nil { return }
            if deferUrlForBackground {
                try? await Task.sleep(nanoseconds: 600_000_000)
            }
            guard !Task.isCancelled, self.currentSong?.key == ownerKey else { return }
            // 波点歌曲固定走标准音质，预取 key 必须和 makeItem 一致，否则音质不是标准时预取白做
            let lv = song.source == 1 ? "standard" : Store.shared.state.settings.quality
            let ck = song.key + "|" + lv
            if let c = self.urlCache[ck], Date().timeIntervalSince(c.at) < 600 { return }
            Task {
                guard let u = try? await Services.resolveUrl(for: song, level: lv), !u.isEmpty, !Task.isCancelled else { return }
                // 超过 8 条时只淘汰最旧的一条，不整个清空
                if self.urlCache[ck] == nil, self.urlCache.count >= 8,
                   let oldest = self.urlCache.min(by: { $0.value.at < $1.value.at })?.key {
                    self.urlCache.removeValue(forKey: oldest)
                }
                self.urlCache[ck] = (u, Date())
                guard let url = URL(string: u) else { return }
                var r = URLRequest(url: url, timeoutInterval: 10)
                r.setValue("bytes=0-65535", forHTTPHeaderField: "Range")
                for (k, v) in HTTP.audioHeaders(for: u) { r.setValue(v, forHTTPHeaderField: k) }
                HTTP.audioSession.dataTask(with: r).resume()   // 预热 TLS 与 CDN
            }
        }
    }

    func prev() {
        guard !queue.isEmpty else { return }
        if currentTime > 4 {
            seek(to: 0)
            return
        }
        retried = false; retryStage = 0
        let mode = PlayMode(rawValue: Store.shared.state.settings.mode) ?? .order
        if mode == .shuffle, let last = history.popLast(), last < queue.count {
            index = last
        } else {
            index = (index - 1 + queue.count) % queue.count
        }
        schedulePlay()
    }

    func seek(to t: Double) {
        guard av.currentItem != nil else { return }
        let d = duration
        var target = max(0, t)
        if d > 0 { target = min(target, max(0, d - 0.3)) }
        // 在线流用 0.5 秒容差，拖动进度响应更快；本地文件保持精确定位
        let isLocal = (av.currentItem?.asset as? AVURLAsset)?.url.isFileURL ?? false
        let tol = isLocal ? CMTime.zero : CMTime(seconds: 0.5, preferredTimescale: 600)
        av.seek(to: CMTime(seconds: target, preferredTimescale: 600),
                toleranceBefore: tol, toleranceAfter: tol) { [weak self] _ in
            guard let self = self else { return }
            Task { @MainActor in self.updateNowPlaying(forceElapsed: true) }
        }
    }

    // MARK: - 锁屏信息

    /// 根据前后台切换系统媒体信息：后台 / 锁屏时完整发布；前台彻底注销身份，灵动岛不在应用内显示。
    /// 例外：接着 AirPlay / 车机时前台也要完整发布——这些接收端读的就是 nowPlayingInfo，
    /// 前台不更新会让它们一直停在「未知音频」。
    func setNowPlayingVisible(_ visible: Bool) {
        publishNowPlaying = visible
        updateNowPlaying(forceElapsed: true, force: true)
    }

    /// 彻底注销 Now Playing 身份：没有歌在播，或者 App 回到前台时调用。
    /// 清空 nowPlayingInfo 并把 playbackState 设成 .stopped，系统就不会在灵动岛 / 锁屏
    /// 展示媒体卡片——这正是「灵动岛不在应用内显示」所必需的。
    /// 代价：前台期间系统认不出「谁是当前正在播放的 App」，点灵动岛只展开、不激活 App；
    /// 但前台本来就不该有卡片，后台 / 锁屏时会重新完整发布，那里的点击仍然能回到 App。
    /// 必须幂等：前台每次切歌 / 歌词刷新 / 封面到达都会走到这里，重复写系统开销不小。
    private func clearNowPlaying() {
        guard !nowPlayingCleared else { return }
        nowPlayingCleared = true
        let center = MPNowPlayingInfoCenter.default()
        if center.nowPlayingInfo != nil { center.nowPlayingInfo = nil }
        if center.playbackState != .stopped { center.playbackState = .stopped }
        publishedInfo = [:]
    }

    private func updateNowPlaying(durationOverride: Double? = nil, elapsedOverride: Double? = nil,
                                  forceElapsed: Bool = false, force: Bool = false) {
        guard let song = currentSong else {
            // 真的没有歌在播：注销身份
            clearNowPlaying()
            return
        }
        // 前台且没有接外部显示设备：彻底注销身份，灵动岛不会在应用内常驻媒体卡片。
        // （保留身份的话，系统会一直在灵动岛显示卡片——这正是要修的问题。）
        if !shouldPublishNowPlaying {
            clearNowPlaying()
            return
        }
        nowPlayingCleared = false
        // 以自己上一次写入的字典为基底，不再从系统读回（系统会复制 / 规范化其中的对象，
        // 读回来比较几乎永远不相等，会导致每次刷新都整份重写、连带封面被系统重新处理）。
        var info = publishedInfo
        info[MPMediaItemPropertyTitle] = song.name
        info[MPMediaItemPropertyArtist] = song.artist.isEmpty ? "未知歌手" : song.artist
        // 当前歌词放进「专辑」这一行：锁屏、AirPlay、车机都会显示这一行，
        // 这是系统开放给第三方 App 唯一能显示歌词的位置；没有歌词时仍显示专辑名
        if !nowLyricText.isEmpty { info[MPMediaItemPropertyAlbumTitle] = nowLyricText }
        else if !song.album.isEmpty { info[MPMediaItemPropertyAlbumTitle] = song.album }
        else { info[MPMediaItemPropertyAlbumTitle] = nil }
        info[MPNowPlayingInfoPropertyExternalContentIdentifier] = song.key
        // 缓冲中（isActive）也算播放：否则锁屏的播放 / 暂停图标会在缓冲时来回跳
        let active = isActive
        let newRate: Double = active ? 1.0 : 0.0
        let oldRate: Double? = (info[MPNowPlayingInfoPropertyPlaybackRate] as? NSNumber)?.doubleValue
        let rateChanged = oldRate == nil || abs((oldRate ?? 0) - newRate) > 0.0001
        let d = durationOverride ?? duration
        if d > 0 {
            info[MPMediaItemPropertyPlaybackDuration] = d
            if let e = elapsedOverride {
                info[MPNowPlayingInfoPropertyElapsedPlaybackTime] = e
            } else if forceElapsed || rateChanged {
                info[MPNowPlayingInfoPropertyElapsedPlaybackTime] = currentTime
            }
            // 其余刷新（缓冲状态、歌词行、路由重发等）沿用上一次写入的 elapsed：
            // 系统会按 playbackRate 自行推进进度，不必每次都重写不断变化的当前时间。
        } else {
            // 时长未知时不要留着上一首的时长 / 进度，锁屏进度条会错
            info[MPMediaItemPropertyPlaybackDuration] = nil
            info[MPNowPlayingInfoPropertyElapsedPlaybackTime] = nil
        }
        info[MPNowPlayingInfoPropertyMediaType] = MPNowPlayingInfoMediaType.audio.rawValue
        info[MPNowPlayingInfoPropertyIsLiveStream] = false
        info[MPNowPlayingInfoPropertyPlaybackRate] = newRate
        info[MPNowPlayingInfoPropertyDefaultPlaybackRate] = 1.0
        // 封面：只有「当前这首歌的封面已经就绪」才替换；没就绪时沿用上一次的封面对象，
        // 不先清空——清空会让锁屏上已展开的封面和模糊背景整个塌掉再重建。
        // 复用同一个 MPMediaItemArtwork 实例：对象没变时系统不会重新生成锁屏模糊背景。
        let artKey = song.key + "|" + song.pic
        if artworkKey == artKey, nowPlayingArtworkKey == artKey, let art = nowPlayingArtwork {
            info[MPMediaItemPropertyArtwork] = art
        } else if artworkKey == artKey, artworkImage != nil, nowPlayingArtwork == nil {
            // 封面图已在内存但还没生成 MPMediaItemArtwork（例如缓存命中路径漏建）：补建一次
            if let img = artworkImage {
                let art = MPMediaItemArtwork(boundsSize: img.size) { _ in img }
                nowPlayingArtwork = art
                nowPlayingArtworkKey = artKey
                info[MPMediaItemPropertyArtwork] = art
            }
        }
        let targetState: MPNowPlayingPlaybackState = active ? .playing : .paused
        let center = MPNowPlayingInfoCenter.default()
        // 内容完全一致时不重复写入，减少系统侧无谓的锁屏 / 控制中心刷新
        // （AirPlay 接收端握手 / 路由切换时用 force 强制重发，否则接收端收不到）
        if !force, (publishedInfo as NSDictionary).isEqual(to: info) {
            if center.playbackState != targetState { center.playbackState = targetState }
            return
        }
        publishedInfo = info
        center.nowPlayingInfo = info
        if center.playbackState != targetState { center.playbackState = targetState }
    }

    // MARK: - 歌词（播放页与锁屏 / AirPlay 共用同一份）

    /// 同一首歌只请求一次歌词：播放页和锁屏同步同时要时共用同一个请求；
    /// 根据歌名 / 歌手判断这首歌的原词语言；判断不了时返回 nil，由歌词文本自行推断。
    nonisolated private static func songPrefersCJK(_ song: Song) -> Bool? {
        func scriptCounts(_ raw: String) -> (cjk: Int, latin: Int) {
            // 去掉括号里的译名 / 补充说明，避免“晴天 (Sunny Day)”这类写法干扰判断
            let cleaned = raw.replacingOccurrences(of: "\\([^)]*\\)|（[^）]*）|\\[[^\\]]*\\]|【[^】]*】",
                                                   with: "", options: .regularExpression)
            var cjk = 0, latin = 0
            for scalar in cleaned.unicodeScalars {
                let v = scalar.value
                if (0x4E00...0x9FFF).contains(v) || (0x3400...0x4DBF).contains(v)
                    || (0x3040...0x30FF).contains(v) || (0xAC00...0xD7AF).contains(v) {
                    cjk += 1
                } else if (0x41...0x5A).contains(v) || (0x61...0x7A).contains(v) {
                    latin += 1
                }
            }
            return (cjk, latin)
        }
        let name = scriptCounts(song.name)
        if name.latin > 0 && name.cjk == 0 { return false }
        if name.cjk > 0 && name.latin == 0 { return true }
        let artist = scriptCounts(song.artist)
        if artist.latin > 0 && artist.cjk == 0 { return false }
        if artist.cjk > 0 && artist.latin == 0 { return true }
        let total = (cjk: name.cjk + artist.cjk, latin: name.latin + artist.latin)
        if total.latin > 0 && total.cjk == 0 { return false }
        if total.cjk > 0 && total.latin == 0 { return true }
        if total.cjk == 0 && total.latin == 0 { return nil }
        return total.cjk > total.latin
    }

    /// 偶发网络失败会在短时间内自动重试一次，成功结果按歌曲缓存（内存 + 磁盘）。
    func lyrics(for song: Song) async -> [LyricLine] {
        let key = song.key
        if let c = lyricCache[key] { return c }
        if let t = lyricInflight[key] { return await t.value }
        let task = Task.detached { () -> [LyricLine] in
            for attempt in 0..<2 {
                let lines = parseLrc(await Services.lyricForPlayback(song), preferredCJK: Self.songPrefersCJK(song))
                if !lines.isEmpty { return lines }
                if attempt == 0 { try? await Task.sleep(nanoseconds: 320_000_000) }
            }
            return []
        }
        lyricInflight[key] = task
        let lines = await task.value
        lyricInflight[key] = nil
        if !lines.isEmpty {
            lyricCache[key] = lines
            lyricCacheOrder.removeAll { $0 == key }
            lyricCacheOrder.append(key)
            while lyricCacheOrder.count > 24 {
                let old = lyricCacheOrder.removeFirst()
                lyricCache.removeValue(forKey: old)
            }
        }
        return lines
    }

    /// 幂等：同一首歌只发一次歌词请求。
    /// 换歌时在 prepareNowPlaying 里就发起（不等播放地址解析），attach() 再调用不会重复请求，
    /// 也不会把已经到手的歌词清空重来。
    private func loadNowPlayingLyrics(for song: Song) {
        let key = song.key
        if lyricSongKey == key, lyricLoadTask != nil { return }
        if lyricSongKey == key, !nowLyricLines.isEmpty { return }
        lyricSongKey = key
        nowLyricLines = []
        nowLyricText = ""
        lyricLoadTask?.cancel()
        lyricLoadTask = Task { [weak self] in
            guard let self = self else { return }
            let lines = await self.lyrics(for: song)
            guard !Task.isCancelled, self.currentSong?.key == key else { return }
            self.lyricLoadTask = nil
            self.nowLyricLines = lines
            // 歌词到了立刻落到锁屏 / AirPlay，不受封面过渡窗口限制
            self.refreshLyricLine(force: true)
        }
    }

    private func refreshLyricLine(force: Bool) {
        guard !nowLyricLines.isEmpty else {
            if !nowLyricText.isEmpty { nowLyricText = ""; updateNowPlaying(force: force) }
            return
        }
        let ms = currentTime * 1000 + 60
        var lo = 0, hi = nowLyricLines.count - 1, idx = -1
        while lo <= hi {
            let mid = (lo + hi) / 2
            if Double(nowLyricLines[mid].ms) <= ms { idx = mid; lo = mid + 1 } else { hi = mid - 1 }
        }
        // 锁屏 / AirPlay 同样只显示原词，跳过同时间戳的翻译行
        while idx > 0 && nowLyricLines[idx].isTranslation { idx -= 1 }
        let text = idx >= 0 ? nowLyricLines[idx].text : ""
        if text != nowLyricText {
            nowLyricText = text
            lyricPublishDeferred = true
        }
        guard lyricPublishDeferred || force else { return }
        // 切歌后封面刚一变化，等锁屏完成封面 / 模糊背景过渡再写歌词行：
        // 这期间每写一次 nowPlayingInfo 都会连带重新提交封面，容易把刚起头的模糊背景过渡打断。
        // force（歌词刚加载完 / 路由重发）时不受这个窗口限制，否则锁屏歌词会明显滞后。
        if !force, ProcessInfo.processInfo.systemUptime < artworkLockUntil { return }
        lyricPublishDeferred = false
        updateNowPlaying(force: force)
    }

    /// 路由变化（接入 AirPlay / 车机等）后重发歌名 / 歌手 / 封面 / 歌词行。
    /// AirPlay 接收端只认 MPNowPlayingInfoCenter，所以这里必须 force 写入，
    /// 否则「内容一致就跳过」会让刚接上的接收端一直停在「未知音频」。
    private func republishMetadata(force: Bool = false) {
        guard let song = currentSong else { return }
        // 路由变化会连发好几次通知：0.6 秒内只处理一次，避免反复重设元数据
        if !force, Date().timeIntervalSince(lastRepublish) < 0.6 { return }
        lastRepublish = Date()
        ensureArtwork()
        applyExternalMetadata(for: song)
        updateNowPlaying(forceElapsed: true, force: true)
        let key = song.key
        // 接收端握手有快有慢：0.6 秒与 2 秒各补发一次，确保晚握手的那台也能拿到完整信息
        for delay in [0.6, 2.0] {
            Task { @MainActor in
                try? await Task.sleep(nanoseconds: UInt64(delay * 1_000_000_000))
                guard self.currentSong?.key == key, self.shouldPublishNowPlaying else { return }
                self.applyExternalMetadata(for: song)
                self.updateNowPlaying(forceElapsed: true, force: true)
            }
        }
    }

    /// 锁屏 / 控制中心 / AirPlay 封面：
    /// - 以前只拉 300px，被系统放大后发糊；现在拉 1024px（失败再退 600px），降采样解码后交给系统。
    /// - 以前只试一次，失败后这首歌就再也不会重试，封面永远空白；现在每个地址重试一次，
    ///   全部失败后还会重新向接口要一次最新封面地址，仍失败则下次开始播放 / 切换路由时自动再试。
    private func loadArtwork(for song: Song) {
        let key = song.key + "|" + song.pic
        // 同一首歌：已有封面或正在加载就不重复；加载失败过（封面为空且没有任务）则允许重试
        if artworkKey == key, artworkImage != nil || artworkTask != nil { return }
        artworkTask?.cancel()
        artworkKey = key
        // 内存缓存命中（下一首已提前预取 / 刚播过）：同步替换，锁屏封面与模糊背景只重建一次
        if let hit = ArtworkMemoryCache.shared.object(forKey: key) {
            artworkTask = nil
            applyArtwork(hit, for: song, key: key)
            return
        }
        artworkImage = nil
        artworkEntry = nil
        nowPlayingArtwork = nil
        nowPlayingArtworkKey = ""
        let localPath = Store.shared.localArtPath(for: song)
        artworkTask = Task { [weak self] in
            let result = await Player.fetchArtwork(for: song, localPath: localPath)
            guard let self = self, !Task.isCancelled,
                  self.artworkKey == key, self.currentSong?.key == song.key else { return }
            self.artworkTask = nil
            guard let entry = result else { return }
            self.applyArtwork(entry, for: song, key: key)
        }
    }

    /// 把新封面一次性写进锁屏信息与 AirPlay 元数据（替换旧封面，不再先清空再设置，避免模糊背景重建两次）。
    private func applyArtwork(_ entry: ArtworkMemoryCache.Entry, for song: Song, key: String) {
        guard artworkKey == key else { return }
        artworkImage = entry.image
        artworkEntry = entry
        nowPlayingArtwork = entry.makeArtwork()
        nowPlayingArtworkKey = key
        // 新封面刚提交，锁屏正在生成新的模糊背景；约 0.4 秒内推迟歌词行刷新，避免打断背景过渡
        artworkLockUntil = ProcessInfo.processInfo.systemUptime + 0.4
        if currentSong?.key == song.key {
            // 走统一入口，force 保证新封面一定写进系统（否则「内容一致就跳过」会让锁屏一直停在旧图）
            updateNowPlaying(force: true)
        }
        // 封面到了之后补进 AirPlay 元数据（内部按需在后台编码 JPEG，不卡主线程）；
        // 只写到确实是这首歌的播放项（切歌解析期间当前项可能还是上一首）
        applyExternalMetadata(for: song)
    }

    /// 封面还没拿到时补一次（开始播放 / 路由变化时调用，已有封面或正在加载则什么都不做）
    private func ensureArtwork() {
        guard artworkImage == nil, let song = currentSong else { return }
        loadArtwork(for: song)
    }

    /// 锁屏展开封面时系统会对封面做实时模糊：统一转成不透明、标准 sRGB、最长边不超过 1024 的方形图，
    /// 避免带透明通道 / 宽色域 / 非方形图片让系统模糊管线多做大图合成和色彩空间转换。
    nonisolated private static func squareOpaqueArtwork(_ raw: UIImage) -> UIImage {
        let w = max(1, raw.size.width), h = max(1, raw.size.height)
        let side = min(1024, max(w, h))
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        format.opaque = true
        format.preferredRange = .standard
        let renderer = UIGraphicsImageRenderer(size: CGSize(width: side, height: side), format: format)
        return renderer.image { _ in
            let scale = max(side / w, side / h)
            let dw = w * scale, dh = h * scale
            raw.draw(in: CGRect(x: (side - dw) / 2, y: (side - dh) / 2, width: dw, height: dh))
        }
    }

    nonisolated private static func fetchArtwork(for song: Song, localPath: String?) async -> ArtworkMemoryCache.Entry? {
        let cacheKey = song.key + "|" + song.pic
        if let hit = ArtworkMemoryCache.shared.object(forKey: cacheKey) {
            return hit
        }
        func store(_ img: UIImage) -> ArtworkMemoryCache.Entry? {
            let entry = ArtworkMemoryCache.Entry(image: img)
            let cost = Int(img.size.width * img.size.height * 4)
            ArtworkMemoryCache.shared.setObject(entry, forKey: cacheKey, cost: cost)
            return entry
        }
        func decode(_ data: Data) -> UIImage? {
            guard data.count > 512 else { return nil }
            let raw = ImageLoader.downsample(data: data, maxPixel: 1024) ?? UIImage(data: data)
            return raw.map { squareOpaqueArtwork($0) }
        }
        if let path = localPath,
           let data = try? Data(contentsOf: URL(fileURLWithPath: path), options: .mappedIfSafe),
           let img = decode(data) {
            return store(img)
        }
        // 1024 优先、失败立刻退 600，不再像以前那样失败后先干等 0.8 秒才重试。
        // 1024 的地址和播放页封面完全一致，播放页下过就直接命中磁盘缓存，通常零网络等待。
        func fetchOne(_ raw: String) async -> UIImage? {
            for size in [1024, 600] {
                if Task.isCancelled { return nil }
                let u = Services.normalizeCoverURL(raw, size: size)
                guard !u.isEmpty else { continue }
                guard let data = await ImageLoader.shared.data(for: u) else { continue }
                if let img = decode(data) { return img }
            }
            return nil
        }
        if !song.pic.isEmpty, let img = await fetchOne(song.pic) {
            return store(img)
        }
        // 原地址全部失效：重新向接口要一次封面地址
        var fresh = await Services.freshCoverUrl(for: song)
        if fresh.isEmpty && song.source == 1 { fresh = await Services.coverUrl(for: song) }
        if !fresh.isEmpty, let img = await fetchOne(fresh) {
            return store(img)
        }
        return nil
    }
}
