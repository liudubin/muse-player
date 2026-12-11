# Muse Player

iOS 首发、代码保持平台无关的 Flutter 音乐播放器。本地曲库、Subsonic/Jellyfin、网络电台与在线平台统一到一个播放队列。

- Flutter 3.50.3 / Dart 3.14.3，iOS 15.0+
- 编译、测试、截图、签名全部在 GitHub Actions 上完成

## 文档

- [架构](docs/architecture.md)
- [进度与交接](docs/PROGRESS.md)
- [安装与运行](docs/install.md)
- CI 环境探测结果：`docs/ci-environment.md`

## 流水线

| 工作流 | 触发 | 做什么 |
|---|---|---|
| Checks | 每次 push / PR | 格式、`flutter analyze --fatal-infos`、单测与覆盖率、代码生成一致性 |
| iOS | main / tag / 手动 | 构建 ipa、XCTest、模拟器截图、TestFlight |
| Bootstrap | 手动 | 用 `flutter create` 补齐缺失的工程文件 |

CI 环境探测结果在 [docs/ci-environment.md](docs/ci-environment.md)（内容变化时才更新）。截图证据推送到单独的 `evidence` 分支（`design/evidence/<日期>-<提交>/`），main 只由开发者推进（Checks 的自动格式化除外）。
