# 进度与交接

更新时间：2026-12-14（**技术验收 pass，审美 hold 等用户看图**。M0–M8 代码完成且接通——四个「写了没接」的 bug 已修；Checks 与 iOS 全绿，51 份截图，真机 ipa 持续产出。剩下的全在用户手里：看图审判、真机验证、TestFlight 描述文件。）

## 里程碑状态

| # | 里程碑 | 状态 | 版本 | 验收 | 备注 |
|---|---|---|---|---|---|
| M0 | 骨架与 CI | **AdHoc 真机包已出** | 0.0.1 | Checks / iOS 流水线绿；ipa 能装到真机 | TestFlight 上传要 App Store 类型描述文件（现在只有 AdHoc 与 Development） |
| M1 | 本地曲库 + 播放闭环 | 代码与 CI 已完成，待真机验证 | 0.1.0 | 真机后台播放与锁屏控制正常 | 四个页面与无障碍验收已过；版本号等真机验证后升到 0.1.0 |
| M2 | 电台与直播流 | 代码与 CI 已完成，待真机验证 | 0.2.0 | HLS 与 Icecast 可播可切 | 电台页截图已进证据库（等看图）；真机上 HLS 与 Icecast 的表现未验证 |
| M3 | Subsonic + Jellyfin | 代码与 CI 已完成；UI 转向液态玻璃结构层（外壳与四个页签已实现） | 0.3.0 | 两类服务器浏览、流播放、歌单与队列同步 | 待真机验证与看图评审；专辑页截图已含下载按钮 |
| M4 | 歌词 + 网易云 + QQ | 代码与 CI 已完成，待真机验证 | 0.4.0 | 搜索、播放、扫码登录、LRC/QRC/YRC | 网易云扫码、QQ 填 cookie 都已做；真机上未验证 |
| M5 | 引擎 B（EQ / 频谱 / 响度） | 代码已完成，待真机验证 | 0.5.0 | XCTest 校准通过；真机 EQ 可听出差异 | XCTest 未写；真机验证卡在 TestFlight |
| M6 | Last.fm + 元数据编辑 + 睡眠定时 | 代码已完成，待真机验证 | 0.6.0 | 写回后重扫一致 | 元数据只改应用内记录不动文件 |
| M7 | 酷狗 + 咪咕 + 酷我 | 酷狗完成；咪咕、酷我未开始 | 0.7.0 | 与 M4 同标准 | 酷狗不用登录；另外两家要先确认接口是否对游客开放 |
| M8 | 打磨与上架材料 | 进行中（0.8.0） | 1.0.0 | 完成标准全满足 | 中文本地化、隐私政策、App Store 描述已写；真机验证与 TestFlight 上传未做 |

## 当前进度

M0 的构建链路已打通（2026-12-11）：

- [x] Bootstrap：`flutter create` 生成的 iOS 工程已入库（AppDelegate 是隐式引擎模式并带 SceneDelegate；RunnerTests 用 Swift Testing）。
- [x] Checks：drift 代码生成与自动格式化（回推 main）、`flutter analyze --fatal-infos`、`flutter test`（5 分钟硬超时，用例打印 ▶/✓ 进度）、覆盖率门槛 80%（排除生成代码）。当前 299 个测试全过（含十八个跑完整界面的用例、演示模式的九个画面、四条无障碍验收，以及两类适配器、服务器配置、浏览播放、队列同步、歌单页签与下载的五六十个用例），手写代码覆盖率 86.6%。
- [x] iOS：环境探测、模拟器构建 + XCTest、截图证据（推送到 `evidence` 分支）、未签名归档（`flutter build ios --no-codesign` 加 `tool/make_xcarchive.py` 组装，可在 Xcode Organizer 里重签）。五个作业已全绿，原生桥接、隐私清单与 just_audio 都通过了 release 归档构建。
- [x] 真机包：手动签名（发布证书 + AdHoc 描述文件），`apply_signing.py` 把 profile 写进 Runner 的三份配置、项目级配置设空让 Flutter 的 SPM 包继承不到；证书先经 openssl 重打成 macOS 钥匙串认的旧 PKCS#12。iOS 作业全绿，ipa 在 `device-build` artifact。
- [ ] TestFlight 上传：CI 已支持（有 `ios/signing/appstore.mobileprovision` 就走）。**API key 角色不够**，创建 profile 返回 403——要你手动建：手机浏览器开 developer.apple.com/account → Certificates, Identifiers & Profiles → Profiles → + → iOS App Store → App ID 选 `com.liudubin.app` → 下载 `.mobileprovision` 发给我。不需要 Mac。

M1 已完成的部分（都有单测）：

- 标签解析 `lib/data/library/audio_metadata.dart`：ID3v2.2 / 2.3 / 2.4（扩展头、页脚、四种文本编码、APIC）、FLAC、MP4 / M4A（含 esds 的码率与采样率）、无标签 MPEG 帧的时长估算。黄金样本由 `tool/make_fixtures.py` 生成并经 mutagen 独立核对。
- 队列状态机 `lib/audio/play_queue.dart`：顺序、列表循环、单曲循环、随机（当前曲目排首位的洗牌袋）、增删移、上一首语义。
- 领域实体 `lib/domain/track.dart` 与数据库 `lib/data/db/`（drift：文件夹、曲目、歌单、播放历史、队列快照；生成物由 CI 产出并回推）。

M1 已完成（续）：

