import Foundation
import AVFoundation
import MediaPlayer

/// Playback engine: AVPlayer with background audio, lock-screen controls and the same
/// queue / play-mode rules as the Android MusicService.
final class Player: NSObject {
    static let shared = Player()

    let av = AVPlayer()
    var queue: [Song] = []
    var index = -1

    private var statusObs: NSKeyValueObservation?
    private var timeControlObs: NSKeyValueObservation?
    private var endObs: NSObjectProtocol?
    private var failObs: NSObjectProtocol?
    private var retried = false
    private var playToken = 0
    private var artworkKey = ""
    private var audioInterruptionObs: NSObjectProtocol?

    private override init() {
        super.init()
        av.volume = Float(max(0, min(1, Store.shared.state.settings.volume)))
        av.automaticallyWaitsToMinimizeStalling = true
        setupRemoteCommands()
        observeNotifications()
        observeTimeControl()
    }

    var currentSong: Song? {
        if index >= 0 && index < queue.count { return queue[index] }
        return nil
    }

    var playing: Bool { av.timeControlStatus == .playing }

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

    // MARK: notifications / remote commands

    private func observeNotifications() {
        endObs = NotificationCenter.default.addObserver(forName: .AVPlayerItemDidPlayToEndTime,
                                                        object: nil, queue: .main) { [weak self] note in
            guard let self = self, let item = note.object as? AVPlayerItem, item === self.av.currentItem else { return }
            self.next(auto: true)
        }
        failObs = NotificationCenter.default.addObserver(forName: .AVPlayerItemFailedToPlayToEndTime,
                                                         object: nil, queue: .main) { [weak self] note in
            guard let self = self, let item = note.object as? AVPlayerItem, item === self.av.currentItem else { return }
            self.handleFailure()
        }
        audioInterruptionObs = NotificationCenter.default.addObserver(forName: AVAudioSession.interruptionNotification,
                                                                     object: nil, queue: .main) { [weak self] note in
            guard let self = self, let info = note.userInfo,
                  let raw = info[AVAudioSessionInterruptionTypeKey] as? UInt,
                  let type = AVAudioSession.InterruptionType(rawValue: raw) else { return }
            if type == .ended {
                let optsRaw = info[AVAudioSessionInterruptionOptionKey] as? UInt ?? 0
                if AVAudioSession.InterruptionOptions(rawValue: optsRaw).contains(.shouldResume) {
                    self.av.play()
                }
            }
            self.postState()
        }
    }

    private func observeTimeControl() {
        timeControlObs = av.observe(\.timeControlStatus, options: [.new]) { [weak self] _, _ in
            DispatchQueue.main.async {
                self?.updateNowPlaying()
                self?.postState()
            }
        }
    }

    private func setupRemoteCommands() {
        let cc = MPRemoteCommandCenter.shared()
        cc.playCommand.addTarget { [weak self] _ in
            self?.av.play()
            return .success
        }
        cc.pauseCommand.addTarget { [weak self] _ in
            self?.av.pause()
            return .success
        }
        cc.togglePlayPauseCommand.addTarget { [weak self] _ in
            guard let self = self else { return .commandFailed }
            if self.playing { self.av.pause() } else { self.av.play() }
            return .success
        }
        cc.nextTrackCommand.addTarget { [weak self] _ in
            self?.next(auto: false)
            return .success
        }
        cc.previousTrackCommand.addTarget { [weak self] _ in
            self?.prev()
            return .success
        }
        cc.changePlaybackPositionCommand.addTarget { [weak self] event in
            guard let self = self, let e = event as? MPChangePlaybackPositionCommandEvent else { return .commandFailed }
            self.seek(to: e.positionTime)
            return .success
        }
    }

    private func postState() {
        NotificationCenter.default.post(name: .playerState, object: nil)
    }

    // MARK: queue control

    func start(queue list: [Song], at startIndex: Int) {
        guard !list.isEmpty else { return }
        queue = list
        index = max(0, min(startIndex, list.count - 1))
        Task { await playCurrent() }
    }

    func playCurrent() async {
        guard let song = currentSong else { return }
        playToken += 1
        let token = playToken
        retried = false
        Store.shared.addRecent(song)
        NotificationCenter.default.post(name: .libraryChanged, object: nil)
        postState()

        let item = await makeItem(for: song)
        guard token == playToken else { return }
        guard let item = item else {
            Toast.show("无法播放：\(song.name)")
            postState()
            return
        }
        attach(item)
    }

