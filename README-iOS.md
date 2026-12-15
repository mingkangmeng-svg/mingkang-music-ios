# 明康音乐 iOS 版（Xcode 工程源码）

照着安卓版 v1.0.6 的 UI 与操作逻辑写的原生 iOS 工程：Swift + UIKit，纯代码布局（没有 Storyboard/SwiftUI），支持 iPhone 与 iPad、竖屏与横屏。

- 应用名：我的音乐（`CFBundleDisplayName`，Siri 按这个名字识别 App）
- Bundle ID：`com.mingkang.music`
- 版本：1.2.10 (1210)
- 最低系统：iOS 17.0
- 工程文件：`MingkangMusic.xcodeproj`（用 Xcode 打开，已带共享 Scheme `MingkangMusic`）

## 0.15 修复液态玻璃消失（iOS 26 圆角适配）

- **根因**：iOS 26 的 `UIGlassEffect` **不认 `layer.cornerRadius`**，必须用 `UIVisualEffectView.cornerConfiguration`。原先播放岛、账号卡片、Toast、底部 Dock 与选中镜片都还在用 `layer.cornerRadius`，真机上玻璃会退化成直角 / 胶囊形，看起来就是「液态玻璃消失了」。
- **统一圆角入口**：新增 `LiquidGlass.setCornerRadius(_:on:)` 与 `GlassBackground.setCornerRadius(_:)`，iOS 26 走 `cornerConfiguration = .corners(radius: .fixed(_:))`，低版本退回 `layer.cornerRadius`；`GlassBackground` 内部带半径缓存，布局反复调用不会重复写系统。
- **播放岛染色修正**：`UIGlassEffect.tintColor` 是「染在玻璃上的色调」，原先 0.82 alpha 的白色会把玻璃糊成一块白板、质感全无。iOS 26 改为 0.18 的极淡提亮；低版本仍用较实的白色保证文字可读。
- **播放岛描边按版本区分**：iOS 26 的玻璃自带边缘高光，不再叠加 0.5pt 的 layer 描边（叠上去只会变成生硬的 1px 线）；低版本保留描边。
- **修复范围**：播放岛、账号卡片、Toast、底部 Dock 底板与选中镜片全部切到新入口。

## 0.14 修复灵动岛在应用内显示

- **灵动岛不再在应用内常驻**：原先前台只「保留 Now Playing 身份」而不清空，系统因此会在灵动岛里一直显示媒体卡片。现在 App 回到前台（`sceneDidBecomeActive`）时彻底注销身份——`nowPlayingInfo = nil` 且 `playbackState = .stopped`，灵动岛、锁屏、控制中心都不再展示媒体卡片。
- **后台 / 锁屏照常显示**：`sceneDidEnterBackground` 仍然完整发布歌名、歌手、封面、进度、歌词与播放状态，锁屏、控制中心、灵动岛在退出应用后一切正常。
- **注销改为幂等**：新增 `nowPlayingCleared` 标记。前台每次切歌、歌词刷新、封面到达都会走到 `updateNowPlaying`，幂等后不会反复读写系统的 `nowPlayingInfo`（系统读回时会复制 / 规范化其中的对象）。
- **路由变化同步生效**：前台断开 AirPlay / 车机后也会重新评估并注销身份，避免灵动岛残留上一轮发布的卡片。
- **AirPlay / 车机例外保留**：接着外部显示设备时前台仍完整发布，接收端不会停在「未知音频」。
- **已知取舍**：前台注销身份后，系统在**前台期间**认不出「谁是当前正在播放的 App」。前台本来就不该有卡片；后台 / 锁屏时会重新完整发布，那里的点击仍然能回到 App。

## 0.13 首页每日推荐改为网易云日推（一天只刷新一次）

- **推荐来源改为网易云每日推荐**：首页不再走波点推荐，优先调用 `NeteaseAPI.dailySongs(cookie:)`（`/weapi/v1/discovery/recommend/songs`）取网易云当天的每日推荐；未登录网易云 / 接口失败时仍退回波点推荐，再不行用本地已下载歌曲兜底。
- **一天只刷新一次**：网易云日推每天早上 6:00（北京时间）才换一批，所以取到的结果连同「推荐日」一起落盘到 `state.json`（新增 `dailyCache` / `dailyCacheDay` / `dailyCacheSource` / `dailyNeteaseTriedDay`）。当天再次打开 App、从后台回来、切到别的页面再回首页，都直接复用同一份缓存，不重新请求、顺序不变。
- **推荐日以北京时间 6:00 为界**：`Store.dailyDayKey()` 把时间往前拨 6 小时再按北京时间取日期，6:00 之前仍算前一天的推荐，跨过 6:00 才重新取。
- **从后台回来不再丢弃推荐**：原先每次回到前台都会丢弃快照重新拉一批，现在缓存有效期内直接沿用。
- **登录后自动升级**：先以未登录状态拿到兜底推荐、随后登录网易云时，首页会自动换成网易云当天的每日推荐；接口失败退回兜底后当天不再重试，保证一天最多请求一次网易云日推。

## 0.12 播放岛精简与热搜榜去序号

- **首页播放岛去掉底部进度条**：移除 `MiniPlayerView` 的 `UIProgressView`、对应的 `FrameTicker` 定时器以及 `updateProgress` / `syncProgressTicker` / `didMoveToWindow` 等相关逻辑，播放岛不再有实时进度线，也不再为一条细线跑定时器。
- **播放岛封面去掉跳动音柱**：移除播放岛封面右下角的 `PlayingBarsView`（音波跳动条）及其显示 / 动画控制，封面恢复干净的圆角方块；列表歌曲行（`SongRowView`）的跳动音柱保持不变。
- **搜索页热搜榜不再显示序号**：移除 `HotSearchRowControl` 左侧的序号徽标与序号文字，热搜词直接从卡片左侧 18pt 起排；第 1 名的「热」标签与前三名的字重 / 颜色层级保留，骨架占位卡片同步去掉左侧序号方块。
- 播放岛的播放 / 暂停、下一首、封面呼吸、换歌淡入等行为均未改动。

## 0.11 播放卡片优化（灵动岛行为沿用 1.1.19）

- **底部播放卡片**：改为更清晰的白色玻璃底板与细描边，封面增加播放跳动条，底部新增实时进度线；进度以最高 4Hz 低频刷新，暂停、离开窗口或无歌曲时停止，不持续跑满高刷屏。
- **操作与无障碍**：播放 / 暂停按钮会同步更新无障碍名称，下一首按钮降低视觉重量，封面、标题、歌手和播放键的信息层级更明确。
- **灵动岛行为移植**：本工程的灵动岛 / Now Playing 发布逻辑已整体移植为 **1.1.19 版本的行为**（见下方「灵动岛行为说明」），不再使用 1.2.5 的前台状态同步与回跳优化。
- **外部显示设备**：AirPlay / CarPlay 在前台也继续发布完整歌名、歌手、封面、歌词与进度，路由切换时保留强制重发与延迟补发。
- 本工程使用的是 **iOS 系统媒体灵动岛**，紧凑与展开样式由系统统一控制；没有引入另一套会与锁屏控制冲突的 ActivityKit 卡片。

### 灵动岛行为说明（移植自 1.1.19）

- **仅在退出应用 / 锁屏后完整发布**：`sceneDidEnterBackground` 时调用 `Player.setNowPlayingVisible(true)` 完整发布歌名、歌手、封面、进度、歌词与播放状态；`sceneDidBecomeActive` 回到应用内时调用 `setNowPlayingVisible(false)`，前台**不再刷新** Now Playing 内容。
- **前台注销媒体身份**（0.14 起）：前台会清空 `nowPlayingInfo` 并把 `playbackState` 置为 `.stopped`，灵动岛不在应用内常驻；只在真的没有歌在播（停止 / 队列清空）时同样注销。注销后前台点灵动岛只展开、不激活 App，后台 / 锁屏发布后点击仍能回到 App。
- **前台切歌 / 播放暂停不再同步到灵动岛**：这是与 1.2.5 的主要差异——1.2.5 会在前台同步切歌与播放状态，1.1.19 不做同步，灵动岛卡片在前台可能停留在上一首或旧状态，退到后台 / 锁屏后才会更新为最新内容。
- **不提前发布**：已移除 1.2.5 在 `sceneWillResignActive` 中的提前发布，媒体卡片只在真正进入后台 / 锁屏后出现。
- **封面与预取**：还原为 1.1.19 的封面对象赋值方式（每次就绪即新建 `MPMediaItemArtwork`），并移除 1.2.5 新增的「上一首封面预热」与换歌时的额外 `prefetchNext()` 调用。
- **路由变化**：还原为 1.1.19 的处理——仅在接着 AirPlay / 车机（`shouldPublishNowPlaying`）时重发元数据，不再无条件补发 `applyExternalMetadata`。

## 0.10 Siri 播放与耳机连接建议

新增 `SiriSupport.swift`，用 SiriKit 的媒体意图接入，不需要 Intents 扩展（iOS 14+ 可以在 App 内直接处理）。

**Siri 直接点歌**

