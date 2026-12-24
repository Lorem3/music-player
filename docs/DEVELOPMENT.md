# 开发文档

## 环境

- Swift 6 / Package tools 6.0，最低支持 macOS 14.0
- 打包脚本使用 `swift build`、`ditto` 与 `codesign`（ad-hoc 签名）
- 元数据写入依赖本机 ffmpeg（`brew install ffmpeg`）

## 项目结构

```
MusicDownloaderMac/
├── Package.swift
├── Sources/
│   ├── MusicCore/              # 与界面无关的核心层
│   │   ├── Models.swift        # Song / MusicSource / 下载范围、音质与授权字段
│   │   ├── SourceCatalog.swift # 音源描述表：分组、排序、配色、能力位与默认开关
│   │   ├── MusicProvider.swift # Provider 协议、能力判断与注册表
│   │   ├── AppPreferences.swift # UserDefaults 偏好：启用源、数量、目录、自动标签等
│   │   ├── HTTPClient.swift    # URLSession 封装、超时与重试策略（自动跟随系统代理）
│   │   ├── NetworkDiagnostics.swift # 读取系统代理状态并生成设置页摘要
│   │   ├── KuwoClient.swift    # 酷我搜索、歌单、歌词、下载地址解析
│   │   ├── KugouClient.swift   # 酷狗搜索、歌单、歌词、下载地址解析
│   │   ├── NeteaseClient.swift # 网易云搜索、歌单、歌词、外链解析
│   │   ├── QishuiClient.swift  # 汽水音乐搜索、歌单 / 单曲解析、歌词、音频地址
│   │   ├── QishuiAuth.swift    # 汽水账号 Cookie 校验
│   │   ├── QishuiCookieSync.swift # 从本机汽水 App 只读同步登录状态
│   │   ├── MiguClient.swift    # 咪咕搜索、歌词与多档音质取流
│   │   ├── MiguCrypto.swift    # 咪咕接口响应解密
│   │   ├── BilibiliClient.swift # B 站视频音轨搜索与 DASH 取流
│   │   ├── BilibiliSession.swift # 匿名 buvid 会话（仅内存）
│   │   ├── FiveSingClient.swift # 5sing 原创 / 翻唱搜索与取流
│   │   ├── StreetVoiceClient.swift # 街声搜索与 HLS 流解析
│   │   ├── JamendoClient.swift、FmaClient.swift、CcMixterClient.swift
│   │   ├── WikimediaClient.swift、OpenGameArtClient.swift # 自由版权源
│   │   ├── SoundCloudClient.swift # SoundCloud 公开流与 client_id 缓存
│   │   ├── AggregatorSupport.swift # 聚合站共用：JSON 宽松解码、正则清洗、浏览器 UA
│   │   ├── YouTubeClient.swift # YouTube 搜索与 innertube 音频取流（优先 m4a）
│   │   ├── AppleMusicClient.swift # iTunes Search 搜索，仅返回试听片段
│   │   ├── SpotifyClient.swift # Web API 搜索与音频解析
│   │   ├── GdStudioClient.swift # GD 音乐台 api.php（crc32 签名）
│   │   ├── JbsouClient.swift、XiaoBaiClient.swift # 第三方解析站（表单 / 重定向式取流）
│   │   ├── Qqmp3Client.swift、YinyuekuClient.swift、SgogoClient.swift
│   │   ├── Mp3JuiceClient.swift # 搜索转 YouTube 取流
│   │   ├── HtqyyClient.swift   # 好听轻音乐（仅 http，直接文件）
│   │   ├── SearchService.swift # 并发多源搜索、歌单解析
│   │   ├── TrackMatcher.swift  # 跨源同名曲匹配
│   │   ├── StreamService.swift # 播放 / 下载地址解析与重新解析
│   │   ├── DownloadPreflight.swift # HEAD / Range 预检与码率估算
│   │   ├── PlaylistImportService.swift # 歌单链接解析 / 逐首匹配入口
│   │   ├── QQPlaylistService.swift、QQChartService.swift
│   │   ├── AppleMusicChartService.swift、SpotifyChartService.swift
│   │   ├── ArtistDirectoryService.swift、OnlinePlaylistService.swift
│   │   ├── RadioService.swift、InternetRadio.swift
│   │   ├── LyricsMatcher.swift # 全音源歌词兜底（LRCLIB + 原平台）
│   │   ├── DownloadService.swift # 下载、校验、命名、跨源兜底
│   │   ├── PostDownloadPipeline.swift # 下载后标签 / 封面 / 歌词写入
│   │   ├── AudioTagReader.swift # 标签与内嵌封面读取（含 FLAC 图片解析）
│   │   ├── MetadataEnricher.swift # 网易云 / QQ 匹配缺失元数据
│   │   ├── MetadataWriter.swift # 调用 ffmpeg 写回标签与封面
│   │   ├── PodcastModels.swift # 播客来源、节目、单集与进度模型
│   │   ├── PodcastClient.swift # 搜索、RSS 解析、单集取流与命名
│   │   ├── LooseJSON.swift、TextUtils.swift、CoverArt.swift
│   ├── MusicDownloaderApp/     # SwiftUI 界面层
│   │   ├── App.swift、ContentView.swift、AppViewModel.swift
│   │   ├── Theme.swift、ScrollbarStyle.swift、SpectrumAnalyzer.swift
│   │   ├── AddSongMenu.swift   # 统一的「＋」复合菜单（队列 / 歌单）
│   │   ├── PlaybackModels.swift # 播放条目、歌词解析、音乐库曲目模型
│   │   ├── PlayerService.swift  # AVPlayer 播放引擎、队列、播客分支与进度回写
│   │   ├── MusicStore.swift     # 收藏、历史、自定义歌单与本地持久化
│   │   ├── LibraryStore.swift   # 本地音乐库扫描、元数据与歌手头像缓存
│   │   ├── SearchPage.swift、DownloadManager.swift、DownloadPage.swift
│   │   ├── LibraryPage.swift、MetadataRepairPage.swift
│   │   ├── MinePage.swift、PlaylistPage.swift、DiscoverPage.swift
│   │   ├── OnlinePlaylistStore.swift、PlaylistTaskCenter.swift
│   │   ├── RadioModels.swift、RadioStore.swift、ScenarioPage.swift
│   │   ├── ChartPage.swift、RadioPage.swift
│   │   ├── PodcastStore.swift   # 订阅、单集、进度持久化
│   │   ├── PodcastDownloadManager.swift # 独立下载队列
│   │   ├── PodcastLibraryStore.swift # 播客目录扫描与本地文件
│   │   ├── PodcastPage.swift    # 发现（来源 tab + 我的订阅）/ 下载 / 资料库
│   │   ├── MiniPlayerView.swift、PlaybackQueuePanel.swift、NowPlayingView.swift
│   │   └── SettingsView.swift   # 音源分组、下载、播客、汽水、网络设置
│   └── MDLSmoke/               # 命令行冒烟测试工具
├── scripts/
│   ├── Info.plist
│   ├── build_app.sh
│   ├── AppIcon.icns
│   ├── icon_master.png
│   └── make_icon.swift        # 图标打包脚本（由 icon_master.png 生成 AppIcon.icns）
└── docs/
```