    private func makeItem(for song: Song) async -> AVPlayerItem? {
        if let local = Store.shared.localAudioPath(for: song) {
            return AVPlayerItem(url: URL(fileURLWithPath: local))
        }
        do {
            let urlStr = try await Services.resolveUrl(for: song)
            guard let url = URL(string: urlStr) else { return nil }
            let headers: [String: String] = [
                "User-Agent": HTTP.UA,
                "Referer": "https://music.163.com/",
            ]
            let asset = AVURLAsset(url: url, options: ["AVURLAssetHTTPHeaderFieldsKey": headers])
            return AVPlayerItem(asset: asset)
        } catch {
            Toast.show("无法播放：\(error.localizedDescription)")
            return nil
        }
    }

    private func attach(_ item: AVPlayerItem) {
        statusObs?.invalidate()
        statusObs = nil
        av.replaceCurrentItem(with: item)
        statusObs = item.observe(\.status, options: [.new, .initial]) { [weak self] it, _ in
            DispatchQueue.main.async {
                guard let self = self, self.av.currentItem === it else { return }
                if it.status == .readyToPlay {
                    self.av.play()
                    self.updateNowPlaying()
                    self.postState()
                } else if it.status == .failed {
                    self.handleFailure()
                }
            }
        }
        updateNowPlaying()
        loadArtwork(for: currentSong)
    }

    private func handleFailure() {
        guard let song = currentSong else { return }
        if !retried {
            retried = true
            playToken += 1
            let token = playToken
            Task {
                let item = await makeItem(for: song)
                await MainActor.run {
                    guard token == self.playToken else { return }
                    if let item = item {
                        self.attach(item)
                    } else {
                        Toast.show("播放失败，已跳到下一首")
                        self.next(auto: true)
                    }
                }
            }
            return
        }
        Toast.show("播放失败，已跳到下一首")
        next(auto: true)
    }

    func toggle() {
        if queue.isEmpty || index < 0 {
            Toast.show("先选一首歌播放")
            return
        }
        if av.currentItem == nil {
            Task { await playCurrent() }
            return
        }
        if playing { av.pause() } else { av.play() }
    }

    func next(auto: Bool) {
        guard !queue.isEmpty else { return }
        let mode = PlayMode(rawValue: Store.shared.state.settings.mode) ?? .order
        if auto && mode == .one {
            seek(to: 0)
            av.play()
            return
        }
        retried = false
        if mode == .shuffle && queue.count > 1 {
            var n = index
            while n == index { n = Int.random(in: 0..<queue.count) }
            index = n
        } else {
            index = (index + 1) % queue.count
        }
        Task { await playCurrent() }
    }

    func prev() {
        guard !queue.isEmpty else { return }
        if currentTime > 4 {
            seek(to: 0)
            return
        }
        retried = false
        index = (index - 1 + queue.count) % queue.count
        Task { await playCurrent() }
    }

    func seek(to t: Double) {
        let target = max(0, t)
        av.seek(to: CMTime(seconds: target, preferredTimescale: 600), toleranceBefore: .zero, toleranceAfter: .zero)
    }

    // MARK: lock screen info

    private func updateNowPlaying() {
        guard let song = currentSong else {
            MPNowPlayingInfoCenter.default().nowPlayingInfo = nil
            return
        }
        var info = MPNowPlayingInfoCenter.default().nowPlayingInfo ?? [:]
        info[MPMediaItemPropertyTitle] = song.name
        info[MPMediaItemPropertyArtist] = song.artist.isEmpty ? "未知歌手" : song.artist
        info[MPMediaItemPropertyAlbumTitle] = song.album
        info[MPMediaItemPropertyPlaybackDuration] = duration
        info[MPNowPlayingInfoPropertyElapsedPlaybackTime] = currentTime
        info[MPNowPlayingInfoPropertyPlaybackRate] = playing ? 1.0 : 0.0
        MPNowPlayingInfoCenter.default().nowPlayingInfo = info
    }

    private func loadArtwork(for song: Song?) {
        guard let song = song else { return }
        let key = song.key + "|" + song.pic
        if artworkKey == key { return }
        artworkKey = key
        Task {
            var image: UIImage?
            if let path = Store.shared.localArtPath(for: song) {
                image = UIImage(contentsOfFile: path)
            } else {
                let url = Services.coverURLString(for: song, size: 300)
                if !url.isEmpty,
                   let data = try? await HTTP.bytes(url: url, headers: ["User-Agent": "Mozilla/5.0"], timeout: 10) {
                    image = UIImage(data: data)
                }
            }
            guard let img = image else { return }
            await MainActor.run {
                guard self.artworkKey == key, let cur = self.currentSong, cur.key == song.key else { return }
                var info = MPNowPlayingInfoCenter.default().nowPlayingInfo ?? [:]
                info[MPMediaItemPropertyArtwork] = MPMediaItemArtwork(boundsSize: img.size) { _ in img }
                MPNowPlayingInfoCenter.default().nowPlayingInfo = info
            }
        }
    }
}