- 可以说「使用我的音乐播放 晴天」「用我的音乐播放 周杰伦的歌」这类指令。
- **Siri 靠 App 显示名识别 App**：`CFBundleDisplayName` 已从「音乐」改成「我的音乐」，所以「使用我的音乐播放 XXX」能被正确路由到本 App（桌面图标下的名字也会随之变成「我的音乐」）。
- 另在 Info.plist 加了 `INAlternativeAppNames`（别名「明康音乐」「音乐」）。Apple 文档写明别名只对带 Intents 扩展的 App 生效，本工程无扩展，所以真正起保证作用的是显示名，别名只是补充。
- 流程：`resolveMediaItems` 按歌名 / 歌手并行搜网易云 + 波点，把前几首列给 Siri 选 → `confirm` 回传歌名歌手让 Siri 界面显示 → `handle` 交给 App 真正开播。
- 优先在最近播放 / 收藏里匹配（离线也能播），匹配不上再联网搜索；歌名对不上时退一步用第一条搜索结果。
- Info.plist 新增 `INIntentsSupported`（`INPlayMediaIntent`）、`INSupportedMediaCategories`（`INMediaCategoryMusic`）、`NSSiriUsageDescription`。
- `AppDelegate` 实现 `application(_:handlerFor:)`，并设置 `INMediaUserContext`（资料库数量 = 收藏 + 最近播放），让 Siri 说「播放一些音乐」时把这个 App 算进候选。

**耳机连接时的「继续播放」建议**

- 每次开播都会捐赠一个包含 `INPlayMediaIntent` 的 `INInteraction`，告诉系统「用户在听什么」。
- 系统据此学习收听习惯，在连上耳机、锁屏、控制中心主动建议「继续用明康音乐播放」。

> 这条建议**没有任何 API 可以直接触发**，只能靠捐赠积累。装上后需要正常播放几次、积累一些记录，系统才会开始给出建议；出现时机完全由系统决定，不保证每次连耳机都弹。
>
> 另外：建议本身还需要 Xcode 的 Project Editor 里勾选 Supported Intents 的媒体类别（已通过 Info.plist 等价配置）。若真机上始终不出现，请检查「设置 > 明康音乐 > Siri 与搜索」是否已开启。

## 0.9 灵动岛点击不打开 App 与收藏按钮

**点击灵动岛只展开、不启动 App**

1.1.16 为了让灵动岛在前台不常驻媒体卡片，在 `sceneDidBecomeActive` 里立刻把 `nowPlayingInfo` 置 nil、`playbackState` 设成 `.stopped`。这等于注销了 App 的「Now Playing App」身份，而系统点灵动岛 / 锁屏标题时正是靠这个身份反查该激活哪个 App，身份没了就只剩展开。

- **前台保留身份、后台才刷新内容**：现在只在真的没有歌在播（停止 / 队列清空）时才注销身份；前台不再清空也不再反复刷新内容，退到后台 / 锁屏时才完整发布。代价是前台播放时灵动岛可能重新显示媒体卡片——这是「点击能打开 App」的必要条件。
- **路由变化不再清空身份**：之前路由回调里还有一处无条件 `clearNowPlaying()`，现在一并去掉。
- **显式接收远程控制事件**：补上 `UIApplication.shared.beginReceivingRemoteControlEvents()`，这是成为 Now Playing App 的资格条件之一。

> 注意：若以上改完点击仍不启动 App，多半是**签名问题**而非代码问题——侧载 / 重签名后 Bundle ID 必须与 `application-identifier` 完全一致，系统才会放行动态岛与锁屏标题的跳转。

**锁屏 / 控制中心 / 灵动岛新增收藏按钮**

- 注册 `MPRemoteCommandCenter.likeCommand`（标题「收藏」），点了与 App 内点 ♡ 完全等价：写本地收藏、已登录网易云时同步云端、列表与播放页的 ♥ 跟着刷新。
- `isActive` 跟随当前歌曲的收藏状态：切歌、App 内点 ♡、系统里点收藏，三处任意一处变化都会同步按钮的空心 / 高亮。
- 明确关闭 `dislikeCommand`、`bookmarkCommand`、`ratingCommand`，系统才知道展开的卡片里不该出现这些按钮。

## 0.8 封面加载提速（播放页 / AirPlay）

同一张封面以前要下三次、且三条链路互不共享缓存：播放页封面 1024、播放页背景 300、锁屏 / AirPlay 1024（走另一个会话和另一套磁盘缓存）。现在：

- **封面只下一次**：锁屏 / AirPlay 的封面改走 `ImageLoader` 的同一个会话与磁盘缓存，播放页下过的 1024 封面直接命中；同一地址并发请求做了去重，播放页与锁屏同时要图也只发一个请求。
- **播放页背景不再单独请求**：背景模糊图直接复用播放页已加载的那张封面，省掉一次 300px 请求。
- **去掉失败后 0.8 秒的干等**：1024 失败立刻退 600，弱网下封面不再拖好几秒。
- **AirPlay 封面 JPEG 不再在主线程编码**：1024 大图编码要几十毫秒，以前每次写 `externalMetadata` 都在主线程同步编码；现在改为后台按需编码并缓存，还没编好时先发文字元数据、编好再补写，主线程不卡。

## 0.7 AirPlay「未知音频」与锁屏歌词封面不及时（本次修复）

- **AirPlay 不再显示「未知音频」/ 信息滞后**：音频走系统路由时，AirPlay / 车机接收端读的是 `MPNowPlayingInfoCenter`，`AVPlayerItem.externalMetadata` 在这条通路上不会送达。1.1.16 为了修灵动岛把前台 `nowPlayingInfo` 一律清空，接收端因此长期拿不到任何信息。现在只要当前路由是 AirPlay / CarPlay，前台也照常发布；没有外部显示设备时前台仍然清空，灵动岛不会常驻媒体卡片。
- **路由变化时强制重发元数据**：接入 AirPlay / 车机时立刻重发歌名 / 歌手 / 封面 / 歌词，并在 0.6 秒、2 秒各补发一次（接收端握手有快有慢），不再被「内容一致就跳过」挡住。
- **锁屏封面不再被系统内存回收清空**：封面内存缓存从 `NSCache` 换成自己的强引用 LRU（12 张 / 56MB）。`NSCache` 在后台 / 锁屏的内存压力下会被系统整体 purge，导致锁屏切歌时下一首封面必然 miss、重新走网络下载解码，表现为封面迟迟不换。
- **锁屏歌词在换歌第一时间就开始拉**：以前要等 `attach()`（播放地址解析完，无损还要整首下载完）才请求歌词；现在换歌时就并行发起，并且下一首的歌词与封面在当前歌开播后立即预取（后台不再推迟 1.2 秒）。
- **不再每次整份重写 nowPlayingInfo**：改为以自己上一次写入的字典为基底做比较。以前每次从系统读回字典再比较，系统会复制 / 规范化其中的对象（尤其 `MPMediaItemArtwork`），几乎永远判定「不相等」，于是每次刷新都整份重写、连带封面被系统重新处理，锁屏封面与模糊背景反复重建并被系统节流。切歌、封面到达、路由变化、歌词到达这四个时机才强制写入。
- **封面过渡窗口从 1 秒缩到 0.4 秒**：这段时间内推迟歌词行刷新是为了不打断锁屏模糊背景过渡，但 1 秒足以让锁屏歌词明显滞后。

## 0.6 1.1.16 灵动岛与首页封面修复

- **AirPlay 使用后不再把灵动岛留在 App 内**：回到前台以及后续路由变化时都会主动清理旧的 `nowPlayingInfo`，不再因 AirPlay 仍连接而跳过清理；后台 / 锁屏媒体信息与远程控制保持正常，AirPlay 接收端继续使用 `AVPlayerItem.externalMetadata` 显示歌曲与封面。
- **首屏封面预取**：首页布局前启动前 12 张已有直链封面的预取，滚动时只继续预取视口之后 6 张；滚远后可取消预取订阅，避免整页无差别下载。
- **图片请求合并与优先级**：相同 URL 和解码尺寸只发一次网络请求，卡片、迷你播放器与预取共享结果；卡片进入可视区域后自动把预取请求提升为高优先级，单个卡片复用不会取消其他视图仍在使用的请求。
- **列表小图按需下载与解码**：波点推荐接口同时提供 800px 与 240px 封面，列表 / 迷你播放器改取 240px，不再为 56pt 显示尺寸下载约 6 倍体积的大图；播放页仍使用 800px 高清图。解码直接由 ImageIO 生成目标尺寸，不再先完整解码原图，56pt 列表封面按 240px 缓存，播放页高清封面保持不变。
- **推荐接口并行**：登录网易云时，每日推荐与波点推荐并行请求，减少首页列表和封面开始加载前的等待。

## 0.5 不再弹播放错误

- 无损/FLAC 歌曲一开始就先落盘再播，不再走 AVPlayer 流式加载；其他歌曲播放失败时静默改为下载后播放，不弹错误提示，只有全部办法都失败才跳歌。

## 0.4 「资源超出最大大小」

- 在线播放失败后，先把整首歌流式下载到临时目录再用本地文件播放（绕开 AVPlayer 的网络加载）；仍失败再按 无损 → 极高 → 标准 逐级降音质，最后才跳歌。

## 0.3 流畅度与编译修复

- 编译修复：`AVPlayerItem.externalMetadata` 声明在 AVKit 里，`Player.swift` 补 `import AVKit`；`Services.swift` 补 `import ImageIO`。
- 切歌预加载：当前歌开始播放后，提前解析下一首地址（随机模式也提前抽好）并预热连接，切歌几乎没有等待。

## 0.2 界面与动画