- 扫描入库 `lib/data/library/`：`scan_planner`（新增、大小或修改时间变化、消失的判定，修改时间精确到秒）、`library_scanner`（解析、封面按曲目标识的摘要落盘、首次入库时间保留）、`library_manager`（内置 Imported 文件夹、用户选的文件夹存 security-scoped bookmark、启动时恢复访问权、失效的文件夹保持不可访问、移除文件夹连带清理、转发「用 Muse 打开」的文件）。
- 原生桥接 `ios/Runner/MuseNative.swift`：方法通道 `muse/native`（saveBookmark / resolveBookmark / releaseAllBookmarks / takePendingIncomingFiles）与事件通道 `muse/incoming_files`；`SceneDelegate` 截下文件 URL 交给它，其余 URL 才转给 Flutter；`Info.plist` 已加后台音频、文件共享与原地打开、文档类型、本地网络与传输安全；`PrivacyInfo.xcprivacy` 已加。新增的 Swift 与资源都登记进了 `project.pbxproj`。
- 播放核心 `lib/audio/`：`AudioBackend` 抽象、`PlayerController`（队列、循环、随机以重新下发洗牌后的列表实现、上一首语义、状态快照、冷启动快照编解码；用假引擎单测），`JustAudioBackend`（引擎 A，已随 release 归档构建验证能编译，实际播放行为要等 TestFlight）。

M1 已完成的部分（续）：

- 应用接线 `lib/app/`：启动时打开数据库、恢复文件夹访问权和上次的队列、接上系统媒体控制（`AppDependencies`）；Riverpod 提供者（曲库、文件夹、播放快照、扫描与文件夹操作）；go_router 路由（资料库 / 歌单 / 设置三个页签加一层全屏播放页）。
- 系统媒体控制 `lib/audio/media_session.dart`、`muse_audio_handler.dart`：锁屏与控制中心的播放、暂停、切歌、循环、随机、选队列项都转到播放控制器；队列快照在状态变化 3 秒后落库，冷启动恢复。
- 界面 `lib/features/`、`lib/widgets/`：资料库页（空状态说明三种导入方式、歌曲列表、添加文件夹、重新扫描、文件夹管理）、迷你播放条（顶部是真实进度）、全屏正在播放页（封面主导、背景取封面主色、进度条、随机 / 上一首 / 播放 / 下一首 / 循环）、队列（点选、拖动排序、移除、清空）。歌单与设置两页还是如实说明的占位。
- 主题 `lib/app/theme.dart`：强调色深色模式琥珀配深字 8.74:1、浅色模式深琥珀配白字 5.43:1；正文与次要文字的搭配都在 5:1 以上。
- 两个界面用例走通「空曲库 → 添加文件夹并扫描 → 点歌 → 迷你条 → 全屏播放页 → 循环 → 队列 → 收起」，并通过可点击目标有名字、文字对比度两条无障碍验收。

这一轮调试定下的规矩（都写进了项目记忆）：

- 界面测试全程留在模拟时间，异步操作用「启动后推进帧直到完成」来等待；同一个数据库不能横跨真实时间和模拟时间。
- 关闭资源时不等待订阅取消和广播流的关闭通知，只等待引擎释放。
- 图标按钮自带完整的语义节点；只给工具提示时，读屏软件念不出名字。
- 判断哪个测试卡住，靠带名字的同步标记，不靠日志里的全局计数；手机界面要先把测试视口设成手机尺寸。

这一轮补上的：

- 设置页不再是占位：关于与版本号、演示封面的来源（作者、许可、一句平实的许可说明、许可链接）、「查看开源许可」入口；封面的许可同时登记进系统的许可注册表。数据在 `assets/demo/credits.json`，与 `CREDITS.md` 对应。
- ~~已知缺口：系统的许可页是 Flutter 自带的英文界面~~：已修。`MaterialApp` 设了 `locale: zh_CN`、`supportedLocales: [zh_CN, en]`，delegates 用 `material_ui` 与 `cupertino_ui` 自带的。许可页、日期选择、文本选择菜单都是中文了。

## M2 电台与直播流

已完成的部分：

- 一台电台就是一首没有时长的曲目（`lib/domain/radio_station.dart`），播放、队列、锁屏控制沿用 M1 的链路；手动添加的电台用流地址的摘要当标识。
- 收藏表 `RadioStations`（`lib/data/db/tables.dart`），数据库升到第 2 版并带迁移：只存歌曲的旧版本升级后歌曲还在。这一步踩过一次：新表写了却没登记进 `@DriftDatabase(tables: […])`，生成器不会为它生成任何代码，所有引用都报「未定义」。加表要同时改三处：表类、表列表、迁移。
- 目录接口 `lib/data/radio/radio_browser_api.dart`：RadioBrowser，轮询域名不通时逐个换镜像并记住可用的那个；所有镜像都失败时给出说得清的原因。解析是纯函数，测试不联网。
- 电台页 `lib/features/radio/radio_page.dart`（底部第二个页签）：我的电台、搜索（浮动标签，占位只放补充提示）、按标签浏览（标签是检索词，按原文显示）；点一台电台就播；星标收藏，取消收藏可撤销；目录出错时说明原因并给「重试」，读屏能播报。
- 直播在全屏页显示「直播」而不是一条不会动的进度条，迷你条不画进度线。
- 演示模式有 `radio` 画面：两台收藏加 jazz 标签下三台虚构电台，目录是固定内容，截图可复现。

还没验证的：

- 真机上 just_audio 播 HLS 与 Icecast（含重定向、AAC 与 MP3）的实际表现，要等 TestFlight 凭据。
- RadioBrowser 各镜像的可达性与限流约定，只在模拟器上间接验证过解析，没有在真机网络上长时间用过。

## M3 Subsonic 与 Jellyfin

已完成的部分：

