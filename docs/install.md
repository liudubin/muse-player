# 安装与运行

## TestFlight（推荐）

main 分支每次成功构建后，CI 自动把包上传到 TestFlight。手机打开 TestFlight App，接受测试邀请或打开公开链接，安装「Muse」。

## 用 Xcode 装到自己手机

需要 Mac 与 Xcode 15 以上：

```bash
git clone https://github.com/liudubin/muse-player.git
cd muse-player
flutter pub get
open ios/Runner.xcworkspace
```

在 Signing & Capabilities 选择你的 Team，连接手机后 Run。

## 模拟器体验

在 Actions → iOS 工作流的产物里下载 simulator 版 App，然后：

```bash
xcrun simctl install booted Muse.app
```
