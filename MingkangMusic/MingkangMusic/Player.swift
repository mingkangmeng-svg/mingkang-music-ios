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
    final class Entry {
        let image: UIImage
        let jpeg: Data?
        private let lock = NSLock()
        private var resizedCache: [Int: UIImage] = [:]

        init(image: UIImage, jpeg: Data?) {
            self.image = image
            self.jpeg = jpeg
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
    static let shared: NSCache<NSString, Entry> = {
        let c = NSCache<NSString, Entry>()
        c.countLimit = 6
        c.totalCostLimit = 32 * 1024 * 1024
        return c
    }()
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
    /// 封面的 JPEG 数据只在下载完成时编码一次（后台线程），AirPlay 元数据反复刷新时直接复用，不在主线程重复编码
    private var artworkJPEG: Data?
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
    /// 前台不提交：否则系统一检测到 nowPlayingInfo 就会在灵动岛常驻媒体卡片；
    /// 只有退到后台 / 锁屏后才发布，回到前台立即清掉，做到“退出应用后才出现”。
    private var publishNowPlaying = false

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
                if reason == .oldDeviceUnavailable, wasAirPlay, !self.publishNowPlaying, !self.externalOutputActive {
                    // 前台断开 AirPlay：收回媒体信息，灵动岛不再常驻
                    MPNowPlayingInfoCenter.default().nowPlayingInfo = nil
                    MPNowPlayingInfoCenter.default().playbackState = .stopped
                }
                if reason == .oldDeviceUnavailable {
                    // 只有上一个输出是耳机 / 蓝牙等私密设备时才暂停；AirPlay 断开继续用本机扬声器播放
                    if wasPrivateOutput && !wasAirPlay {
                        self.av.pause()
                        self.postState()
                    }
                } else {
                    // AirPlay / 蓝牙 / 车机刚接入时，接收端错过了开播时发的歌名、封面，这里重新发一遍
                    self.republishMetadata()
                }
            }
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
        // 显式打开锁屏 / 控制中心 / 车机用到的命令，拖动锁屏进度条才会生效
        let commands: [MPRemoteCommand] = [cc.playCommand, cc.pauseCommand, cc.togglePlayPauseCommand,
                                           cc.nextTrackCommand, cc.previousTrackCommand,
                                           cc.changePlaybackPositionCommand]
        commands.forEach { $0.isEnabled = true }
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
            if let hit = ArtworkMemoryCache.shared.object(forKey: artworkKey as NSString) {
                artworkImage = hit.image
                artworkJPEG = hit.jpeg
                nowPlayingArtwork = hit.makeArtwork()
                nowPlayingArtworkKey = artworkKey
                // 新封面马上要交给系统做锁屏模糊背景，接下来约 1 秒内推迟歌词行刷新
                artworkLockUntil = ProcessInfo.processInfo.systemUptime + 1.0
            } else {
                artworkImage = nil
                artworkJPEG = nil
                nowPlayingArtwork = nil
                nowPlayingArtworkKey = ""
            }
        }
        // 播放项还是上一首的，时长 / 进度直接按新歌的元数据写入，避免读到上一首的进度和时长后再覆盖
        let metaDuration = song.duration > 0 ? Double(song.duration) / 1000.0 : 0
        updateNowPlaying(durationOverride: metaDuration, elapsedOverride: 0)
        loadArtwork(for: song)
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
    private func metadataItems(for song: Song, artwork: UIImage?) -> [AVMetadataItem] {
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
        if let art = artwork,
           let data = (art === artworkImage ? artworkJPEG : nil) ?? art.jpegData(compressionQuality: 0.85) {
            let m = AVMutableMetadataItem()
            m.identifier = .commonIdentifierArtwork
            m.value = data as NSData
            m.dataType = kCMMetadataBaseDataType_JPEG as String   // 缺这一项时 AirPlay 接收端不显示封面
            m.extendedLanguageTag = "und"
            items.append(m)
        }
        return items
    }

    private func attach(_ item: AVPlayerItem, for song: Song) {
        statusObs?.invalidate()
        statusObs = nil
        attachedSongKey = song.key
        let sameArt = artworkKey == song.key + "|" + song.pic
        item.externalMetadata = metadataItems(for: song, artwork: sameArt ? artworkImage : nil)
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
        loadNowPlayingLyrics(for: song)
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

    /// 当前歌曲开始播放后，提前解析下一首的地址并预热连接，切歌几乎没有等待。
    private func prefetchNext() {
        guard let n = planNext(), n < queue.count else { return }
        let song = queue[n]
        let ownerKey = currentSong?.key ?? ""
        // 锁屏切歌时系统正在生成新封面的模糊背景：后台的封面下载解码与接口预解析推迟 1.2 秒再启动，
        // 避免和系统过渡动画抢 CPU / GPU；前台不受影响，照常立即预取。
        let deferForBackground = UIApplication.shared.applicationState != .active
        Task { [weak self] in
            if deferForBackground {
                try? await Task.sleep(nanoseconds: 1_200_000_000)
            }
            guard let self = self, !Task.isCancelled, self.currentSong?.key == ownerKey else { return }
            // 提前把下一首封面缓存在内存（已是锁定尺寸的 sRGB 图），切歌时锁屏封面与模糊背景可立即替换
            if ArtworkMemoryCache.shared.object(forKey: (song.key + "|" + song.pic) as NSString) == nil {
                let localArt = Store.shared.localArtPath(for: song)
                Task.detached(priority: .utility) {
                    _ = await Player.fetchArtwork(for: song, localPath: localArt)
                }
            }
            if Store.shared.localAudioPath(for: song) != nil { return }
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

    /// 根据前后台切换系统媒体信息：前台清空（灵动岛不出现），后台 / 锁屏时重新完整发布。
    func setNowPlayingVisible(_ visible: Bool) {
        guard publishNowPlaying != visible else { return }
        publishNowPlaying = visible
        if visible {
            updateNowPlaying(forceElapsed: true)
        } else if !externalOutputActive {
            // 正在 AirPlay / 投屏时保留信息，电视和音箱才能继续显示歌名、歌手、封面、歌词
            MPNowPlayingInfoCenter.default().nowPlayingInfo = nil
            MPNowPlayingInfoCenter.default().playbackState = .stopped
        }
    }

    /// 当前是否输出到 AirPlay / 外接屏幕（电视、HomePod、Apple TV 等）
    private var externalOutputActive: Bool {
        if AVAudioSession.sharedInstance().currentRoute.outputs.contains(where: { $0.portType == .airPlay }) {
            return true
        }
        return UIScreen.screens.count > 1
    }

    private func updateNowPlaying(durationOverride: Double? = nil, elapsedOverride: Double? = nil,
                                  forceElapsed: Bool = false) {
        guard let song = currentSong else {
            if MPNowPlayingInfoCenter.default().nowPlayingInfo != nil {
                MPNowPlayingInfoCenter.default().nowPlayingInfo = nil
                MPNowPlayingInfoCenter.default().playbackState = .stopped
            }
            return
        }
        // 前台不向系统提交媒体信息，避免应用内也呼出灵动岛媒体卡片；
        // 但 AirPlay / 投屏时接收端只认这份信息，必须照常发布
        guard publishNowPlaying || externalOutputActive else { return }
        var info = MPNowPlayingInfoCenter.default().nowPlayingInfo ?? [:]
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
            ?? (info[MPNowPlayingInfoPropertyPlaybackRate] as? Double)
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
            // 否则每次刷新整份 nowPlayingInfo（连带封面）都会让锁屏重新处理封面 / 模糊背景，切歌时叠加多次刷新就会卡顿。
        } else {
            // 时长未知时不要留着上一首的时长 / 进度，锁屏进度条会错
            info[MPMediaItemPropertyPlaybackDuration] = nil
            info[MPNowPlayingInfoPropertyElapsedPlaybackTime] = nil
        }
        info[MPNowPlayingInfoPropertyMediaType] = MPNowPlayingInfoMediaType.audio.rawValue
        info[MPNowPlayingInfoPropertyIsLiveStream] = false
        info[MPNowPlayingInfoPropertyPlaybackRate] = newRate
        info[MPNowPlayingInfoPropertyDefaultPlaybackRate] = 1.0
        // 复用同一个 MPMediaItemArtwork 实例：对象没变时系统不会重新解析 / 重新生成锁屏模糊背景
        let artKey = song.key + "|" + song.pic
        if artworkKey == artKey, info[MPMediaItemPropertyArtwork] == nil || nowPlayingArtworkKey == artKey {
            if nowPlayingArtwork == nil || nowPlayingArtworkKey != artKey, let img = artworkImage {
                let art = MPMediaItemArtwork(boundsSize: img.size) { _ in img }
                nowPlayingArtwork = art
                nowPlayingArtworkKey = artKey
            }
            if nowPlayingArtworkKey == artKey, let art = nowPlayingArtwork {
                info[MPMediaItemPropertyArtwork] = art
            }
        }
        let targetState: MPNowPlayingPlaybackState = active ? .playing : .paused
        // 内容完全一致时不重复写入，减少系统侧无谓的锁屏 / 控制中心刷新
        if let cur = MPNowPlayingInfoCenter.default().nowPlayingInfo, (cur as NSDictionary).isEqual(to: info) {
            if MPNowPlayingInfoCenter.default().playbackState != targetState {
                MPNowPlayingInfoCenter.default().playbackState = targetState
            }
            return
        }
        MPNowPlayingInfoCenter.default().nowPlayingInfo = info
        if MPNowPlayingInfoCenter.default().playbackState != targetState {
            MPNowPlayingInfoCenter.default().playbackState = targetState
        }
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

    private func loadNowPlayingLyrics(for song: Song) {
        nowLyricLines = []
        nowLyricText = ""
        let key = song.key
        Task {
            let lines = await self.lyrics(for: song)
            guard self.currentSong?.key == key else { return }
            self.nowLyricLines = lines
            self.refreshLyricLine(force: true)
        }
    }

    private func refreshLyricLine(force: Bool) {
        guard !nowLyricLines.isEmpty else {
            if !nowLyricText.isEmpty { nowLyricText = ""; updateNowPlaying() }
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
        guard lyricPublishDeferred else { return }
        // 切歌后封面刚一变化，等锁屏完成封面 / 模糊背景过渡再写歌词行：
        // 这期间每写一次 nowPlayingInfo 都会连带重新提交封面，容易把刚起头的模糊背景过渡打断。
        if ProcessInfo.processInfo.systemUptime < artworkLockUntil { return }
        lyricPublishDeferred = false
        updateNowPlaying()
    }

    /// 路由变化（接入 AirPlay 等）后重发歌名 / 歌手 / 封面 / 歌词行。
    private func republishMetadata() {
        guard let song = currentSong else { return }
        // 路由变化会连发好几次通知：0.6 秒内只处理一次，避免反复重设元数据
        if Date().timeIntervalSince(lastRepublish) < 0.6 { return }
        lastRepublish = Date()
        ensureArtwork()
        if attachedSongKey == song.key {
            av.currentItem?.externalMetadata = metadataItems(for: song, artwork: artworkImage)
        }
        updateNowPlaying()
        let key = song.key
        Task { @MainActor in
            // 接收端握手需要一点时间，稍后再补发一次
            try? await Task.sleep(nanoseconds: 1_200_000_000)
            guard self.currentSong?.key == key else { return }
            if self.attachedSongKey == key {
                self.av.currentItem?.externalMetadata = self.metadataItems(for: song, artwork: self.artworkImage)
            }
            self.updateNowPlaying()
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
        if let hit = ArtworkMemoryCache.shared.object(forKey: key as NSString) {
            artworkTask = nil
            applyArtwork(hit, for: song, key: key)
            return
        }
        artworkImage = nil
        artworkJPEG = nil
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
        artworkJPEG = entry.jpeg
        nowPlayingArtwork = entry.makeArtwork()
        nowPlayingArtworkKey = key
        // 新封面刚提交，锁屏正在生成新的模糊背景；约 1 秒内推迟歌词行刷新，避免打断背景过渡
        artworkLockUntil = ProcessInfo.processInfo.systemUptime + 1.0
        if currentSong?.key == song.key {
            // 走统一入口：内容一致时不重复写入，rate / 时长 / 进度沿用当前值，只替换封面对象
            updateNowPlaying()
        }
        // 封面到了之后补进 AirPlay 元数据；只写到确实是这首歌的播放项（切歌解析期间当前项可能还是上一首）
        if attachedSongKey == song.key {
            av.currentItem?.externalMetadata = metadataItems(for: song, artwork: entry.image)
        }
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
        let cacheKey = (song.key + "|" + song.pic) as NSString
        if let hit = ArtworkMemoryCache.shared.object(forKey: cacheKey) {
            return hit
        }
        func store(_ img: UIImage) -> ArtworkMemoryCache.Entry? {
            let jpeg = img.jpegData(compressionQuality: 0.85)
            let entry = ArtworkMemoryCache.Entry(image: img, jpeg: jpeg)
            let cost = Int(img.size.width * img.size.height * 4) + (jpeg?.count ?? 0)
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
        var queue: [String] = []
        func enqueue(_ raw: String) {
            for size in [1024, 600] {
                let u = Services.normalizeCoverURL(raw, size: size)
                if !u.isEmpty && !queue.contains(u) { queue.append(u) }
            }
        }
        enqueue(song.pic)
        var refreshed = false
        var idx = 0
        while true {
            if idx >= queue.count {
                if refreshed { return nil }
                refreshed = true
                // 原地址全部失效：重新向接口要一次封面地址
                var fresh = await Services.freshCoverUrl(for: song)
                if fresh.isEmpty && song.source == 1 { fresh = await Services.coverUrl(for: song) }
                enqueue(fresh)
                if idx >= queue.count { return nil }
            }
            let url = queue[idx]
            idx += 1
            for attempt in 0..<2 {
                if Task.isCancelled { return nil }
                if let data = try? await HTTP.bytes(url: url, headers: ["User-Agent": "Mozilla/5.0"], timeout: 15),
                   let img = decode(data) {
                    return store(img)
                }
                if attempt == 0 { try? await Task.sleep(nanoseconds: 800_000_000) }
            }
        }
    }
}