- 来源接口 `lib/domain/music_source.dart`：界面与播放器只认它，不认各家接口。远端曲目的 `coverPath` 存的是封面引用，要用来源的 `coverUri` 解析；播放地址在播放前才解析，因为可能带会过期的凭据。远端模型在 `lib/domain/library_models.dart`（专辑、艺人、歌单、搜索结果、账号信息、远端播放队列）。
- Jellyfin 适配器 `lib/data/providers/jellyfin_source.dart`：端点与字段按官方 OpenAPI（12.4.0）逐条核对过，和凭记忆的三处不同已改正：歌单列表没有专用端点要走通用查询；新建歌单的参数在查询串里并直接返回标识；移除歌单曲目用的是歌单条目标识，所以先按位置查出标识再删。浏览限定在用户的音乐库视图里（不把电影算进来）；播放地址是原文件直出、不转码，令牌放在请求头；封面是公开端点不需要令牌；续播按架构文档的规则，记当前曲目与进度，读其它设备的会话。登录与公共信息是静态方法，令牌只在内存里用。
- 两类接口的细节、差异与测试约定记在 `docs/notes/server-apis.md`。
- 服务器表 `Servers`（`lib/data/db/tables.dart`，数据库升到第 3 版并带迁移）：地址、用户名、类型、这台设备在这台服务器上的标识、Jellyfin 登录后拿到的用户与服务器标识。密码不在表里，在系统钥匙串里（`flutter_secure_storage`），按服务器的标识索引（`lib/data/settings/secret_store.dart`）。
- 连接流程 `lib/data/providers/server_connector.dart`：测试连接（只验证、不保存）、保存（先验证能连上，再写表与钥匙串；编辑时密码留空就用钥匙串里原来的，只有填了新密码才改）、移除（先删密码再删行，删密码失败时行还在）、按配置造出可用的来源（Jellyfin 每次重新登录换令牌）。
- 设置页的「服务器」区：已添加的服务器（名字、地址、类型）与「添加服务器」入口；没有服务器时说明下一步。添加与编辑在同一张表单里（`lib/features/settings/server_form_page.dart`）：类型只是切换不会顺手提交；标签常驻、占位只放示例；错误汇总放在保存按钮上方并能被读屏播报；「测试连接」的结果就地显示；一个版面只有「保存」一个主按钮；移除不加确认框，而是移除后给「撤销」（密码在移除前读出来，撤销时原样写回）。
- Subsonic 适配器 `lib/data/providers/subsonic_source.dart`：兼容 Navidrome 等。认证用「密码加随机盐」的摘要，密码不进地址、日志、异常和 `toString`；浏览（最近添加、分页、专辑详情、艺人、艺人的专辑）、搜索、歌单（列表、详情、新建、增删曲目）、播放地址与封面地址、播放队列的保存与读回。服务器的错误码翻成看得懂的中文；所有镜像都连不上、HTTP 出错、内容不是 JSON、连接被拒，各有说明。只有一条记录时有些实现写成对象而不是数组，解析时容错。
- 远端曲目的标识带服务器前缀（`lib/domain/track.dart` 的 `TrackId.remote`，「服务器标识/服务器上的 id」）：同一首歌换一台同类服务器不会认错，写进队列快照后重启还能找回该问谁要地址。只按第一个斜杠切，因为服务器上的 id 可能是文件路径。
- 播放前解析地址（`lib/audio/playable_resolver.dart`）：本地曲目的地址就是文件；远端曲目的地址带着可能过期的凭据，在下发给引擎之前才向服务器换。换不到的那首被跳过，原因经错误流告诉用户；队列里仍保留全部曲目。应用启动时先装只认本地的解析器，状态管理建好之后再换成会问服务器的那个。
- 浏览一台服务器（`lib/features/server/`）：资料库顶部多一排服务器（添加了才有），点进去是最近添加的专辑、歌单、艺人；顶部可搜索（对话框输入，结果分专辑与曲目）；专辑页与歌单页共用一套详情：封面、名字、说明、一个「播放」主按钮、曲目列表，点一首就把整个列表设为队列。远端封面在服务器来源加载好后显示，之前是占位（`lib/widgets/cover_art.dart` 一个组件覆盖所有页面）。
- 服务器请求失败后的重试策略（`lib/app/retry.dart`）：自动重试两次（各等 0.4 秒、0.8 秒）再把原因交给界面。状态管理默认会退避重试十次、最长 6.4 秒一次，网络不好时用户要盯着转圈几十秒。
- 锁屏封面与队列同步接进应用启动（`lib/app/muse_app.dart`）：状态管理建好后给播放器装上解析器、给系统媒体控制装上封面定位；来源加载好之后把当前曲目重新发给系统，锁屏上的封面才会更新。队列同步在非演示模式启动：进后台立刻把队列存到服务器，回到前台读一遍所有服务器，五分钟内别的设备换过歌、而且和这里不同，才弹一次对话框问「在其它设备继续？」（按钮写「接着听 / 不了」，不写是与否）；演示模式全部关着，不联网。
- 存队列失败（比如服务器暂时连不上）时不丢：待存的内容留着，下次进后台或下一轮节流再存。这是测试逼出来的：原实现存失败就把待存内容扔了，之后永远不会再存。
- 离线下载的核心机制：下载表（数据库第 4 版，带迁移）、`lib/data/downloads/download_manager.dart`（下载到按服务器分层的目录，重复下载复用已有文件，删除时文件与记录一起清）、解析器优先用本地文件——下载过的歌断网也能播，没下载过的照旧向服务器要地址。下载失败的说明带状态码且不带凭据。
- 界面测试跑在模拟时间里：直接 `await` 数据库的监听流永远等不到（要真实时间），一次性查询包在「启动后推进帧」的辅助里才能完成。项目之前的规矩在这里再次应验。
- 写文件是真实 IO：界面测试里点了下载之后，要用 `tester.runAsync` 放真实时间、并和推帧交替，等下载落库再断言；提示条这类有时机的装饰不作为断言对象，落库的记录才是本质契约。
- 下载与连接器要共用同一个客户端工厂：页面的下载管理器自己造真实客户端的话，测试里的假服务器收不到请求，下载永远完不成。ServerConnector 现在把工厂暴露成 `newClient`，下载管理器跟随它。

