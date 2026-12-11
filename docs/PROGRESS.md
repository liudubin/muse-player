# 进度与交接

更新时间：2026-12-11

## 里程碑状态

| # | 里程碑 | 状态 | 版本 | 验收 | 备注 |
|---|---|---|---|---|---|
| M0 | 骨架与 CI | 进行中 | 0.0.1 | Checks / iOS 流水线绿；TestFlight 出现 0.0.1 | 工作流文件推送受阻，见下 |
| M1 | 本地曲库 + 播放闭环 | 未开始 | 0.1.0 | 真机后台播放与锁屏控制正常 | 引擎 A |
| M2 | 电台与直播流 | 未开始 | 0.2.0 | HLS 与 Icecast 可播可切 | |
| M3 | Subsonic + Jellyfin | 未开始 | 0.3.0 | 两类服务器浏览、流播放、歌单与队列同步 | |
| M4 | 歌词 + 网易云 + QQ | 未开始 | 0.4.0 | 搜索、播放、扫码登录、LRC/QRC/YRC | |
| M5 | 引擎 B（EQ / 频谱 / 响度） | 未开始 | 0.5.0 | XCTest 校准通过；真机 EQ 可听出差异 | |
| M6 | Last.fm + 元数据编辑 + 睡眠定时 | 未开始 | 0.6.0 | 写回后重扫一致 | |
| M7 | 酷狗 + 咪咕 + 酷我 | 未开始 | 0.7.0 | 与 M4 同标准 | 酷我先调研 |
| M8 | 打磨与上架材料 | 未开始 | 1.0.0 | 完成标准全满足 | |

## 当前焦点（M0）

- [x] 建仓库与骨架文件
- [ ] Bootstrap 工作流跑通，iOS 工程文件入库
- [ ] Checks 工作流（格式 / analyze / 单测 / 覆盖率门槛）
- [ ] iOS 工作流（环境探测 + 模拟器构建与 XCTest + 未签名归档 + 截图证据）
- [ ] 自动签名与 TestFlight 0.0.1

三条工作流（`bootstrap.yml`、`checks.yml`、`ios.yml`）与 `tool/` 下三个辅助脚本已写好并通过本地校验（YAML 结构、needs 引用、shell 语法、脚本行为），只差推送到仓库。

已就绪的 M1 前置：

- `docs/notes/audio-api.md`：audio_service 0.18.19 与 just_audio 0.10.6 的确切签名与弃用项。
- `docs/notes/ui-data-api.md`：Riverpod 3、go_router 18、drift 2.36、file_picker 13、flutter_secure_storage 11 的变化与写法。
- `tool/make_fixtures.py`：15 个标签解析素材（ID3v2.2 / 2.3 / 2.4、FLAC、MP4 与三个坏文件），已用 mutagen 独立核对通过；Checks 在跑单测前现生成并复核，素材不入库。
- M1 写 Dart 解析器时注意：`expected.json` 里缺失的标签字段要断言为空，不只断言存在的字段。
- Checks 的格式步骤改为「CI 自动格式化并回推」，因为开发机没有 Dart SDK。

## 当前阻塞

`.github/workflows/*.yml` 的写入需要带 `workflow` 权限的凭据：当前 GitHub 集成凭据可写普通文件，但推送工作流文件时 GitHub 返回 `insufficient scopes`。解决：带 `workflow` 权限的 PAT，或给当前 GitHub 连接补上 workflow 权限。

## 待用户提供

1. 带 workflow 权限的凭据（二选一）：
   - PAT：classic 勾选 `repo` + `workflow`；或 fine-grained，仓库 `liudubin/muse-player` 的 Contents: Read and write、Workflows: Read and write、Actions: Read。
   - 给当前 GitHub 连接补 `workflow` 权限。
2. App Store Connect：新建 App 记录（Bundle ID `com.liudubin.museplayer`，显示名「Muse」）→ 生成 Admin 角色 API Key → 在仓库 Settings → Secrets and variables → Actions 添加：
   - Secret `APPSTORE_API_PRIVATE_KEY`（.p8 文件内容）
   - Variable `APPSTORE_ISSUER_ID`、`APPSTORE_API_KEY_ID`、`APPLE_TEAM_ID`

## 交接说明

- 本机没有 Dart 与 Xcode：一切验证看 CI 日志。
- 本机 Python 只能启动 Python 子进程：本地校验只用纯 Python（PyYAML、bashlex 装在 `/tmp/muse-pylibs`，丢了就重装到同一目录）。
- 本机做不了 Dart 语法检查（试过 tree-sitter 的 wasm 版、DartPad 远程分析、npm 上的纯 JS 解析器，均不可用）：Dart 代码小步推送，格式差异由 Checks 自动修复回推，类型与 API 问题以 `flutter analyze --fatal-infos` 的日志为准。
- 写音频相关代码前先读 `docs/notes/audio-api.md`。
- 仓库写入：普通文件经 GitHub MCP；工作流文件经带 workflow 权限的凭据走本机 git 推送。
- 架构与规则见 `docs/architecture.md`；CI 环境事实见 `docs/ci-environment.md`。