- 迷你播放器、Toast 改为玻璃材质：iOS 26+ 自动使用系统 Liquid Glass，低版本退回毛玻璃；Dock 原本就已适配。
- 新增通用 `GlassBackground` 和 `addSpringPress`，按钮按下缩小、松手弹簧回弹；播放页封面伸缩改为弹簧动画。
- 迷你播放器播放/暂停图标和换歌标题加了交叉淡入；卡片圆角改为连续曲线。

## 0.1 1.0.11 追加修复

- 个别歌曲提示「文件过大」等而播不了：播放失败后按 无损 → 极高 → 标准 逐级降音质自动重试，仍失败再跳下一首。
- AirPlay 不显示封面/歌手：播放项补上 `externalMetadata`（歌名、歌手、专辑、封面），封面加载完成后再补进；锁屏信息补上 `MediaType=audio`，换歌时先清旧封面。

## 0. 1.0.7 修复了什么

| 问题 | 原因 | 处理 |
| --- | --- | --- |
| 点歌播放必闪退 | `Player.start()` 里的 `Task { await playCurrent() }` 调的是 nonisolated 的 async 方法，Swift 会把它调度到全局并发队列：`Store` 写入、`.playerState` / `.libraryChanged` 通知、迷你播放器刷新（改 `UIImageView`、重建 `UIStackView`）全在后台线程执行，UIKit 后台线程被改 → `EXC_BAD_ACCESS` | `Player` 整体改为 `@MainActor`；所有 KVO / 通知 / 遥控回调用 `Task { @MainActor in }` 回到主线程；`Store` 与下载模块的通知统一走 `postOnMain()`；`MainViewController` 的两个通知回调再加一层主线程兜底 |
| 迷你播放器与底部 Dock 重叠、文字被「洗白」 | 竖屏时迷你播放器按 `安全区底部 + 4` 定位（`y = h-104`），而标签栏从 `h-88` 开始，两者重叠 46pt；且标签栏后添加、半透明，盖住了播放器下半截 | 迷你播放器改为「标签栏顶边 − 8 − 62」定位，永远贴在 Dock 上方；标签栏先添加、播放器后添加并 `bringSubviewToFront`，层级不再互相污染；列表可视区域同步收窄，最后一行不会被挡住 |
| 播放失败会无限跳歌 | 失败重试与自动下一首没有熔断 | 连续失败 3 次即停止并提示，不再死循环跳歌 |
| 缓冲瞬间播放/暂停图标乱跳 | 用 `timeControlStatus == .playing` 判断图标 | 新增 `Player.isActive`（含缓冲态），界面图标不再闪 |
| 锁屏/控制中心信息不刷新 | 只更新了 nowPlayingInfo，没有更新 `playbackState` | 同步 `MPNowPlayingInfoCenter.playbackState`，进度、时长、封面一起刷新 |
| 拔耳机后突然外放 | 没有处理音频路由变化 | 监听 `routeChangeNotification`，耳机拔出自动暂停 |
| 后台线程写 `Store` | 下载流程在后台任务里直接改本地索引 | 下载/补封面歌词的状态写入统一 `await MainActor.run` |

> 说明：本工程是在 Linux 环境里手写的，无法在当前环境调用 Xcode 编译/签名，所以交付的是**可直接在 Mac 上打开构建的完整 Xcode 工程源码**，不是已签名的 `.ipa`。下面第 2、3 步在 Mac 上几步即可得到 IPA。

## 1. 功能对照（与安卓版一致的部分）

| 模块 | 说明 |
| --- | --- |
| 主界面 | 首页 / 搜索 / 我的 三标签，顶部 36pt 大标题 + 右上角「登录」胶囊（登录后变头像，点头像弹出 账号 / 设置），搜索框 + 红色「搜索」 |
| 首页 | 每日推荐（登录网易云时取猜你喜欢 + 波点推荐合并，未登录时只有波点推荐；失败时推荐本地歌曲）、顶部深色「热歌榜」卡片，热歌榜先显示缓存再后台刷新（网易云热歌榜 + 波点推荐），带返回 |
| 搜索 | 最近搜索（最多 3 条，可清空）、热搜榜（前 3 名红色序号）、网易云 + 波点同时搜索后「原唱优先、两源交替」合并 |
| 我的 | 我的收藏（网易云 + 波点合并去重）、最近播放、本地歌曲、设置；「网易云我的歌单」同步（排除「喜欢的音乐」）并可进入歌单详情；登录波点后自动同步波点收藏 |
| 歌曲行 | 封面 56、歌名 16 粗体、VIP 徽标、副标题「波点 · 歌手 · 专辑」、下载按钮（已下载变绿色 ✓）、♡ 收藏、右滑快速下载、收藏页可点 ••• 删除本地下载 / 收藏 |
| 收藏页 | 标题旁 ••• 菜单「下载全部歌曲」；超过 10 首出现「在歌单里搜索歌曲」筛选框 |
| 播放 | AVPlayer 队列播放、顺序 / 随机 / 单曲循环、上一首（>4 秒回到开头）、下一首、拖动进度、后台播放、锁屏与控制中心信息及远程控制、来电/音频中断恢复 |
| 音源 | 网易云 weapi（AES-128-CBC ×2 + 无填充 RSA，CommonCrypto + 自写大整数）、波点（kuwotest 签名）；波点歌曲优先用网易云同名同主艺人同长度（±12 秒）的「双胞胎」播放地址与封面歌词，没有再用波点自身地址 |
| 播放页 | 封面 / 歌词双页（左右滑或点封面切换），歌词只在点中文字时跳进度、点空白处回到封面；封面下拉 >120pt 关闭；圆点指示；爱心收藏；竖屏手机布局 + 横屏两栏布局；30Hz 刷新进度与歌词高亮 |
| 账号 | 网易云：手机验证码登录（60 秒倒计时）、密码登录、扫码登录（2 秒轮询，800/802/803）；波点：扫码登录（二维码内容为波点登录页 URL，2.5 秒轮询，2 过期 / 3 确认后登录并合并收藏）；两个账号互相独立，可分别退出 |
| 设置 | 账号与登录状态、播放模式、播放音质 / 下载音质、管理已下载歌曲、删除全部本地歌曲 |
| 下载 | 音频 + 500px 封面 + 歌词三件套保存到「文件」App 可见的 `Documents/Music`（歌名 - 歌手.mp3/.jpg/.lrc + index.json），本地优先播放，旧文件自动补齐封面与歌词 |
| 横屏 | 左侧 92pt 竖向标签栏（胶囊高亮），右侧内容限宽 720 居中，迷你播放器在底部居中 |

## 2. 在 Mac 上构建

1. 安装 Xcode（App Store 或 Apple Developer 下载，建议 Xcode 16 及以上；编译 Liquid Glass 分支需要 Xcode 26）。
2. 解压源码，双击 `MingkangMusic/MingkangMusic.xcodeproj`。
3. 选中左侧工程 `MingkangMusic` → Target `MingkangMusic` → **Signing & Capabilities**：
   - 勾选 **Automatically manage signing**；
   - **Team** 选你的 Apple ID（Personal Team 即可，免费账号签名有效期 7 天）；
   - Bundle Identifier 默认 `com.mingkang.music`，如与别人冲突可改成 `com.你的名字.mingkangmusic`（不需要改代码）。
4. 顶部设备选择一台 iPhone（真机需信任开发者证书：设置 → 通用 → VPN与设备管理 → 信任）或模拟器，按 ⌘R 运行。
5. 真机首次运行后，如需后台播放正常，请在系统设置里确认没有开启低电量限制即可。

## 3. 打包成 IPA

### 方式 A：Xcode 归档（有付费开发者账号推荐）

1. 菜单 **Product → Archive**；
2. Organizer 里点 **Distribute App → Ad Hoc / Development / App Store Connect**，导出 `.ipa`；
3. 没有付费账号时，用 Xcode 的 **Product → Archive** 后选 **Distribute App → Development** 也可以导出带 7 天有效期的 `.ipa`（需在设备上信任证书）。

### 方式 B：命令行（免费账号也能出 IPA）

```bash
cd MingkangMusic
xcodebuild -project MingkangMusic.xcodeproj -scheme MingkangMusic \
  -configuration Release -sdk iphoneos -derivedDataPath build \
  -allowProvisioningUpdates \
  DEVELOPMENT_TEAM=你的TeamID \
  CODE_SIGN_STYLE=Automatic build

mkdir -p Payload
cp -R build/Build/Products/Release-iphoneos/MingkangMusic.app Payload/
zip -qr MingkangMusic.ipa Payload
```

得到的 `MingkangMusic.ipa` 即安装包，可用 Apple Configurator、爱思助手、AltStore、Sideloadly 等工具安装到设备。

### 方式 C：不签名 IPA + 侧载工具重签（没有 Mac 时的常见做法）

```bash
# 在 Mac 上只构建不签名：
xcodebuild -project MingkangMusic.xcodeproj -scheme MingkangMusic \
  -configuration Release -sdk iphoneos -derivedDataPath build \
  CODE_SIGNING_ALLOWED=NO CODE_SIGNING_REQUIRED=NO build

mkdir -p Payload
cp -R build/Build/Products/Release-iphoneos/MingkangMusic.app Payload/
zip -qr MingkangMusic-unsigned.ipa Payload
```

把 `MingkangMusic-unsigned.ipa` 拖给 **Sideloadly / AltStore / 爱思助手**，用你自己的 Apple ID 重签后即可安装（免费账号 7 天后需重签）；越狱或 TrollStore 设备可直接安装未签名包。

## 4. 源码结构