- UI 方向变更（用户指示）：转向液态玻璃。新命题已登记进审美状态机；实现为 `lib/widgets/glass.dart`（MuseGlass：背景模糊 24 叠薄雾加高光描边，模糊只在 iOS 启用，其余平台退化为纯薄雾）与 MuseGlassAppBar；外壳改为悬浮玻璃胶囊导航加玻璃迷你条，`extendBody` 让内容从下方滚过；四个页签的页首换成玻璃页首，详情页与列表底部内边距抬高。玻璃只到结构层：全屏播放页保持封面主导的沉浸，正文卡片不玻璃化。
- 截图作业的一次浅色全屏播放页截成了启动白屏（画面里只有状态栏），已重跑整个 iOS 工作流验证是偶发还是回归；其余十九张玻璃版截图正常。
- 浅色玻璃曾经看不出玻璃：薄雾 alpha 0.66 叠在暖白页面上等于一块白板，截图与玻璃化前逐字节相同。调薄雾到 0.38、描边改用正文色（alpha 0.14）后五张浅色截图都有变化（熵 +0.07、边缘均值变化），玻璃感在静态截图里仍然克制——结构层本就不该抢戏。
- 第二版玻璃（用户要求「整体 UI 重新设计」后）：旧版的问题是材质逻辑，不是参数——像素量化显示页首 83% 是 (255,255,255) 纯白，与页面暖白 #FFFAF2 色温断裂，读成「贴了张白纸」。新版薄雾取页面底色的色相再提亮（浅色 L=0.97、深色 L=0.10），加顶部定向高光（光从上方来）和底边收光（有厚度），描边 0.5px 只在亮边起作用。资料库页熵 2.12→2.73，边缘密度不变——多了光感，没加噪。
- 所有按压都有反馈（用户要求）：主题层把 IconButton、ListTile、TextButton、Switch 的涟漪与高亮统一成玻璃提亮（取底色色相，不是 Material 默认的蓝灰；InkSparkle 只有 Android 有，用 InkRipple 全平台一致）。全屏页的封面与歌词行没有 Material ink，包了 `MusePressable`：按压缩 94–96%、表面提亮一档，减弱动效时只保留亮度变化。
- 歌词页曾经整片中段空白（y=160–440 一行都没有）：根因是演示曲目经数据库往返后 `TrackId` 变了，provider 覆盖表按 id 永远不命中；加上 `_ensureLyrics` 只在 `didUpdateWidget` 里调，直接打开歌词面时首次 build 没有歌。改成按标题对 + `initState` 就找，重心 y=0.13→0.43，四象限 33/20/25/22。（`lib/features/playlists/`）：本地歌单与各服务器的歌单放在一起；进入页面时把服务器歌单镜像进本地表（断网时列表还在，服务器上删掉的这一轮先保留）；点服务器歌单进详情页播放，点本地歌单直接把里面的歌设为队列。镜像行标识是 `srv:<服务器>:<远端>`，服务器标识只按冒号拆，远端 id 里有任意字符都不影响。
- 状态管理 3.x 的 `ref.listen` 只能在组件的 build 方法里注册，放在启动后的异步回调里会直接断言失败。第一次接线就踩了这个。
- 自动释放的提供者用 `ref.read(…future)` 触发不会保活：Future 可能永远不会完成，副作用静默失败。要在 build 里挂副作用就 `ref.watch` 它，让监听保活；列表更新则交给数据库的监听流（写入会自动触发），不要手动 invalidate。
- 服务器列表的提供者要用表的监听流而不是一次性查询：页面打开之后才添加的服务器，一次性查询永远看不到。
- 界面里点了跳路由的页面，测试要么套用完整路由，要么给一条最小路由（占位详情页）；纯 MaterialApp 会在点击时抛「No GoRouter found in context」。
- 演示模式有 `server` 与 `server-album` 两个画面：一台固定的 Subsonic 假服务器，六张虚构专辑、三份歌单、四位艺人，封面用随包的四张演示图。

这一轮踩到的坑：

- iOS 流水线里归档与截图两个作业以「已取消」结束，作业的标注写着「作业多次尝试后仍未被 Runner 接管」并提示 macOS arm64 的容量限制：排了 15 分钟没拿到机器，被平台取消，不是构建问题。遇到这种取消就重跑失败的作业；模拟器构建与 XCTest 不受影响时，代码本身已经在那一步验证过。
- `Uri` 没有多值查询参数的入口（构造函数和 `replace` 都只有单值的 `queryParameters`）。一个键多个值（歌单里的多首歌）要自己拼查询串并逐项编码。
- `http.Response` 用字符串构造时按响应头里的字符集编码，没有声明就按 latin1，遇到中文直接抛异常。测试里的 JSON 响应要像真实服务器一样声明 UTF-8。
- 测试日志里找不到失败详情时，它在 CI 上传的产物 `coverage-and-test-log` 里的 `flutter-test.log`，不在作业日志尾部。
- 读取 JSON 时「先取外层对象、再取数组」的顺序不能反：把数组当对象去读会得到一个空对象，不报错，但音乐库识别会悄悄失效，浏览就不再限定在音乐库里。这种错静态检查抓不到，是适配器的用例抓到的。
- 界面测试跑在模拟时间里：直接 `await` 数据库的监听流永远等不到（要真实时间），一次性查询包在「启动后推进帧」的辅助里才能完成。项目之前的规矩在这里再次应验。
- 这台机器上文件的写入偶发不生效：脚本说写成功了，提交里却没有这次改动（一条导入反复丢）。写完立刻回读核对关键内容在不在；改动小的时候直接用编辑工具；提交前看 `git diff --cached --stat` 的文件数是否符合预期。合并冲突之后要确认状态里不再有「未合并路径」，否则下一次暂存会把带冲突标记的版本提交上去。
- 推送之后看 `git status -sb`：输出里有一行 `..` 的更新不一定是推上去了，也可能是只取回了远端的提交；出现「领先、落后各若干」就先合并再推。
- 状态管理 3.x 的异步提供者默认会自动重试（十次、指数退避），出错后先看到的是「转圈带着上一次的错误」，不是错误界面。定重试策略时要看它，不是只看界面代码。
- 参数名和字段名撞车：适配器里 `album(String id)` 的参数遮住了来源自己的 `id`，曲目把专辑标识当成了服务器标识。只有参数确实叫 `id` 的地方才需要写 `this.id`，分析器会提示哪些是多余的。
- 推送前必须看 `git diff --cached`：有一次我把一个 `{` 改成条件映射项却没改对应的收尾括号，静态检查只数括号（配平的）发现不了，格式化器直接报解析错误；更糟的是随后一次推送时本地修改和 CI 的格式化回推合并，把坏代码又带了回来。修正后再推送前先核对暂存的差异。
- 网络抖动时推送会失败在连接阶段（本机领先若干提交）：每次推送后看 `git status -sb`，不是 `ahead` 才算推上去了。
- 分析器把信息级提示也当错误：映射字面量里「有值才带上这一项」要写成空值感知的映射项（`'键': ?值`），空的列表字面量在没有上下文类型时要标明类型。

