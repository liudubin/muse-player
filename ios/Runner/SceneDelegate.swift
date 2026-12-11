import Flutter
import UIKit

class SceneDelegate: FlutterSceneDelegate {

  override func scene(_ scene: UIScene, openURLContexts URLContexts: Set<UIOpenURLContext>) {
    // 「用 Muse 打开」送来的是文件 URL，必须在这里接住；
    // 交给 Flutter 会被当成一条深链路由。其余 URL（自定义 scheme）照常交给 Flutter。
    let files = URLContexts.filter { $0.url.isFileURL }
    let others = URLContexts.subtracting(files)
    for context in files {
      MuseNativePlugin.shared.importOpenedFile(at: context.url)
    }
    if !others.isEmpty {
      super.scene(scene, openURLContexts: others)
    }
  }
}
