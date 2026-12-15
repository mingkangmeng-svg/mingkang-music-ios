import Foundation
import UIKit
import Intents
import MediaPlayer

/// Siri / 快捷指令支持：让 Siri 能「用我的音乐播放 XXX」，并把播放记录捐给系统，
/// 换来的结果是系统会在合适的时机（连上耳机、锁屏、控制中心）主动建议「继续用我的音乐播放」。
///
/// App 显示名（CFBundleDisplayName）就是 Siri 识别 App 的名字，现在叫「我的音乐」，
/// 所以「使用我的音乐播放 晴天」这类说法能被 Siri 正确路由到本 App。
///
/// 两件事：
/// 1. **处理意图**：App 内直接处理 `INPlayMediaIntent`（iOS 14+，不需要 Intents 扩展）。
///    `AppDelegate.application(_:handlerFor:)` 把意图交给 `SiriMediaHandler`。
/// 2. **捐赠播放记录**：每次真正开始播放，把「这首 / 这个列表」包成 `INInteraction` 捐给系统。
///    系统据此学习用户的收听习惯——积累得越多，建议越准（这是建议出现的唯一来源，代码无法直接触发弹窗）。
@MainActor
final class SiriMediaHandler: NSObject {

    /// Siri 问「要放什么」时的候选解析：按歌名 / 歌手搜索，把结果列给 Siri 确认。
    func resolveMediaItems(for intent: INPlayMediaIntent,
                           with completion: @escaping ([INPlayMediaMediaItemResolutionResult]) -> Void) {
        // 已经带着明确的媒体项（例如从「继续播放」建议点进来的）：直接放行
        if let items = intent.mediaItems, !items.isEmpty {
            completion(INPlayMediaMediaItemResolutionResult.successes(with: items))
            return
        }
        guard let search = intent.mediaSearch else {
            // 没有搜索词也没有媒体项：没有可播的内容
            completion([INPlayMediaMediaItemResolutionResult.needsValue()])
            return
        }
        let keyword = [search.mediaName, search.artistName, search.albumName]
            .compactMap { $0 }
            .first { !$0.isEmpty } ?? ""
        guard !keyword.isEmpty else {
            completion([INPlayMediaMediaItemResolutionResult.needsValue()])
            return
        }
        Task { @MainActor in
            let songs = await Self.search(keyword)
            guard !songs.isEmpty else {
                completion([INPlayMediaMediaItemResolutionResult.unsupported()])
                return
            }
            // 只给前几首，Siri 列表太长没法选
            let items = songs.prefix(5).map { Self.mediaItem(for: $0) }
            completion(INPlayMediaMediaItemResolutionResult.successes(with: Array(items)))
        }
    }

    /// Siri 确认可以播：把歌名 / 歌手 / 封面放进响应，Siri 界面才会显示正在播什么。
    func confirm(intent: INPlayMediaIntent, completion: @escaping (INPlayMediaIntentResponse) -> Void) {
        let response = INPlayMediaIntentResponse(code: .ready, userActivity: nil)
        if let item = intent.mediaItems?.first {
            response.nowPlayingInfo = [
                MPMediaItemPropertyTitle: item.title ?? "",
                MPMediaItemPropertyArtist: item.artist ?? ""
            ]
        }
        completion(response)
    }

    /// 真正开播：媒体播放必须由 App 自己完成（扩展生命周期太短）。
    func handle(intent: INPlayMediaIntent, completion: @escaping (INPlayMediaIntentResponse) -> Void) {
        let title = intent.mediaItems?.first?.title ?? ""
        let artist = intent.mediaItems?.first?.artist ?? ""
        Task { @MainActor in
            let song = await Self.resolveSong(title: title, artist: artist)
            guard let song = song else {
                completion(INPlayMediaIntentResponse(code: .failure, userActivity: nil))
                return
            }
            Player.shared.start(queue: [song], at: 0)
            // 立即回报「正在播放」，Siri 界面不用等播放地址解析完
            completion(INPlayMediaIntentResponse(code: .success, userActivity: nil))
        }
    }

    // MARK: - 搜索 / 匹配

    /// 网易云 + 波点并行搜索后去重，和 App 内搜索页同一个做法。
    private static func search(_ keyword: String) async -> [Song] {
        let netTask = Task { (try? await NeteaseAPI.search(keyword, limit: 15)) ?? [] }
        let bdTask = Task { (try? await BodianAPI.search(keyword, limit: 15)) ?? [] }
        let net = await netTask.value
        let bd = await bdTask.value
        var seen = Set<String>()
        var result: [Song] = []
        for s in net + bd {
            let key = "\(s.source)|\(s.id)"
            if seen.insert(key).inserted { result.append(s) }
        }
        return result
    }

    /// 把 Siri 给的「歌名 + 歌手」换成真正能播的那首歌：
    /// 先在最近播放 / 收藏里找（离线也能播），找不到再联网搜索。
    private static func resolveSong(title: String, artist: String) async -> Song? {
        guard !title.isEmpty else { return nil }
        func matches(_ s: Song) -> Bool {
            guard s.name.compare(title, options: [.caseInsensitive, .diacriticInsensitive]) == .orderedSame else { return false }
            // Siri 没说歌手时只比歌名；说了就要求歌手也对得上
            guard !artist.isEmpty else { return true }
            return s.artist.range(of: artist, options: [.caseInsensitive, .diacriticInsensitive]) != nil
        }
        let local = Store.shared.state.recent + Store.shared.state.favorites
        if let hit = local.first(where: matches) { return hit }
        let found = await search(title)
        if let exact = found.first(where: matches) { return exact }
        // 歌名对不上时退一步用第一首搜索结果：Siri 的识别结果常常带多余的后缀
        return found.first
    }

    /// `INMediaItem.identifier` 用 `song.key`，Siri 后续把同一项再送回来时能直接对上。
    private static func mediaItem(for song: Song) -> INMediaItem {
        INMediaItem(identifier: song.key, title: song.name, type: .song, artwork: nil,
                    artist: song.artist.isEmpty ? nil : song.artist)
    }

    // MARK: - 捐赠播放记录（建议的来源）

    /// 用户每次在 App 内开始播放时调用：把「在听什么」告诉系统。
    ///
    /// 系统用它来生成「连上耳机后建议继续播放」这类主动建议。系统排除音乐视频 / 电影 / 新闻等类型，
    /// 纯音乐（`.song`）在建议范围内。
    static func donatePlayback(song: Song) {
        let item = mediaItem(for: song)
        let intent = INPlayMediaIntent(mediaItems: [item], mediaContainer: nil, playShuffled: nil,
                                       playbackRepeatMode: .none, resumePlayback: true,
                                       playbackQueueLocation: .now, playbackSpeed: nil, mediaSearch: nil)
        let interaction = INInteraction(intent: intent, response: nil)
        interaction.donate { _ in }
    }
}

/// 让 SiriKit 在 App 内直接找到处理者（iOS 14+，不需要 Intents 扩展）。
extension SiriMediaHandler: INPlayMediaIntentHandling {}