还没做的：

- 下载只到专辑/歌单这一层：没有按曲目单独下载的入口，也没有已下载列表的管理页（看哪些已下载、单独删除）。
- 搜索目前走一个对话框再进结果页，退出搜索回到浏览；没有边打边搜。
- 钥匙串在真机上的行为（卸载后条目保留、系统备份的取舍）没有验证；Jellyfin 的令牌每次启动重新登录，先简单正确，之后可以把令牌也放进钥匙串。
- 两类适配器都只在模拟数据上验证过，没有连过真实服务器；真实服务器（Navidrome 与 Jellyfin 各一台）的验证需要真机或至少能联网的环境。

M1 还差的三件事：

1. 真机验证：后台播放、锁屏控制、「用 Muse 打开」、文件 App 共享目录。需要 App Store Connect 的凭据走自动签名与 TestFlight（见下）。
2. 审美评审：命题、简报和五条设计决策已建在 `.aos/state.json`，证据库里有 12 份成品，覆盖手机（359×780）与平板（585×780，iPad Pro 13 英寸降采样）两种宽度，截图可复现（同一提交重跑逐字节一致）。交付门禁还缺两样，都要人看图：质量审判与验收结论。
   数值已经说明的事：两张手机全屏播放页的熵是 4.1 到 4.3，资料库页只有 1.9，「封面主导」在手机上成立。
   等你看图确认的三个疑点（都有数值依据，我没看图，不敢擅改）：
   - 手机深色全屏页：彩色占比 90%、平均饱和度 0.47，背景几乎完全被封面主色染满，可能不够「安静」。我倾向把背景往中性色收一些，让封面成为唯一的彩色重心。
   - 手机浅色全屏页：明暗反差 0.83，夜景封面压在浅底上可能显得很重。
   - 平板布局是手机的直接拉宽，没有专门设计：全屏页视觉重心在纵向 0.29 处，上方两个象限占 92%、下方各只占 4%，下半幅基本是空的（手机上重心在 0.42）；封面只占画面宽度约四成（手机上近九成）；资料库页留白 98%。平板深色页的彩色占比更到了 97%。候选方向：全屏页改成封面与信息左右分栏、封面按画面高度取尺寸；资料库改成专辑网格；背景色向中性色混合。
3. 验证通过后把版本号升到 0.1.0。

## M4 歌词