```
MingkangMusic/
├── MingkangMusic.xcodeproj/          Xcode 工程（含共享 Scheme）
└── MingkangMusic/
    ├── AppDelegate.swift             启动、后台音频会话
    ├── SceneDelegate.swift           窗口与隐藏导航栏的 NavController
    ├── MainViewController.swift      三标签主界面、首页/搜索/我的、列表、收藏/歌单、下载与收藏菜单
    ├── PlayerViewController.swift    播放页（封面/歌词、竖屏与横屏布局）
    ├── Pages.swift                   设置、音质、播放模式、本地管理、账号与登录（验证码/密码/扫码/波点扫码）
    ├── UIComponents.swift            歌曲行、入口行、设置行、迷你播放器、标签栏、卡片等组件
    ├── Player.swift                  AVPlayer 播放引擎、队列、播放模式、锁屏控制
    ├── NeteaseAPI.swift / Weapi.swift        网易云接口与 weapi 加密
    ├── BodianAPI.swift / CryptoUtil.swift    波点接口、MD5
    ├── Services.swift                封面/歌词解析与加载、双胞胎匹配、歌词 LRC 解析
    ├── Downloads.swift               下载与本地文件管理、封面歌词补齐
    ├── Store.swift                   状态持久化（收藏、最近、设置、账号、缓存、本地索引）
    ├── Models.swift                  Song / Quality / PlayMode 与双源合并规则
    ├── HTTP.swift                    网络封装
    ├── Theme.swift                   配色、通用控件、Toast
    ├── Info.plist                    后台音频、文件共享、横竖屏、ATS
    └── Assets.xcassets               App 图标（18 个尺寸，来自安卓版图标）
```

## 5. 与安卓版的已知差异

- 安卓设置里的「语言」页与账号页的「扫码不行？打开官方网页登录（内置 WebView）」在 iOS 版未实现（系统 WebView 登录拿 Cookie 的方式与安卓不同，且非必需路径）。其余登录方式（网易云验证码、密码、扫码；波点扫码）均已实现。
- 下载目录在 iOS 上是应用沙盒的 `Documents/Music`（开启文件共享后可在「文件」App 的「我的 iPhone → 明康音乐」里看到），而不是安卓的 `Android/data/.../downloads`。
- iOS 后台保活由系统 `UIBackgroundModes: audio` 提供，与安卓前台服务不同；被系统强杀后不会自动续播。
- 安卓的离线本地推荐、热歌榜缓存等逻辑保持一致；首次启动时无播放记录，迷你播放器显示「未播放」。

## 6. 常见问题

- **编译报 Signing 错误**：在 Signing & Capabilities 里选一个 Team（自己的 Apple ID 即可），或把 Bundle ID 改成唯一的。
- **波点歌曲不能播放**：未登录时波点只给部分歌曲试听权限；在「我的 → 设置 → 账号与登录」扫码登录波点，或优先播放与网易云匹配的版本。
- **下载的歌曲在哪里**：系统「文件」App → 浏览 → 我的 iPhone → 明康音乐 → Music，里面有 mp3、jpg、lrc 和 index.json。
- **锁屏没有封面/歌词**：锁屏控制依赖系统「音乐」的正在播放信息，封面异步加载，稍等一两秒即可。

## 7. 1.0.7 改动清单（按文件）

| 文件 | 改动 |
| --- | --- |
| `Player.swift` | 重写为 `@MainActor`；KVO / 通知 / 遥控命令全部回到主线程；播放项只订阅 `.status` 的 `.new`（去掉 `.initial` 的同步重入）；新增 `activateSession()`、`isActive`、连续失败熔断、耳机拔出暂停、`playbackState` 同步；`seek` 增加时长钳制 |
| `MainViewController.swift` | 迷你播放器改为贴在标签栏上方布局，标签栏/播放器层级与添加顺序修正，列表可视区域同步收窄；`.playerState` / `.libraryChanged` 回调增加主线程兜底 |
| `Theme.swift` | 新增 `postOnMain()`（通知统一主线程发出）、`mkKeyWindow()`（iOS 15 起的 key window 取法）；Toast 浮到「标签栏 + 播放器」上方 |
| `Store.swift` / `Downloads.swift` / `Pages.swift` | 所有 `.libraryChanged` 改走 `postOnMain()`；下载与补封面写本地索引改到主线程（`MainActor.run`） |
| `UIComponents.swift` | 迷你播放器用 `Player.isActive` 决定播放/暂停图标，`shadowPath` 跟随圆角 |
| `PlayerViewController.swift` | 同步使用 `isActive`，缓冲时图标不再闪 |
| `Info.plist` / `Pages.swift` | 版本号 1.0.7 (107) |

> 构建方式与 1.0.6 完全一致，见第 2、3 节。


## 8. 1.0.8 改动清单：适配 iOS 26/27 液态玻璃 Dock

### 效果

- **悬浮胶囊 Dock（竖屏）**：不再是贴底的整条白栏，改成左右留 18pt、离安全区 8pt 的悬浮胶囊（高 62、最大宽 380），带柔和投影，列表从它后面透过去。
- **横屏左侧导轨**：同样改成悬浮玻璃胶囊，垂直居中，列表区域自动让开。
- **真液态玻璃材质**：iOS 26+ 自动使用系统 `UIGlassEffect`（`isInteractive = true`，按压/拖动有高光和液态反馈）；选中项是一块带主色 tint 的玻璃「镜片」，切换时用弹簧动画滑过去；支持在 Dock 上左右（横屏上下）拖动，镜片跟手，松手吸附到最近的标签。
- **图标 + 文字**：三个标签改为 SF Symbols（house.fill / magnifyingglass / person.fill）+ 10.5pt 标签，选中为主色、未选中为灰色；按下图标有缩放回弹和触感反馈。
- **低版本降级**：iOS 14–25 上退回 `UIBlurEffect(.systemThinMaterialLight)` + 半透明白 + 白色描边 + 胶囊镜片，观感一致，不会出现空白栏。
- **衔接调整**：迷你播放器改为停在悬浮 Dock 上方 10pt；Toast 上移到「Dock + 播放器」之上；列表高度铺到屏幕底部并用 `contentInset` 留出底部空间，最后一行仍可完整滚出。

### 按文件

| 文件 | 改动 |
| --- | --- |
| `Theme.swift` | 新增 `LiquidGlass`：运行时按类名取 `UIGlassEffect`（先判断 setter 再 KVC 赋值），老 SDK 也能编译；Toast 底部避让高度改为按悬浮 Dock 计算 |
| `UIComponents.swift` | 重写 `TabBarView`：玻璃底、选中镜片、图标按钮、拖动切换、按压回弹；新增 `TabItemButton` |
| `MainViewController.swift` | Dock 改为悬浮胶囊 / 左侧悬浮导轨布局；迷你播放器与列表对齐新 Dock；列表延伸到底部并设置 `contentInset` |
| `Info.plist` / `Pages.swift` | 版本号 1.0.8 (108) |

> 构建方式不变。`LiquidGlass` 用运行时反射调用系统类，无需改部署目标（仍为 iOS 14.0），也不依赖 Xcode 版本；在 iOS 26+ 真机上会自动启用系统玻璃，在模拟器/旧系统上走毛玻璃降级。


## 9. 1.0.9 修复：设置项点不动、大音频播不了、歌词滑动打架

### 音质 / 播放模式无法设置

- **根因**：`SettingRowView` 只在创建时传入 `onClick` 才挂 `UITapGestureRecognizer`，而 `QualityViewController`、`PlayModeViewController` 里的行是先 `SettingRowView(...)` 创建、再 `row.onTap = ...` 赋值，结果整行没有任何手势，怎么点都没反应。
- **修复**：`SettingRowView` 始终挂点击手势（`UIComponents.swift`）。
- **顺带让音质真正生效**：
  - `NeteaseAPI.songUrl` 之前不管选什么音质都传 `encodeType: "mp3"`，无损拿不到 FLAC 流；现在无损用 `encodeType: "flac"`，并且按 `lossless → exhigh → higher → standard` 逐级降级请求。
  - 波点音源尊重音质设置：标准优先 128k，其余优先 320k。
  - 切换播放音质后调用 `Player.reloadCurrentForQualityChange()`：当前歌曲立刻按新音质重新取流，保持进度与播放/暂停状态（本地歌曲跳过）。

### 大音频 / 无损音频无法播放

- **无损存成 .mp3**：下载接口无损返回 FLAC 流，旧代码固定写 `<stem>.mp3`，AVPlayer 本地按扩展名解析失败。现在按文件头魔数（`fLaC` / `ID3` / `ftyp` / `OggS` / `RIFF` / ADTS）识别真实格式并按正确扩展名保存；启动时 `Store.repairAudioExtensions()` 自动把历史上错名的文件改回正确扩展名。
- **整首读进内存**：下载从 `HTTP.bytes`（整个文件 Data 读入内存、60 秒超时）改为 `HTTP.downloadFile`（`URLSession.downloadTask` 流式落盘、300 秒超时、断流重试一次），几十 MB 的无损不再容易超时/OOM。
- **无损流播放兜底**：若当前音质为无损、远端 FLAC 流解析失败，`Player.handleFailure()` 自动退一档 `exhigh` 重试一次并提示，不再直接跳歌。

### 歌词滑动有问题