## 实现说明

- 各平台的搜索、歌单、歌词接口均按其 Web / 移动端接口实现；酷我返回的是单引号伪 JSON，核心层内置了宽松解析器。
- 汽水音乐通过公开目录接口搜索，匿名访问时会员曲目只能获取约 30 秒试听，免费曲目可下载完整 M4A；歌词为 KRC 格式，已转换为标准 LRC。
- 汽水音乐歌单通过 `/luna/pc/playlist/detail` 一次读取公开可播放曲目；`qishui.douyin.com/s/…` 短链会自动跳转后识别歌单或单曲。音频地址优先取 `seo_track` 返回的 `video_model`，缺失时回退同一详情的 VOD `url_player_info`。
- 汽水会员权益通过账号 Cookie 接入：解析时优先使用账号播放接口返回的完整音频，并与歌曲标注时长比对以识别试听片段；账号信息通过 `luna/pc/me` 校验。Cookie 仅保存在本机。
- 汽水播放和下载共用 `QishuiAudioFallback` 的同版本匹配。候选音源按完整歌名、歌手集合和时长筛选，优先尝试相同专辑。播放验证音轨与实际时长，下载在文件入库前做同样的校验。`swift test` 可在离线环境验证匹配、音频校验和分享页解析。
- 酷我无损下载优先通过第三方解析接口获取 FLAC，再回退到官方 MP3 试听地址；下载完成后用 AVFoundation 校验实际时长，明显短于标注时长时判定失败。
- 文件名中的非法字符（`\ / * ? : " < > |`）统一替换为 `_`；酷我歌词为 XOR + zlib + GB18030 编码，已按原算法解密。
- 网络层使用共享 Cookie 与缓存，酷狗、网易云接口所需的 Referer / Cookie 头均已处理。
- 播放基于 AVFoundation：在线曲目播放前先调用各平台解析接口获取音频地址，本地曲目直接播放文件；歌词按时间轴二分查找当前行并自动滚动。
- Audius 官方接口不提供歌词：播放时按歌名 / 歌手 / 时长先查 LRCLib，仍未命中时依次在网易云、酷狗、酷我中匹配同曲再取歌词；匹配结果在本次运行内缓存。
- 本地音乐库直接读写保存目录，封面优先取缓存中的在线封面，其次读取音频文件内嵌封面；无内嵌封面的旧文件显示占位图。
- 整理元数据时，每首缺失标签的歌曲会并行查询网易云与 QQ 音乐，按标题、歌手、时长打分选优；标题完全无重叠的候选会被排除。若仍有缺失字段，再查询酷我、酷狗并按一致性合并字段。
- 写入通过 ffmpeg 完成（`-map_metadata 0 -c:a copy`），写入前先生成临时文件并用 AVFoundation 校验时长，通过后才替换原文件，同时保留原修改时间。
- 情景电台按场景关键词在多个平台检索并随机组合，按「歌名 + 首位歌手」跨源去重，并过滤伴奏 / KTV 版本；榜单电台每次随机抽取 20 首，队列末尾自动续播。
- QQ 榜单通过公开榜单接口读取曲目，再按歌名、歌手、时长在已勾选音源中逐首匹配；Spotify 榜单从 `open.spotify.com/embed/playlist/{id}` 的公开页面读取 Top 50 元数据，同样逐首匹配；Apple Music 美区榜单优先读取 iTunes Top Songs，异常时回退 Apple Marketing Tools。
- 多源架构保留 `MusicSource` 枚举作为持久化身份（`source|identifier` 不变），展示名、排序、配色、请求头与能力位集中在 `SourceCatalog`；搜索 / 解析 / 歌词通过 `MusicProvider` 注册表分发，新增音源只需增加客户端、描述行与适配器。
- 网络层使用 `URLSessionConfiguration.default`，自动继承 macOS 系统代理（HTTP / HTTPS / SOCKS / PAC），`AVPlayer` 同样跟随；`NetworkDiagnostics` 只读取 `SCDynamicStoreCopyProxies` 用于设置页展示，不覆盖系统配置。
- 咪咕通过 Android 客户端接口搜索与取流，加密响应需自行配置获授权的 `MDL_MIGU_RESPONSE_KEY`；取流按 `ZQ24 → ZQ → SQ → HQ → PQ → LQ` 逐级降级，歌词优先使用接口 `lrcUrl`，缺失时走 LRCLIB。
- B 站搜索视频音轨，取流走 view → cid → `playurl fnval=16`，选择非 DRM 的 DASH 音频最高码率；匿名 `buvid` 会话只保存在内存，直链约 2 小时过期，播放 / 下载前重新解析并携带 Referer。
- 街声仅返回 HLS，播放交给 AVPlayer；下载在系统 ffmpeg 可用时用 `-headers` 重封装为 M4A，否则在界面标记「仅在线播放」，不会把 `.movpkg` 写入音乐目录。
- 5sing 按原创 / 翻唱区分搜索与取流，优先 `sq → hq → lq`，请求带 `Referer: http://5sing.kugou.com/`。
- 自由版权源中，Jamendo 使用无 client_id 的 `x-jam-call` 签名并优先 FLAC；ccMixter 解析 XSPF；Wikimedia 使用 MediaWiki `generator=search`；FMA 与 OpenGameArt 依赖网页结构，能力表标记为 `fragile`。授权与署名写入 comment / copyright 字段。
- SoundCloud 动态抓取并缓存 `client_id`，只接受 `policy == ALLOW`、可流式且为 progressive 或未加密 HLS 的转码，跳过 `ctr-*` / Widevine / 加密 HLS；遇到 401/403 刷新 `client_id` 后重解析一次。当前曲库大部分为 `MONETIZE` 或加密 HLS，结果数量会明显少于普通源。
- 下载前由 `DownloadPreflight` 先 HEAD、失败再 `Range: bytes=0-1` GET，校验状态、`Content-Type`、大小与扩展名，并用「大小 × 8 / 时长」估算码率识别试听片段；`expiringURL` 源在 401/403 时重新解析一次。
- 下载完成后 `PostDownloadPipeline` 调用 ffmpeg 写入标题、歌手、专辑、年份、封面、歌词、comment 与 copyright；未检测到 ffmpeg 时只保留音频与 `.lrc` 并返回 warning，不判定下载失败。
- 歌词兜底已泛化到全部音源：源原生歌词 → LRCLIB → 网易云 / 酷狗 / 酷我交叉匹配，按 `source|identifier` 在本次运行内缓存。
- 跨源兜底顺序为 `kuwo → kugou → netease → migu`；自由版权源与 SoundCloud 不参与兜底。
- 搜索页结果上方有音源 tab：`AppPreferences.searchSource` 持久化选择（缺省 `.kugou`，`all` 表示全部），`AppViewModel.activeSearchSource` 在所选源被关闭时回退到第一个已启用源，`searchSources(for:)` 才决定实际搜索集合。`beginSearch` 与 `selectSearchSource` 都走 `startSongSearch`：递增 `searchGeneration`、取消上一个 `searchTask`，旧任务写回前比对代际，过期结果直接丢弃。忙碌遮罩 `BusyOverlay` 设为 `allowsHitTesting(false)`，保证搜索过程中仍能点标签。
- 结果表使用视图内 `QualityFilter`（全部 / 高品及以上 / 仅无损）过滤 `visibleSongs`，「全部试听」和计数都基于过滤后的集合；`Song.inferredQuality` 决定归类，未知音质只在「全部音质」下显示。自由版权源的 `license` 以行内 `LicenseBadge` 展示，完整授权与 `attribution` 放在悬停提示中。
- `SourceCapabilities.previewOnly` 标记只返回试听的源（Apple Music）；Spotify 可以整曲下载，不再标记。`SourceCatalog.fullAudioSources(_:)` 在匹配池中只剔除 `previewOnly` 源，避免榜单 / QQ 歌单拿到 30 秒片段。下载拿到 `ResolvedAudio.isPreview` 且开启跨源兜底时，`DownloadService` 换源并写入 warning。
- YouTube 走 `youtube.com/results` 的 `videoRenderer` 解析，取流使用 visionOS innertube `player` 并携带搜索得到的 `visitorData`，在 adaptive 格式中优先 mp4 音频（保存为 `.m4a`），失败才退回 webm。
- Apple Music 用 iTunes Search `entity=song`，`previewUrl` 为 `audio/x-m4p` 试听。
- Spotify 搜索需在启动应用时通过环境变量 `MDL_SPOTIFY_ACCESS_TOKEN` 提供自己的有效访问令牌。咪咕默认关闭，读取加密响应需获授权的 `MDL_MIGU_RESPONSE_KEY`。应用不附带这些凭据，未配置时可使用默认音源。
- Spotify 整曲下载按 `spotsaver → musicfab` 顺序尝试解析站，任一成功即返回；全部失败才回退官方试听。`MDL_SPOTIFY_PARSER` 环境变量可强制首选某个解析站（`none` 表示全部跳过），便于逐个验证。musicfab 返回的 MP4 会带 ID3 前缀，`DownloadService` 在落盘前剥离并改判为 `.m4a`。解析站返回的音质不稳定（128–335 kbps），不视为高保真来源。
- **播放与下载的解析站顺序不同**：spotsaver 返回的是 `yt1s` 隧道地址，302 后整段 200 且不带 `Accept-Ranges`，AVPlayer 因此拿不到音轨和时长（能下载、不能试听）。`StreamService.playbackAudio` 对 Spotify 走 `forPlayback: true`，把支持 Range 的 musicfab 提到最前，其余解析站仍作后备；下载保持 spotsaver 优先以取 320 kbps。
- 解析站全挂时回退官方 30 秒试听：从 `open.spotify.com/embed/track/{id}` 页面取 `audioPreview.url`，该地址在 `p.scdn.co` 上支持 Range，可正常播放，且不占 `api.spotify.com` 的匿名配额。
- 新增音源时，先核对接口、凭据和内容的授权范围，以及适用法律与平台条款。涉及 DRM 的内容使用经授权的接入方式。汽水 Cookie 保存在本机 UserDefaults。请勿提交真实凭据。新增第三方服务时，在文档注明接口来源与失效策略。详见[版权与内容使用声明](../README.md#版权与内容使用声明)。
- GD 音乐台按 `crc32(percent-encoded id)` 生成签名访问 `api.php`，`types` 分 search / url / lyric / pic 且必须带站点 Referer；JBSou、小白、qqmp3、音乐库、sgogo 解析各自搜索页与服务端跳转，统一经 `AggregatorSupport` 处理宽松 JSON 与 HTML 实体。
- 小白 `type` 取 `netease|kuwo|kugou`，取流接口返回 302，必须跟随 `response.url` 才能拿到真实文件；MP3Juice 搜索来自 `mp3juice.blog/search.php`，下载地址接口不稳（metrolagu 常 502），因此 `resolveAudio` 直接委托 `YouTubeClient`。
- 好听轻音乐为 http 站点，`/play/{id}` 页面内联 `fileHost` + `mp3` 拼出 m4a 直链，需要 Referer。
- 聚合站统一标记 `.fragile`；实测整体 502 的 fivesong（5song.cn）已从 `MusicSource` / `SourceCatalog` 移除，不做兼容保留。
- 播客是独立模块，不进入 `MusicSource`、音乐库、榜单或歌词链路：`PodcastStore` 持久化订阅 / 进度，`PodcastDownloadManager` 使用独立队列，`PodcastLibraryStore` 扫描独立目录。Apple Podcasts 通过 iTunes Search API 取 `feedUrl`，RSS 用 `XMLParser` 解析；喜马拉雅走专辑 RSS 与免费单集接口；荔枝、懒人听书搜索需登录，只支持公开 RSS 或粘贴链接。解析前会检测 HTML / doctype，避免被拦截的网页被当作 XML 解析。
- 播客播放复用同一 `AVPlayer`，`PlaybackItem` 增加 episode / streamURL / httpHeaders / startAt；需要 Referer 的流通过 `AVURLAssetHTTPHeaderFieldsKey` 传递，进度每 5 秒写回 `PodcastStore`，不加载歌词、不写音乐历史。
- 收藏、历史与歌单以 JSON 持久化在应用支持目录；歌曲按「来源 + 曲目 ID」去重，历史超过 300 首自动截断。
- SwiftUI `Menu` 的内容会被重新托管到独立环境，无法读取 `@EnvironmentObject`；因此 `AddSongMenu` 通过初始化参数显式接收 `player`、`music`、`vm`，避免在 `Table` 行内展开菜单时崩溃。

## 命令行调试工具

项目附带 `mdl-smoke`，用于验证各平台接口是否可用：

```bash
swift build -c debug --product mdl-smoke

./.build/debug/mdl-smoke sources                       # 列出分组、默认开关与能力
./.build/debug/mdl-smoke proxy                         # 读取系统代理状态
./.build/debug/mdl-smoke search kuwo 晴天 5
./.build/debug/mdl-smoke search migu 晴天 3
./.build/debug/mdl-smoke search bilibili 晴天 3
./.build/debug/mdl-smoke search jamendo piano 3
./.build/debug/mdl-smoke search soundcloud lofi 3
./.build/debug/mdl-smoke search youtube 晴天 3
./.build/debug/mdl-smoke search gdstudio 晴天 3
./.build/debug/mdl-smoke search jbsou 晴天 3
./.build/debug/mdl-smoke search htqyy 晴天 3
./.build/debug/mdl-smoke download kugou 晴天 /tmp/music
./.build/debug/mdl-smoke download streetvoice 晴天 /tmp/mdl-street
./.build/debug/mdl-smoke spotify-track 4cOdK2wGLETKBW3PvgPWqT            # 整曲解析 + 预检
./.build/debug/mdl-smoke spotify-track 4cOdK2wGLETKBW3PvgPWqT /tmp/mdl-spot  # 整曲下载
MDL_SPOTIFY_PARSER=musicfab ./.build/debug/mdl-smoke spotify-track 4cOdK2wGLETKBW3PvgPWqT  # 指定备用解析站
./.build/debug/mdl-smoke preflight migu 晴天            # 解析 + HEAD/Range 预检
./.build/debug/mdl-smoke quality kuwo 晴天 5            # 查看音质字段
./.build/debug/mdl-smoke playlist "https://music.163.com/#/playlist?id=3778678"
./.build/debug/mdl-smoke qqplaylist "https://y.qq.com/n/ryqq/playlist/9262930475" 10
./.build/debug/mdl-smoke qqmatch "https://y.qq.com/n/ryqq/playlist/9262930475" 8
./.build/debug/mdl-smoke radio chart kuwo-hot
./.build/debug/mdl-smoke radio scene 深夜 治愈
./.build/debug/mdl-smoke netradio pop 8
./.build/debug/mdl-smoke netradio chinese 8
./.build/debug/mdl-smoke fallback kugou 晴天
./.build/debug/mdl-smoke lyrics netease 晴天
./.build/debug/mdl-smoke lyrics match "Blinding Lights" "The Weeknd" 200
./.build/debug/mdl-smoke enrich /tmp/music-test            # 只预览建议，不写入
./.build/debug/mdl-smoke enrich /tmp/music-test --apply    # 写入标签与封面
./.build/debug/mdl-smoke enrich /tmp/music-test --limit 5 --no-cover
./.build/debug/mdl-smoke podcast search 忽左忽右            # 默认 Apple Podcasts
./.build/debug/mdl-smoke podcast search 故事 ximalaya
./.build/debug/mdl-smoke podcast episodes "https://feeds.megaphone.fm/..."
./.build/debug/mdl-smoke podcast resolve "https://feeds.megaphone.fm/..."
./.build/debug/mdl-smoke podcast download "https://feeds.megaphone.fm/..." 0 /tmp/mdl-podcast
```

`search` / `download` / `preflight` / `quality` 的源参数使用 `MusicSource` 的 rawValue：`kuwo`、`kugou`、`netease`、`qishui`、`migu`、`bilibili`、`fivesing`、`streetvoice`、`audius`、`jamendo`、`fma`、`ccmixter`、`wikimedia`、`opengameart`、`soundcloud`、`youtube`、`apple`、`spotify`、`gdstudio`、`jbsou`、`xiaobai`、`mp3juice`、`qqmp3`、`yinyueku`、`sgogo`、`htqyy`。`lyrics match <标题> <歌手> [时长秒]` 用于验证全音源歌词兜底链路；`sources` 会打印各源能力位，便于确认 `previewOnly` 或 `fragile` 是否按预期标记。

榜单 ID 可用：`kuwo-hot`、`kuwo-new`、`kuwo-rising`、`netease-hot`、`netease-rising`、`kugou-top500`、`qq-hot`、`qq-new`、`qq-rising`、`apple-us`、`spotify-global`、`spotify-us`、`spotify-uk`、`spotify-jp`、`qishui-hot`、`qishui-new`、`qishui-global`、`audius-trending`。

`netradio` 的分类 ID 可用：`pop`、`chinese`、`rock`、`electronic`、`hiphop`、`jazz`、`classical`、`chillout`，不带参数时会列出全部分类。