- [x] LRC 解析器 `lib/data/lyrics/lrc.dart`：`[mm:ss]`/`.xx`/`.xxx`/`:xx` 四种时间写法、一行多时间标签、`offset:` 整首偏移、`ti/ar/al/by` 元数据跳过、增强格式的单词时间标签剥掉；纯音乐声明优先于零散的时间标签。`Lyrics.lineAt` 二分查当前行。
- [x] 歌词展示页：全屏播放页的第二面，点封面翻过去，封面缩成顶部一行；当前行用主文字色，其余淡下去，随播放滚到视口上三分之一；拖动浏览松手三秒回当前行；点任一行跳播。
- [x] 歌词来源：本地同名 `.lrc`（UTF-8，容忍 BOM）→ LRCLIB（按艺术家、标题、时长查，404 与网络错误都当没有）→ 各平台接口（未接）。远端曲目跳过本地文件直接问在线。
- [x] 歌词缓存进 `lyrics_cache` 表（schema 5）：存解析前的 LRC 原文而不是解析后的行，格式改动时不用迁移；纯音乐存空串，没找到不写行（下次再问）。解析器只认一个 `LyricsCacheStore` 接口，`MuseDatabase` 实现它。
- [x] 网易云加密层 `lib/data/online/netease/crypto.dart`：weapi（固定密钥 AES-CBC → 随机密钥 AES-CBC → RSA 加密反转后的随机密钥）、eapi 与 linuxapi（固定密钥 AES-ECB，大写十六进制）。RSA 公钥从 SubjectPublicKeyInfo 的 DER 里剥两层读出模与指数。往返解密验证通过。
- [x] 网易云接口层 `lib/data/online/netease/netease_api.dart`：搜索、播放地址、歌词三个接口走 weapi；cookie 带设备信息与登录态，header 带浏览器 UA 与 Referer；错误码翻成一句说得清的原因（301 要登录、403 不能播、502 暂不可用）。
- [x] 网易云适配器 `lib/data/online/netease/netease_source.dart`：实现 `MusicSource`，搜索翻成 `Track`（标识 `netease:<id>`），封面带 `?param=WxH` 缩放，不支持的操作抛 `MusicSourceException`。在线平台的播放地址有时效，走 `OnlinePlayable.playUrl` 异步路径——`MusicSource.resolvePlayable` 是同步签名，拿不到。
- [x] 扫码登录接口：`qrKey` 拿 key → 二维码内容是 `https://music.163.com/login?codekey=<key>` → `qrCheck` 轮询。800 过期抛错，801 未扫返回 null，802 已扫待确认返回空串，803 成功时从 `Set-Cookie` 里挑出 `MUSIC_U` 与 `__csrf` 拼成 cookie。`http` 包把多值头合并成一个字符串，按逗号拆时只认白名单里的 name。
- [x] 登录页 `lib/features/settings/netease_login_page.dart`：拿 key → 渲染二维码（`qr_flutter`，白底 220）→ 每两秒轮询 → 成功后 cookie 存进钥匙串（键 `netease.cookie`）。五种状态各有文案：获取中、等扫、已扫等确认、成功、过期；过期给「重新获取」。离开页面停轮询。设置页「在线平台」段有入口。
- [x] 搜索页 `lib/features/online/netease_search_page.dart`：输入框在页面上，防抖 400 毫秒；结果按曲目列出，点一首把整个结果列表排进队列（`player.setTracks`）。没登录时顶部说明并给去登录的入口。来源与 cookie 都是 provider，登录页存完 cookie 后 `invalidate` 让来源重建。播放链上 `SourcePlayableResolver.onlineFor` 按平台名分发，`OnlinePlayable.playUrl` 异步拿有时效的地址。
- [x] QQ 音乐接口层 `lib/data/online/qq/qq_music_api.dart`：和网易云不同，QQ 的接口不需要加密——GET 带 query，复杂参数以 JSON 字符串放进 `data`。搜索走 `c.y.qq.com`，播放地址走 `u.y.qq.com` 的 `vkey.GetVkeyServer`（`sip[0] + purl` 拼起来，中间要补斜杠），歌词走 `fcg_query_lyric_new`。登录态从 cookie 的 `uin` 读。
- [x] QQ 音乐适配器 `lib/data/online/qq/qq_music_source.dart`：实现 `MusicSource` + `OnlinePlayable`，标识 `qq:<songmid>`。搜索页改成通用的 `OnlineSearchPage`，按平台名取来源与 cookie——网易云与 QQ 共用一个页面。`onlineSourceFor` 按平台名分发。
- [x] QQ 音乐登录页 `lib/features/settings/qq_login_page.dart`：手动填 `uin` 与 `qqmusic_key`，页面上写了从浏览器哪里拿。验证方式是搜一首歌并拿一次播放地址——能拿到才算 cookie 有效。扫码留到 M7。

## M5 引擎 B

- [x] 参数模型 `lib/audio/eq_models.dart`：十个频段的 EQ（31 Hz 到 16 kHz，±12 dB），五个内置预设按听感场景起名（关闭、夜听、人声、低音、高音），不按流派；响度均衡目标 −14 LUFS、最大提升 8 dB、true-peak 不超过 −1 dBTP、只衰减的引擎不提升；频谱按对数分条（人耳听 100→200 和 1k→2k 是一样的距离）。
- [x] 原生引擎 `ios/Runner/MuseEngineB.swift`：`AVAudioEngine` + `AVAudioPlayerNode` + `AVAudioUnitEQ`（十段）+ `AVAudioUnitTimePitch`，mixer 后接 tap；方法通道 `muse/engine_b`，频谱事件通道 `muse/spectrum`。Dart 侧 `lib/audio/native_engine_backend.dart`。
- [x] 引擎选择 `lib/audio/switchable_backend.dart`：每首歌开始前决定——iOS 且（EQ 不是关闭、或响度开着、或频谱开着）且曲目是本地文件 → B；其余走 A。切换时先停另一个，两边不同时出声。
- [x] EQ 页 `lib/features/settings/eq_page.dart`：预设按听感场景起名（关闭、夜听、人声、低音、高音），十个频段滑块，响度均衡开关；关闭时滑块不可拖。设置页有入口。
- [x] 频谱 `lib/features/player/spectrum_bar.dart`：进度条上方一排 24 高的细条，中线对齐像呼吸不像柱子，主色带透明；只在引擎 B 跑时才有数据。
- [x] 频谱用 Accelerate 的 vDSP 做真 FFT：汉宁窗压泄漏，`vDSP_ctoz` 拆实部虚部，`vDSP_fft_zrip` 变换，`vDSP_zvabs` 取幅度；按对数频率聚合 32 条，−60 dB 到 0 dB 压到 0–1。Simulator 编译通过。
- [x] EQ 与响度**存盘**：以前 EQ 页只 `setState`，重启回 flat、引擎也不知道。现在预设序列化成「id」或「id:g1,g2,…」存进 `AppearanceSettings`，启动时喂给 `SwitchableBackend`。
- [x] 频谱条**默认开**：`spectrumOn` 以前默认 false 且没有入口，频谱条从来没动过。
- [x] 播放速度：长按播放按钮弹倍速菜单（0.5–2x），不是 1x 时按钮右下角亮角标。速度不跨启动——它是临时的。`setSpeed` 两端早就写了，一直没 UI。
- [ ] XCTest 校准：EQ 曲线与预设一致，响度增益与模型一致——要真机音频，CI 的模拟器验不了。

## M6 Last.fm、元数据编辑、睡眠定时