- **根因**：计时器每秒调 `syncLyric` → `scrollToLyric` 用 `setContentOffset(animated:)` 把歌词拉回当前行；用户手动滑动时会被立刻抢回、正在进行的自动滚动动画也会打断手指拖动。
- **修复**：`PlayerViewController` 实现 `UIScrollViewDelegate`：
  - `scrollViewWillBeginDragging` 时暂停自动跟随，并取消正在进行的滚动动画，手指立刻接管；
  - 松手/惯性结束后 4 秒再平滑回到当前歌词行（`scrollViewDidEndDragging` / `scrollViewDidEndDecelerating` 调度）；
  - 点击任意歌词跳转时立即恢复自动跟随；切歌/重新加载歌词/切到歌词页时重置状态；
  - `lyricScroll.contentInsetAdjustmentBehavior = .never`，避免系统自动安全区叠加到手动 `contentInset` 上导致偏移错位。

### 按文件

| 文件 | 改动 |
| --- | --- |
| `UIComponents.swift` | `SettingRowView` 始终挂点击手势 |
| `NeteaseAPI.swift` / `BodianAPI.swift` / `Services.swift` | 音质对应转码格式与逐级降级；波点音质偏好 |
| `Player.swift` | 无损失败降级重试；切换音质保留进度重载 |
| `HTTP.swift` | 新增 `downloadFile` 流式下载 |
| `Models.swift` | 新增 `AudioFormat` 文件头识别 |
| `Downloads.swift` | 流式下载 + 按真实格式命名 |
| `Store.swift` | 启动时自动修复错扩展名音频 |
| `PlayerViewController.swift` | 歌词手动滑动时暂停自动跟随、松手 4 秒后恢复 |
| `Pages.swift` / `Info.plist` | 切换音质触发当前曲目重载；版本 1.0.9 (109) |


## 10. 1.0.10 修复：封面显示 & 歌词点击区域

### 封面显示

- **封面独立自排版**：播放页封面改为 `CoverPageView` 自己算布局——始终是居中的正方形，左右各留 24pt（横屏 12pt），上下自动居中，不再依赖控制器 `layoutSubviews` 的调用顺序，也不会被拉成贴满屏幕宽的非正方形区域（之前截图里封面顶到左右屏幕边缘、上下被放大裁切）。
- **比例与圆角**：封面用 `bounds + center` 摆放、`cornerCurve = .continuous`，与播放/暂停时的 0.86 缩放动画互不干扰；圆角 7.5% 并同步 `shadowPath`。
- **高清封面**：播放页封面请求由 `param=800y800` 提到 `param=1024y1024`，3x 屏上不再发虚；URL 里已有 `param=` 时会替换而不是叠加，并兼容 `//` 与 `http://` 地址。
- **换歌不再残留旧封面**：图片加载器在新地址开始时立刻清空旧图（同时仍用 `loadKey` 防止异步回调串图）；封面未加载/无封面时显示深色圆角块 + 音符占位图标。
- **加载失败兜底**：网络封面 403/404 或图片损坏时，自动通过详情接口（网易云）或双胞胎匹配（波点）重新取一次封面地址；本地封面文件损坏时退回网络封面；都失败时回到占位图标而不是空白。

### 歌词点击区域

- **只有点到文字才跳进度**：`LyricLabel` 重写 `hitTest`，用 `sizeThatFits` 算出文字实际占用的矩形（水平居中，外加 6pt 横向 / 3pt 纵向容差）。点在文字上才触发该行跳转；点在整行左右空白处返回 `nil`，事件落到滚动视图上。
- **点空白切回封面**：空白点击触发 `lyricBlankTap` → `showPage(0)` 切回封面页；歌词之间的空隙、上下留白同样生效。
- 手动滑动歌词暂停自动跟随、松手 4 秒恢复、点歌词后恢复跟随等 1.0.9 的行为保持不变。

### 按文件

| 文件 | 改动 |
| --- | --- |
| `PlayerViewController.swift` | 新增 `CoverPageView`（自排版正方形封面、占位图标、圆角阴影）；`LyricLabel` 增加文字区域 `hitTest`；封面请求 1024；移除旧 `layoutCover` |
| `Services.swift` | `ImageLoader` 换图先清旧图、校验 HTTP 状态、后台解码、失败回调；`loadCover` 增加本地/网络封面失败兜底与详情接口重解析；新增 `normalizeCoverURL` |
| `Info.plist` / `Pages.swift` | 版本号 1.0.10 (1010) |

---

## 1.0.15 修复与优化

- 修复：波点音源播放提示「文件过大」。波点歌曲现在优先使用波点自己的 mp3 地址（不再默认去网易云取无损 FLAC），
  播放前先流式落盘再播，酷我 CDN 不再带网易云 Referer；整文件下载失败时自动改用 1MB 分块 Range 下载。
- 修复：AirPlay 不显示歌名 / 封面 / 歌词。封面元数据补上 JPEG 数据类型；接入 AirPlay / 蓝牙 / 车机时重新发送元数据；
  当前歌词同步到「专辑」行（系统唯一开放给第三方 App 的显示位），播放页与锁屏共用同一份歌词请求。
- 优化：歌名 / 歌手过长时跑马灯滚动显示完整内容。
- 优化：歌词页改为每帧二分定位（原来最多延迟 1 秒）、逐行渐变动画、弹簧滚动、上下边缘渐隐、手指按下时停在当前位置，增加「歌词加载中」状态。

- 修复：暂停时封面异常（缩放只作用在封面图、露出深色底板），现在整张封面卡片一起缩放。
- 优化：歌词字体改为圆体半粗、加大行距与字距。
- 优化：波点歌曲版权受限时，自动换同名其他版本、再退到网易云同名歌；只有试听时会提示。
- 调整：波点音源音质固定为最低档（128k mp3），不随设置变化。
- 调整：歌词行距略微收紧；底部 Dock 栏下移约 12pt。
- 调整：波点音源改为和网易云一样流式边下边播，失败时自动退回先下载再播。
- 调整：波点歌曲恢复与安卓版一致的顺序——优先网易云同名版本（标准音质，不取 FLAC），再用波点自身地址。
- 调整：波点 GET 请求不再携带 JSON body（签名计算不变）。
- 调整：歌词字号缩小为 19、行距再收紧；侧滑返回改为跟手动画（子页面），导航转场期间暂时关闭系统侧滑避免卡死。
- 优化：播放页左边缘右滑返回首页（跟手、圆角、首页从后面缩放浮现）；下拉关闭改为顺势滑出。播放页改为 overFullScreen 弹出。

## 界面与动画优化（基于 1.0.15 源码）

- 移除：设置页最下方的版本说明小字已去掉。
- 新增：页面底层柔光背景（首页红 / 搜索靛蓝 / 我的琥珀），切换标签时颜色平滑过渡；子页面统一使用同款底色。
- 主界面：标题切换淡入、返回按钮弹出/收起动画；搜索框聚焦时描边发光；内容列表（歌曲行、我的页入口、热搜、歌单）分批淡入上浮。
- 热歌榜卡片：重新设计为深色渐变 + 主色光晕 + 缓慢旋转的唱片 + 扫过的高光，按下回弹。
- 歌曲行：按下整行高亮、点歌时封面回弹；收藏爱心弹出动画；下载变为转圈指示器、完成时对勾弹跳；正在播放的歌曲封面右下角显示跳动的音柱。
- 迷你播放器：底部新增播放进度细条，播放时封面轻微呼吸，换歌时标题 / 歌手 / 封面分别淡入。
- Dock：选中图标弹跳，选中镜片加主色柔光。
- 我的页：入口卡片增加彩色图标底；空状态 / 加载状态改为图标化占位与旋转指示器。
- 播放页：背景封面缓慢推近拉远（Ken Burns）；按封面平均色叠加氛围渐变；播放时封面轻微呼吸；主播放按钮加柔光并跟随播放状态变化；进度条支持拖动（轨道变粗、出现滑块、拖动时时间实时预览）；封面 / 歌词切换改为上浮淡入；当前歌词加白色柔光，加载中文字呼吸闪烁。
- 设置/账号/音质页：表单输入框聚焦描边、主色渐变按钮带柔光与弹簧按压、本地管理页卡片化按钮，页面首次进入有顺序入场动画。

## 二次细节优化（动画与侧滑返回）

- 播放 / 暂停图标：不再生硬交叉淡化，改为旧图标缩小旋转淡出、新图标弹簧弹入；主播放按钮外圈扩散一圈柔光，按钮阴影随状态平滑过渡；迷你播放器同步优化。
- 封面 / 歌词指示器：两个圆点固定不动，白色胶囊以弹簧滑行并在途中横向拉伸回弹；点击指示器可直接在封面与歌词间切换。
- 播放页翻页：封面与歌词改为横向跟随方向的滑动切换；封面页左滑也能翻到歌词页；下拉关闭时卡片带圆角与阴影跟手过渡，松手按速度决定关闭或回弹。
- 封面加载统一加淡入过渡；主界面标题切换改为向上淡出、新标题从下方轻轻顶上来。
- 侧滑返回：
  - 修复隐藏导航栏下系统侧滑返回失效的问题：去掉 push 时强制关闭手势的逻辑，改由 `gestureRecognizerShouldBegin` 判断；页面滚动视图不再抢占边缘手势（`require(toFail:)`），设置 / 账号 / 音质等推入页面与首页二级列表都能稳定从左边缘滑回。
  - 主界面二级页返回动画增加弹簧回弹与淡入；播放页左边缘侧滑返回按速度折算进度，松手判定更跟手，并带卡片阴影与圆角过渡。
  - 播放页内歌词滚动、封面下拉手势都让位于左边缘侧滑关闭。

## iOS 26 专用与界面回退

- 最低系统版本上调至 iOS 26.0，构建工作流使用 macos-26；移除 Live Liquid Glass 的老系统毛玻璃降级分支，统一使用系统玻璃材质。（注：文末「构建配置、安全与性能综合修复」已重新将部署目标降到 iOS 17.0 并补回可用性判断与低版本降级。）
- 首页与各子页面背景恢复为原来的纯色（移除柔光渐变背景层，减少渐变合成开销）。
- 热歌榜卡片恢复原来的黑灰渐变样式，去掉旋转唱片与扫光动画。
- 设置等子页面返回按钮整体上移，更贴近状态栏。
- 首页迷你播放器移除底部进度条与对应定时器。
- 底部 Dock 往下移动 6pt（迷你播放器随之联动）。

## iOS 26 Liquid Glass 适配与手势统一

- 点击歌词跳转进度时不再弹出「已跳到 mm:ss」的提示。
- 封面页与歌词页的手势逻辑统一：两页都使用同一条左边缘右滑返回动画（整页跟手右移、圆角与阴影过渡、首页联动缩放）；封面页独有的下拉关闭与封面区域 pan 手势已移除，避免抢占侧滑；横向轻扫可在封面与歌词间切换。
- 返回按钮适配 Liquid Glass：主页返回、设置/账号/音质等子页面返回按钮改用 `UIButton.Configuration.glass()`；播放页关闭按钮改用 `UIButton.Configuration.clearGlass()`（适合深色媒体背景）。
- Dock 按 Apple 文档使用 `UIGlassContainerEffect` 作为容器，把 `UIGlassEffect` 底板与带主色 tint 的选中镜片放入同一容器合并渲染；移除 NSClassFromString 的动态兼容层，直接使用系统 `UIGlassEffect(style:)` 与 `UIGlassContainerEffect` API。

## 头像弹窗、播放页转场与分页圆点

- 头像菜单改为自定义 Liquid Glass 弹窗，锚定在头像左下方（右上角对齐头像右下边缘），以右上角为锚点做弹簧放大淡入，点击空白处缩小淡出关闭。
- 点击首页底部迷你播放器进入播放页时新增转场：播放页从底部带圆角放大上浮淡入，首页在后面轻微缩小；关闭时反向收回（边缘侧滑关闭仍保持跟手拖拽）。
- 播放页封面 / 歌词分页指示器改为两个等大小圆点：当前页为白色圆点（略微放大并带弹簧切换），另一页为灰色圆点，去掉原来的长方形胶囊滑块。

## 应用图标更新

- App 图标更换为新的黑白螺旋音符 Logo：基于用户提供的原图裁剪图案、清理背景噪点并居中排版为白底方块，重新生成 AppIcon 全套尺寸（20–1024pt）。

## 全局配色跟随新图标（黑白单色）

- 配色改为与白底黑图案图标一致的极简单色系：主色由红色改为墨黑（0x111111），主色渐变改为深灰→黑，胶囊底色、页面背景、分割线等全部改为中性灰，移除原偏紫冷灰。
- 首页热搜排名、搜索框聚焦描边、登录按钮、设置页勾选与「已登录」胶囊、VIP 徽标（改为黑底白字）、下载完成勾选、底部 Dock 的选中镜片与柔光均统一为黑 / 白 / 灰层次。
- 播放页封面占位渐变、进度条填充渐变换成中性黑白灰；封面氛围光晕不再提取封面色相，仅按封面明暗生成灰白柔光，收藏爱心在深色背景上改为白色高亮。

## 分页圆点与 Dock 玻璃微调

- 播放页分页指示器改为两个等大的小圆点，不再放大或做缩放动画：封面页左侧白、右侧灰，歌词页右侧白、左侧灰，切换只做颜色过渡。
- 底部 Dock 的选中镜片去掉主色染色（tint），保持系统玻璃原色。

## Dock 液态玻璃镜片

- 底部 Dock 选中镜片按参考图调整为浮起的独立胶囊玻璃：偏灰染色（白 0.52 / alpha 0.28）、白色高光描边与柔和投影，其余保持系统 Liquid Glass 容器结构。

## 分页圆点间距与 VIP 标识

- 播放页分页指示器两个圆点间距由 20pt 缩小到 14pt。
- 移除歌曲列表中的全部 VIP 徽标（同步简化歌名布局，歌名占满整行宽度）。

## 歌词间距、播放键动效、设置页上移与收藏同步

- 歌词左右留白缩小（单行左右内边距 12→6，歌词容器宽度由屏幕宽 -20 改为 -12），长句可显示更宽。
- 播放页中央播放/暂停键动画升级：新图标弹入弹簧更有回弹，切换时外圈改为双圈柔光涟漪（第二圈延迟 0.12s），按钮阴影先鼓后落；迷你播放器图标切换同步使用更柔和的旋转弹入。
- 设置等子页面返回按钮与整体内容再上移约 8pt，返回按钮与标题、标题与副标题间距收紧。
- 移除「网易云我的歌单」功能：删除我的页歌单区块、同步提示与歌单详情页相关代码（SubPage.playlist、loadCloudPlaylists、makePlaylistRow、openPlaylist）。
- 收藏同步优化：新增 `.favoritesChanged` 通知，收藏增删时当前列表所有 ♥ 状态即时更新，正在查看我的页/我的收藏时即时刷新；新增网易云「喜欢的音乐」拉取（`likedSongs` 接口，分批补详情）并在启动、登录、进入我的页/收藏页时自动合并，60 秒冷却避免重复请求；波点收藏同步失败后可重试，合并后广播刷新；收藏页搜索框占位改为「搜索收藏的歌曲」。

## 双语歌词光标、主页流畅度与设置页对齐

- 双语歌词解析：`parseLrc` 按时间戳分组（兼容几十毫秒偏移），按整首歌主语言区分原词与翻译行，`LyricLine` 新增 `isTranslation` 标记。播放页当前行高亮、放大、白色柔光与自动滚动只追踪原词（英文歌追踪英文、中文歌追踪中文），翻译行保持显示但降为附属说明且不抢焦点；锁屏 / AirPlay 当前歌词同样只取原词。
- 主页流畅度优化：歌曲列表改为每批 8 行分批构建，首屏更快出现；封面改为进入可视区域前后再按需加载（`loadCoverIfNeeded` + `loadVisibleCovers`），快速滚动时关闭封面淡入动画；收藏判断由数组线性扫描改为 Set（`favKeySet`），收藏云端合并改为 O(n)；首页切回时优先展示缓存并后台静默刷新，内容未变不重建列表；底部 Dock 选中镜片补齐 `shadowPath`。
- 设置等子页面整体上移：滚动视图关闭自动安全区叠加并改为绝对定位，返回按钮顶部与首页热歌榜返回按钮对齐（`max(safeTop, 22/10) + 10`），标题及下方内容同步上移。

## 网易云收藏同步修复

- `songDetail` 改用新版 `weapi/v3/song/detail` 批量获取歌曲详情（旧版 `/api/song/detail` 经常返回空导致同步拿不到歌），保留旧接口兜底；`likedSongs` 调用时携带登录 cookie。
- 喜欢列表接口兼容 `ids` 多种返回结构，并在 `/weapi/song/like/get` 返回空时兜底走「我喜欢的音乐」歌单（`user/playlist` + `playlist/detail` 的 `trackIds`）取 id。
- 同步失败 / 空结果不再写入 60 秒冷却时间，回到我的页、收藏页或前台时可直接重试；进入我的收藏强制刷新，合并期间防止并发重复请求；登录缓存缺少 userId 时自动补全。

## 清除缓存与 15 天自动清理

- 新增统一缓存管理 `CacheManager`（Downloads.swift）：无损音质 / 流式失败兜底的整首音频改为落盘到 `Caches/MingkangMusic/PlayCache`，按「歌曲 key + 音质」命名，同曲同音质再次播放直接复用缓存；命中缓存时刷新文件访问时间。封面 / 接口的 URLCache 与内存图片缓存一并纳入缓存管理。
- 设置页「通用」卡片新增「清除缓存」：右侧实时显示可清理缓存大小（播放缓存 + 临时文件 + 图片 / 接口磁盘缓存），点击后后台清理并忽略正在播放的缓存文件，完成后提示释放空间并刷新；已下载歌曲（Documents/Music）完全不受影响。
- 新增自动清理规则：App 启动 / 回到前台时检查（6 小时内最多执行一次），删除 15 天以上没有播放过的歌曲缓存（按缓存文件最近访问时间判断），已下载歌曲不会清理。

## 歌词加载稳定性与 Dock 位置

- 修复歌词偶发不加载：歌词请求在短时间内自动重试（播放器内 2 次 + 播放页延迟 1.5 秒静默再试一次），波点歌词接口内部增加重试；网易云歌词补齐 Cookie、`os=pc`、`rv=-1` 参数并合并返回的翻译歌词（`tlyric`），原词 / 翻译分组仍由 `parseLrc` 处理。
- 新增歌词磁盘缓存 `Caches/MingkangMusic/Lyrics`（按歌曲 key 存 `.lrc`）：网络拿到的歌词会落盘，重开播放页 / 再次播放直接读取，弱网也能稳定出词；歌词内存缓存由单曲改为最多 24 首的字典缓存，换歌或来回切歌不再互相覆盖。歌词缓存纳入清除缓存与 15 天自动清理范围。
- 底部悬浮 Dock 再下移 4pt（`dockDrop` 6 → 10）。