- [x] 睡眠定时 `lib/audio/sleep_timer.dart`：倒计时（15/30/45/60 分钟）或「本曲结束」，到点 3 秒淡出后暂停，再把音量放回去。读 `clock` 包的时钟，测试里 `fakeAsync` 能驱动。全屏播放页顶栏有月亮按钮：开着时点亮并报剩余时间。
- [x] 元数据编辑 `lib/features/library/tag_editor.dart`：从资料库曲目的菜单进，改标题、艺术家、专辑、专辑艺术家、流派、年份。只改应用里的记录（`tag_overrides` 表，schema 6），不动原文件——文件可能只读、可能在服务器上、改坏了没法撤。多次写合并，null 表示清空。
- [x] Last.fm 客户端 `lib/data/scrobble/lastfm_api.dart`：`auth.getMobileSession` 登录、`track.scrobble` 上报、md5 按参数名排序签名。错误码翻成可操作的提示（4 认证失败、9 会话过期重新登录、13 签名不对）。
- [x] Last.fm 设置页 `lib/features/settings/lastfm_login_page.dart`：填自己申请的 API key、secret、账号密码；登录后会话存钥匙串。Muse 不内置 key——内置的会被所有人共用，一限流全挂。
- [x] scrobble 队列 `scrobble_queue` 表（schema 7）：离线攒着，联网再发；会话过期（code 9）抛出去不继续发。
- [x] 「一首播完」的钩子 `PlayerController.onTrackFinished`：切到下一首或队列到头时触发，带上听了多久。睡眠定时的「本曲结束」和 Last.fm 都靠它——以前 `SleepTimer.onTrackCompleted` 根本没人调。
- [x] 元数据覆盖**真的叠上去了**：以前 `tag_overrides` 表写了、编辑页写了，但没有任何地方读它——改了曲名资料库还是旧的。现在 `tracksProvider` 一次查全部覆盖叠到曲目上，`watchTracks` 监听两张表（`tableUpdates`）。测试验证：改覆盖后列表重推、叠出来的标题是新名、没改的字段保留。
- [ ] 验收：重扫后覆盖还在（覆盖按曲目 id 存，重扫不改 id——理论上在，真机验）。

## M7 酷狗

- [x] 酷狗 `lib/data/online/kugou/`：搜索（`mobilecdn.kugou.com/api/v3/search/song`）、播放地址（`wwwapi.kugou.com/yy/index.php?r=play/getdata`，按 `hash`）、歌词（`krcs.kugou.com/search` 拿 accesskey 再 `download` 取 base64 包着的 LRC）。GET 无加密，不用登录——游客能搜能播，音质低一档。
- [x] 曲目标识 `kugou:<hash>`；搜索页、设置页入口、路由 `/settings/kugou/search`；`onlineSourceFor('kugou')`。
- [x] ~~咪咕、酷我~~：用户决定不做（两家都有签名校验，比酷狗麻烦）。M7 就是酷狗一个。

## M8 打磨与上架材料

- [x] 中文本地化：许可页、日期选择、文本选择菜单都是中文。
- [x] 隐私政策 `docs/privacy-policy.md`：不收集不上传；存了什么、在哪、什么时候联网、带什么过去，逐条列清；和 `PrivacyInfo.xcprivacy` 一致（不追踪、不收集、只用 UserDefaults 与文件时间戳）。
- [x] App Store 描述 `docs/app-store.md`：副标题、描述、关键词、六张截图的文案、分类、年龄分级。
- [x] 版本号升到 0.8.0；真机验证过了再升 1.0.0。
- [x] 苹果设计语言：字体阶梯换成 Dynamic Type（Body 17、Large Title 34，SF 度量）；分隔线与三级文字用苹果语义色的固定透明度（29%/36%、30%/60%）；设置页改成分组列表（灰底、白卡片 10pt 圆角、卡片间 24、段标题 Footnote 灰）。`lib/widgets/apple_group.dart`。
- [x] 120 帧：`CADisableMinimumFrameDurationOnPhone` 已声明；频谱条包进 `RepaintBoundary`、用 `ValueNotifier` 驱动、`CustomPaint` 标 `isComplex`——每帧只重画 32 根条，不碰整页；进度条也隔离。
- [x] 用户否了第一版分组卡片（太碎、太空、段标题太小太灰、灰底和玻璃页首打架），按网易云参考图重做：段标题 22pt 粗黑、一段一张卡、卡片间 16、设置页换纯色大标题页首；资料库页顶加「最近在听」封面卡片（140×196，横向滚）。
- [x] 开源参考调研（找能抄的 Flutter 音乐播放器 UI）：
  - **Harmonoid**（★1.8k，drift + features 结构和 Muse 一样）——**PolyForm Strict，不能抄代码**，只看了结构。
  - **sylvakru**（★629，Apache-2.0，自托管 + 本地，和 Muse 定位一致）——手机端是纯列表 + 磨砂玻璃胶囊迷你播放器；**抄了它的曲目长按菜单**（底部弹层：封面头 + 立即播放 / 下一首 / 加入队列 / 编辑信息），Muse 不做「删除」「移动到顶部」。`lib/features/library/track_sheet.dart`。
  - **myune_music**（★509，Apache-2.0，中文）——桌面优先（窗口标题栏、快捷键），手机 UI 不适用。
  - **Grey**（MIT）——2020 年停更。
  - 结论：没有一个能整包抄的 iOS 风 Flutter 音乐播放器；Muse 现在的「液态玻璃 + 封面卡片 + 分组列表」方向和它们比是对的，继续自己走，交互细节照抄。