## 搜索结果返回与搜索框清理

- 搜索结果页新增左上角返回箭头（新增 `SubPage.searchResults`，与热歌榜 / 收藏等二级页共用同一返回按钮与左侧边缘侧滑返回），点击返回或侧滑回到搜索首页（最近搜索 / 热搜榜）。
- 退出搜索页时自动清空搜索框文字并收起键盘：从搜索结果返回搜索首页、切换到首页 / 我的、或在搜索结果页点击底部搜索 Tab 都会清空上次输入的内容；从二级页面（如设置）返回搜索页时不清空当前输入。

## 我的页图标配色统一

- 「我的」页四个入口（我的收藏 / 最近播放 / 本地歌曲 / 设置）左侧图标统一使用墨黑色（`.ink`），不再分别使用红、靛、绿、灰等不同颜色。

## 播放页中央按钮保持圆形

- 播放页中央播放/暂停圆形按钮改用正圆角（`.circular`）并按直径设置 `cornerRadius` 与圆形 `shadowPath`，按压回弹与外圈涟漪也使用正圆曲线，动画全程保持圆形不出现方角。
- 中央按钮图标切换动画改为纯缩放淡入淡出、不再旋转（`AnimatedSymbolView.setSymbol` 新增 `rotate` / `fromScale` 参数），避免三角形 / 双竖条图标在旋转过程中出现斜向棱角；迷你播放器等其它位置的图标动画保持原样。

## 英文歌歌词只追踪英文原词

- 修复波点英文歌带中文翻译时歌词追踪到中文的问题：`parseLrc` 新增 `preferredCJK` 参数，优先根据歌名 / 歌手判断歌曲原词语言（去掉括号内译名后再判断），英文歌无论翻译行在前还是在后、时间戳是否更早，都只把英文行作为原词参与高亮与滚动定位，中文行仅作翻译附属显示。
- 英文原词从同组多行中按拉丁字符占比选出，组内所有行统一使用原词时间戳并按原词在前、翻译在后的顺序输出，保证按时间二分查找时光标稳定落在英文原词上。

## 流畅度动画优化版检查与修复

- 核对历史问题：此版本已包含搜索页返回 / 输入清空、我的页图标统一、中央播放键正圆、英文歌只追踪英文原词、歌词重试与磁盘缓存、网易云收藏同步、清除缓存与 15 天自动清理等全部修复。
- 修复优化引入的进度条回归：`SeekControl.layoutFrames` 支持按需关闭隐式动画，拖动进度条展开 / 收起时保留轨道粗细与滑块大小的弹簧过渡（此前 `CATransaction` 禁用动作导致尺寸瞬间跳变）；进度更新在视图尚未布局宽度时不再丢弃首帧进度。

## 播放页背景恢复毛玻璃效果

- 播放页（封面页 / 歌词页共用背景）的背景图改用 CoreImage 高斯模糊（`CIGaussianBlur`）预生成：先把封面缩到 180px 再做高斯模糊并裁回边界，放大铺底后是平滑的毛玻璃质感，不再是 56px 直接放大形成的马赛克；仍为每首歌只计算一次，不影响背景缓动流畅度。

## 播放页中央圆圈保持静止

- 播放页中央播放/暂停白色圆圈不再参与任何动画：移除按压缩放（不再接入 `addSpringPress`）、移除切换状态时的双圈涟漪与阴影脉冲，阴影固定不变，圆圈大小与形状全程静止。
- 播放/暂停切换时仅中央圆圈内的黑色图标做缩放淡入淡出切换，其余页面动画（封面呼吸、背景缓动、歌词柔光等）保持不变。

## 修复快速切换歌词 / 封面空白

- 修复播放页快速连续切换封面与歌词时偶发整页空白：新增页面切换令牌 `pageToken`，旧动画的 completion 只有在对应当前令牌时才允许收尾，不会再错误隐藏已被切回的页面。
- 切换前记录两页屏幕上的实际透明度并从当前进度继续过渡，避免两页同时被设为透明；无论点击圆点、点封面 / 歌词空白还是左右滑动，收尾统一由 `settlePages()` 把当前页归位（显示、alpha=1、transform 复原）并隐藏复位另一页，快速切换后封面和歌词的位置、层级都保持正确。

## 热歌榜与首页缓存展示不再跳动

- 进入热歌榜命中缓存时改为静态展示（`renderSongList` 新增 `animated` 参数），不再播放淡入上浮的入场动画；网络数据返回后优先调用 `refreshSongListInPlace` 原地刷新：歌曲 key 完全一致时直接跳过重建，有变化也只替换行内容、不重建整页、不播动画，并在补行完成后恢复原滚动位置，解决“内容已显示出来还会再跳一下”的问题。
- 首页每日推荐从缓存展示以及后台静默刷新同样改为原地刷新并跳过相同内容，返回首页 / 切换回首页时缓存内容直接静态显示，避免重复入场动画与列表重建造成的跳动。

## AirPlay 长音频稳定版检查与优化

- 核对本版新增的优化：长音频路由策略（`.longFormAudio`）、封面 JPEG 复用、换歌时提前刷新锁屏信息、远程控制命令显式启用、进度定时器限 60Hz、首页封面按 48pt 位移节流扫描并提前结束遍历，逻辑均保留。
- 修复启动即抢音频焦点：`AudioSessionSetup` 拆分为只配置类别 / 路由策略的 `configure()` 和真正播放在用的 `activate()`；App 启动时只配置不激活，不会打断其他 App 正在播放的音频。
- 修复切歌解析期间元数据串歌：新增 `attachedSongKey` 记录真正挂到 AVPlayer 上的歌曲，封面加载完成与路由变化补发 `externalMetadata` 时只在播放项确实是当前歌时才写入，避免 AirPlay 上出现新歌信息配上一首音频 / 封面的错配。
- 优化换歌时锁屏信息写入：`prepareNowPlaying` 直接把新歌时长与 0 秒进度传给 `updateNowPlaying(durationOverride:elapsedOverride:)`，不再先按上一首播放项写入旧时长 / 旧进度再覆盖。
- 修复程序滚动结束漏加载封面：`loadVisibleCovers` 内同步扫描位置 `lastCoverScanY`，并在 `scrollViewDidEndScrollingAnimation` 补扫一次，避免最后不足 48pt 的位移漏掉封面。

## 构建配置、安全与性能综合修复

- **构建配置统一**：部署目标由 iOS 26.0 降为 iOS 17.0；`GlassBackground` / `GlassIconButton` / `LiquidGlass` 的 `UIGlassEffect`、`UIGlassContainerEffect`、`UIButton.Configuration.glass()` 等 iOS 26 API 全部加入 `#available(iOS 26.0, *)` 判断，低版本自动退回系统毛玻璃和半透明圆形按钮；Dock 选中镜片在低版本用 `contentView` 底色模拟灰色染色。
- **版本号统一**：`project.pbxproj` 的 `MARKETING_VERSION` / `CURRENT_PROJECT_VERSION` 统一为 `1.0.15` / `1015`，`Info.plist` 改为引用 `$(MARKETING_VERSION)`、`$(CURRENT_PROJECT_VERSION)`；README 顶部同步为版本 1.0.15 (1015)、最低系统 iOS 17.0。
- **账号凭据进 Keychain**：新增 `KeychainStore`（`Security` 框架，`AfterFirstUnlockThisDeviceOnly`），网易云 cookie 与波点 token 改存 Keychain；`state.json` 不再写入明文凭据，旧版本明文会在启动时自动迁移并从磁盘清除。
- **状态写入去抖**：`Store.save()` 编码后合并 0.35 秒内的连续写入，在后台串行队列原子写盘；进入后台时 `SceneDelegate` 调用 `flush()` 立即落盘。
- **长列表复用**：歌曲列表改为 `SongListView` + `SongCardView` 复用池，只创建视口上下各一屏左右的卡片，滚出视口即回收重绑定；收藏 200+ 首也不再一次性创建全部行和封面，封面按进入视口加载。
- **网络请求可取消**：`HTTP` 的 JSON / 文本 / 音频数据与文件下载改用 `URLSession.data(for:)` / `download(for:)`，`Task.cancel()` 会真正中断请求；播放地址解析与失败兜底下载统一由可取消的 `playTask` 管理，切歌时会取消尚未完成的无损下载，不再继续下完才丢弃。
- **无损缓冲提示**：播放无损 / FLAC 需要先整首落盘时显示「正在缓冲无损音质…」。
- **AirPlay 稳定性**：`routeChangeNotification` 读取 `previousRoute`，仅上一个输出是有线耳机 / 蓝牙等私密设备时才自动暂停，AirPlay 断连不再被当成拔耳机而暂停本机播放；播放页右上角新增 `AVRoutePickerView` AirPlay 选路按钮。
- **缓存上限**：`CacheManager` 在 15 天过期清理之外新增 2GB 播放缓存上限，按最近访问时间淘汰最旧的整首音频缓存（跳过正在播放文件、不动 `Documents/Music` 已下载歌曲），新缓存落盘后也会触发检查。
- **预取与重试修复**：`prefetchNext` 对波点歌曲使用与 `makeItem` 一致的 `standard` 音质 key，`urlCache` 超过 8 条改为只淘汰最旧一条；连续失败阈值统一为 3 次；单曲循环自动重播前补调 `activateSession()`。
- **ATS 收紧**：`Info.plist` 移除全量 `NSAllowsArbitraryLoads`，改为 `NSAllowsArbitraryLoadsForMedia` + 网易云 / 酷我相关域名例外，保留媒体与已知 CDN 的兼容性。

## 锁屏展开封面切歌模糊背景卡顿优化

- **切歌不再先清空锁屏封面**：旧逻辑换歌时先把 `nowPlayingInfo` 里的封面置空，再异步设置新封面。锁屏上已经展开的封面与实时毛玻璃背景会因此先整个塌掉重建一次，新封面到达后又重建一次，表现为展开封面后切歌背景变化明显卡顿。现在保留旧封面直到新封面就绪，再一次性替换，整个切歌只触发一次背景更新。
- **下一首封面预取与内存缓存**：新增 `ArtworkMemoryCache`（最多 6 张、上限 32MB），`prefetchNext` 在准备下一首播放地址的同时提前下载 / 读取并解码下一首封面；切歌时 `prepareNowPlaying` 直接命中缓存，把新歌名、歌手与新封面在同一次 `nowPlayingInfo` 写入里提交，不必等待网络和解码，也不会出现旧封面停留过久。
- **封面统一处理为不透明标准 sRGB 方形图**：系统在锁屏展开封面时会对封面做实时模糊，新增 `squareOpaqueArtwork` 把封面转成无透明通道、标准 sRGB、最长边不超过 1024 的方形位图（小图不放大），避免带透明 / 宽色域 / 非方形大图让系统模糊管线多做合成与色彩空间转换。
- **复用 `MPMediaItemArtwork` 并跳过重复写入**：同一张封面只创建一个 `MPMediaItemArtwork` 实例并复用到后续所有 `nowPlayingInfo` 刷新，内容未变化时跳过重复赋值，减少歌词逐行刷新、缓冲状态变化时对锁屏 / 控制中心的无效刷新。

## 热歌榜滑动位置稳定优化

- **确认不是无限加载**：热歌榜固定为网易云热歌榜 100 首 + 波点推荐合并成的一份列表，代码里没有分页 / 触底加载更多，也不会滚动到底部再请求下一批。此前出现「内容加载后回到开头」是因为缓存列表展示后网络数据返回时替换数据源 / 重建页面，导致 `UIScrollView` 的偏移被夹回顶部。
- **缓存与网络刷新统一为原地更新**：热歌榜的网易云热歌榜与波点推荐改为并行请求，两份结果一次合并提交；网络返回时只要页面已有列表就只走 `refreshSongListInPlace` 原地替换行，不再调用 `renderSongList` 清空重建整页。
- **按歌曲锚点恢复滚动位置**：`SongListView.setRows` 替换数据前记录视口顶部正在显示的歌曲索引与 key，替换后按这首歌在新列表中的索引差补偿 `contentOffset`，即使前后歌单位置 / 数量变化也停留在当前这首歌，不再跳回开头；新页面进入时才主动回到顶部。
- **滚动中延迟刷新**：用户正在拖动或惯性减速时不改动列表，刷新请求记入 `pendingListRefresh`，等 `scrollViewDidEndDragging` / `DidEndDecelerating` 后再原地应用，避免滚动途中被重置位置或打断惯性；刷新时布局与偏移恢复放在 `performWithoutAnimation` 中，防止出现跳动动画。

## 播放页字体排版优化

- **整套圆体字体**：播放页标题、歌手、歌词、时间统一使用 SF Pro Rounded（中文自动回落苹方对应字重），替代原来的系统默认黑体，数字和英文更柔和，中文层次更统一。
- **字号与字重层次**：歌名改为 22pt 粗体并略收紧字距（-0.2）；歌手改为 15pt 中等字重、降低到 66% 白色并略放宽字距（0.35）；进度时间改为圆体等宽数字 12pt、62% 白色，弱化辅助信息的视觉占比。
- **歌词排版**：原词改为 20pt 中等字重（比原来的 19pt 半粗柔和）、字距 0.45、行高倍数 1.17、行距 2，呼吸感更好；翻译行独立成 15.5pt 常规字重、字距 0.2、行高倍数 1.14，明显小于原词，层级更清晰；空/加载状态文字同步改为圆体中等字重。
- **收藏图标统一**：右上角 ♥/♡ 文本字符改为 SF Symbols 的 `heart` / `heart.fill`，与关闭、AirPlay、上一首 / 下一首图标风格一致，不再因字符字体基线不同显得突兀。

## 锁屏模糊背景切歌卡顿进一步优化

上一版解决了「切歌先清空封面导致背景重建两次」的问题，但在真机锁屏界面切歌仍会卡顿。本次从系统刷新频率和后台资源竞争两方面继续处理：

- **避免每次刷新都重发整份锁屏元数据**：以前 `updateNowPlaying` 每次都把实时变化的 `elapsedPlaybackTime` 写进字典，导致缓冲状态变化、歌词行更新等每次刷新都判定为“内容有变化”，从而把包含封面的整份 `nowPlayingInfo` 重新提交给系统。现在只有切歌、拖动进度、暂停/恢复播放（`playbackRate` 变化）时才更新进度时间，其余刷新沿用上次进度（系统会按倍率自行推进）；同时 `playbackState` 值没变时不再重复赋值。切歌流程里多余的多次全量刷新因此大多变成空操作。
- **切歌后 1 秒内推迟歌词行写入**：歌词第一行通常在切歌瞬间就加载完成，以前会立刻再写一次 `nowPlayingInfo`（连带封面），正好打断系统刚开始的锁屏封面 / 模糊背景过渡。现在记录 `artworkLockUntil`，封面刚换上的约 1 秒内只暂存最新歌词行，过渡结束后再写入。
- **封面按系统请求尺寸提供**：`MPMediaItemArtwork` 的请求闭包以前无论系统要多大都返回同一张 1024×1024 大图；现在 `ArtworkMemoryCache.Entry` 会按请求尺寸生成并缓存缩略版本（最小 64、最大 1024），减少锁屏 / 控制中心 / 模糊管线缩放与拷贝大位图的开销。
- **锁屏 / 后台时不再做隐藏界面的重活**：播放页之前在锁屏切歌时仍会执行封面下载解码（1024 / 300）、CoreImage 高斯模糊背景、平均色计算、歌词解析与切歌动画，这些 CPU / GPU 工作会和系统锁屏模糊背景过渡抢资源。现在后台状态下 `refreshFromPlayer`、封面回调、背景模糊回调、迷你播放器和列表播放动画都会跳过；回到前台由 `SceneDelegate` 重发 `.playerState` 后一次性补齐，`PlayerViewController` 用 `needsReloadWhenActive` 保证重新加载当前歌曲封面与背景。
- **后台预取延迟启动**：锁屏切歌后 `prefetchNext` 会下载解码下一首封面并解析下一首地址，现在在后台推迟 1.2 秒再启动，避开系统封面/模糊背景动画的关键帧；前台仍立即预取，不影响正常连续切歌体验。

## 首页列表封面加载异常修复

- **复用卡片时取消旧封面请求**：`ImageLoader` 为每个 `UIImageView` 记录当前 `URLSessionDataTask` 与加载令牌；列表快速滚动、卡片被复用或切换本地 / 网络封面时先取消旧请求，旧回调因令牌不匹配直接丢弃，避免大量过期请求占满连接、旧图覆盖新图或封面忽隐忽现。
- **加载失败允许自动重试**：`SongRowView.loadCoverIfNeeded` 记录请求序号，封面加载失败时清除 `coverLoaded` 标记；滚动停止（`updateVisible(force: true)`）和列表原地刷新时补扫一次可视区域，弱网或接口临时失效后封面可以自动恢复，不再永久留白。
- **保留卡片也补加载封面**：`SongListView.setRows` 保留同位置同歌曲卡片后，统一调用 `loadCoverIfNeeded()`；如果歌曲 key 相同但封面地址 `pic` 变化，`rebind` 清空旧图后会重新加载新封面。
- **清理复用残影**：`rebind` 取消旧图请求、移除图层动画并在无动画事务中清空旧图，避免复用瞬间闪出上一首歌的封面或淡入动画残留。

## 灵动岛仅在退出应用 / 锁屏后出现

- 问题原因：应用在播放时只要向系统写入 `MPNowPlayingInfoCenter` 的 `nowPlayingInfo` 并置为播放状态，系统就会把它当成“正在播放的媒体”，在灵动岛常驻媒体卡片；这跟应用在前台还是后台无关。之前切歌、歌词、缓冲状态刷新都会持续写入，所以应用内也会呼出灵动岛。
- 现在由场景生命周期控制发布时机：`SceneDelegate.sceneDidEnterBackground` 时调用 `Player.setNowPlayingVisible(true)` 完整发布当前歌曲信息（歌名、歌手、封面、进度、歌词、播放状态），锁屏 / 控制中心 / 灵动岛此时才出现；`sceneDidBecomeActive` 回到应用内时调用 `setNowPlayingVisible(false)`，把 `nowPlayingInfo` 清空并把 `playbackState` 置为 `.stopped`，灵动岛立即收起。
- 前台播放期间 `updateNowPlaying` 直接跳过系统写入，切歌、歌词行刷新、缓冲状态变化都不会触发灵动岛弹出；后台自动切歌仍照常刷新锁屏信息与封面。AirPlay 的 `externalMetadata` 不受影响。