- [x] 内容页统一成「封面优先」：资料库「最近在听」横滚卡片（`CardShelf`）；歌单两列网格、按 id 取色相的方形封面；两页标题都靠左。设置类页面保持纯色大标题 + 分组列表。modlens 对三页的评价都是「协调」。
- [x] 全屏播放页：控制行下面加了一行——歌词当前句（跟随播放）+「歌词」按钮，没歌词时显示专辑名。填掉了底部四分之一的空白，也让「点封面进歌词」有了提示。深色下背景从封面取色，文字都读得清。
- [x] 歌词页当前行：截图里从来没高亮过。根因是 `PlayerController` 的进度变化只更新私有字段不推快照——所有看 `snapshot.position` 的 UI（歌词页、锁屏）都停在 0，只有直接听 controller 的进度条会动。修了：进度每 500ms 推一次快照，定位立即推。顺带把当前行拉成 24pt 粗 + 琥珀短线，其它 16pt 40% 透明。
- [x] 「写了 setter 没人调」审计：扫了 `setEq / setLoudness / setSpectrum / setSpeed / setVolume / onTrackCompleted` 的调用方。三个是孤岛（EQ 不存盘、频谱没入口、速度没 UI），一个从没被触发（睡眠定时「本曲结束」）。加上前面的 position 不推快照，这周一共修了四个「代码写了、数据没到」的 bug——都是截图看出来的。
- [x] 第五个孤岛：元数据编辑——表、页、写方法都有，没人读。审计方法补一条：**写了表要查谁读它**，不只查 setter 谁调。
- [ ] 五个主要页面的截图审判（等用户看图）：资料库、歌单、设置、全屏播放、歌词。
- [ ] 真机验证：装 ipa 到注册的设备上，过一遍 M1–M7 的验收项。
- [ ] TestFlight 上传：要 App Store 类型的描述文件。

## M4 验收

- [x] 审美验收：33 份证据经用户审判通过（judge: human），三轴命中锚点 X+2 Y+3 Z+1，交付门禁 passed。
- [ ] 网易云扫码登录在真机上走通（二维码渲染、轮询、cookie 存进钥匙串、搜索能播）。
- [ ] QQ 音乐填 cookie 在真机上走通（验证能拿到播放地址、搜索能播）。
- [ ] 歌词页在真机上随播放滚动、点行跳播。
- [x] 版本号：已是 0.8.0（M8 进行中）；真机验证过了再升 1.0.0。

## 需要用户提供

1. Bundle ID 已解决：项目改成 ASC 里的 `com.liudubin.melodyhub`（用户决定）。App 名叫「Muse-ls」是建 App 时填的，不影响代码。
2. **TestFlight 还差一份 App Store 描述文件**（2026-12-13 更新）。签名流程已经理顺：
   - 证书密码：Secret `IOS_P12_PASSWORD` 之前不是精确的 `1`（两份 `.p12` 的导出密码经离线 MAC 校验确认都是 `1`），已重设；macOS 钥匙串只认旧格式的 `.p12`，流水线里先用 openssl 解开再重打。
   - 手动签名参数只写进 Runner 目标自己的构建配置（`tool/apply_signing.py`）。走 xcodebuild 命令行会落到 SwiftPM 插件包上，归档报 “does not support provisioning profiles”。
   - 两个发布身份：AdHoc 包用 `com.liudubin.app` + `liudubin-adhoc`，导出为构建产物 `Muse-adhoc.ipa`，开发者后台登记过的两台设备可直接装；TestFlight 必须用 App Store Connect 里的 App 记录（Muse-ls → `com.liudubin.melodyhub`）配 **App Store 类型**的描述文件，AdHoc 包传不上去。
   - 构建号取流水线的运行序号（`GITHUB_RUN_NUMBER` → `CFBundleVersion`），同一版本号可以反复上传。
   **需要你做**：API Key 建不了描述文件（接口返回 403，权限不够）。请到开发者后台建一份：Profiles → + → Distribution → App Store → App ID 选「 MelodyHub (com.liudubin.melodyhub)」→ 证书选「dubin liu」的 Apple Distribution → 名字随意 → 下载，把 `.mobileprovision` 放进仓库的 `ios/signing/appstore.mobileprovision`（或直接发我）。放进去后流水线自动开始上传 TestFlight；推送只走 TestFlight，AdHoc 包改为手动触发时勾选或打标签时才出。
   已完成的部分：API Key、Issuer ID、Team ID 三个 Variables 已写入仓库；`.p8` 私钥经 GitHub Secrets API 写入 Secret `APPSTORE_API_PRIVATE_KEY`（本机没有加密库，用纯 Python 实现了 libsodium 的 sealed box；源码应在 `tool/crypto/salsabox.py`，目前仓库里只有一个 CPython 3.15 的 pyc）。
2. ~~审美评审~~：已完成。用户人眼审过 33 份截图（手机与平板两种宽度），结论 OK；审判登记为 human pass，验收结论签发 aesthetic pass，交付门禁通过。
3. 带 workflow 权限的令牌已提供，存放在本机 `~/.config/muse/gh_token`。它的权限比需要的大，建议事后换成只含 `repo` 与 `workflow` 的细粒度令牌，或吊销重发。

## 交接说明

- 本机没有 Dart 与 Xcode：一切验证看 CI 日志。本机 git 不支持 rebase 与 `checkout --ours`；推送用 `~/.config/muse/push.sh`（先合并再推送，冲突时停下）。
- 本机工具都在 `~/.config/muse/`：`ci.py`（runs / wait / jobs / log）、`check_workflows.py`（提交前必跑）、`brace_ifs.py`（给 if 补花括号）、`ref_audio_metadata.py`（解析器的 Python 对照模型）。
- CI 会往 main 回推两类提交：Checks 的代码生成与格式化、iOS 的环境探测（内容变化时）；截图证据推到 `evidence` 分支。推送前先同步。
- 写 Dart 的纪律（每条都踩过）：`package:flutter/material.dart` 已整体弃用，界面用 `package:material_ui/material_ui.dart`；多行 `if` 一律带花括号；`switch` 的 `case` 后面不要直接写记录赋值；自定义查询方法不要与 drift 生成的表访问器同名；测试里 drift 与 matcher 的 `isNull` 会冲突，用 `show` 限定导入；生成代码不计入覆盖率。
- 当前驱动开发的模型不支持图像输入：看图判质量由用户或支持图像的模型执行，数值测量由本机工具做；没有看图只能写「技术通过，审美暂定」。
- 架构与规则见 `docs/architecture.md`；音频与状态管理包的 API 见 `docs/notes/`。
