import Flutter
import UIKit

/// 原生桥接：文件夹的 security-scoped bookmark、「用 Muse 打开」的文件接收。
///
/// 方法通道 `muse/native`：
/// - saveBookmark(path) → base64 书签
/// - resolveBookmark(base64) → 可访问的路径（失败返回 nil）
/// - releaseAllBookmarks()
/// - takePendingIncomingFiles() → 引擎还没连上时收到的文件
/// 事件通道 `muse/incoming_files`：推来一批已放进共享目录的文件路径。
public final class MuseNativePlugin: NSObject, FlutterPlugin, FlutterStreamHandler {
  public static let channelName = "muse/native"
  public static let eventsName = "muse/incoming_files"

  static let shared = MuseNativePlugin()

  private var methodChannel: FlutterMethodChannel?
  private var eventChannel: FlutterEventChannel?
  private var eventSink: FlutterEventSink?
  private var pendingIncoming: [String] = []
  private var accessedUrls: [URL] = []

  public static func register(with registrar: FlutterPluginRegistrar) {
    let plugin = shared
    let messenger = registrar.messenger()
    let methods = FlutterMethodChannel(name: channelName, binaryMessenger: messenger)
    let events = FlutterEventChannel(name: eventsName, binaryMessenger: messenger)
    plugin.methodChannel = methods
    plugin.eventChannel = events
    registrar.addMethodCallDelegate(plugin, channel: methods)
    events.setStreamHandler(plugin)
  }

  public func handle(_ call: FlutterMethodCall, result: @escaping FlutterResult) {
    switch call.method {
    case "saveBookmark":
      guard let path = call.arguments as? String else {
        result(FlutterError(code: "bad_args", message: "需要文件夹路径", details: nil))
        return
      }
      do {
        let url = URL(fileURLWithPath: path, isDirectory: true)
        let data = try url.bookmarkData(options: [], includingResourceValuesForKeys: nil, relativeTo: nil)
        result(data.base64EncodedString())
      } catch {
        result(FlutterError(code: "bookmark_failed", message: error.localizedDescription, details: nil))
      }
    case "resolveBookmark":
      guard let text = call.arguments as? String, let data = Data(base64Encoded: text) else {
        result(FlutterError(code: "bad_args", message: "书签不是合法的 base64", details: nil))
        return
      }
      do {
        var stale = false
        let url = try URL(
          resolvingBookmarkData: data, options: [], relativeTo: nil, bookmarkDataIsStale: &stale)
        if url.startAccessingSecurityScopedResource() {
          accessedUrls.append(url)
        }
        result(url.path)
      } catch {
        result(nil)
      }
    case "releaseAllBookmarks":
      for url in accessedUrls {
        _ = url.stopAccessingSecurityScopedResource()
      }
      accessedUrls.removeAll()
      result(nil)
    case "takePendingIncomingFiles":
      let files = pendingIncoming
      pendingIncoming.removeAll()
      result(files)
    default:
      result(FlutterMethodNotImplemented)
    }
  }

  public func onListen(
    withArguments arguments: Any?, eventSink events: @escaping FlutterEventSink
  ) -> FlutterError? {
    eventSink = events
    flushPending()
    return nil
  }

  public func onCancel(withArguments arguments: Any?) -> FlutterError? {
    eventSink = nil
    return nil
  }

  /// 把「用 Muse 打开」的文件搬进共享目录的 Imported 子目录，返回是否已处理。
  @discardableResult
  func importOpenedFile(at url: URL) -> Bool {
    guard url.isFileURL else { return false }
    let documents = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
    let directory = documents.appendingPathComponent("Imported", isDirectory: true)
    do {
      try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    } catch {
      return false
    }
    let accessing = url.startAccessingSecurityScopedResource()
    defer {
      if accessing {
        _ = url.stopAccessingSecurityScopedResource()
      }
    }
    var destination = directory.appendingPathComponent(url.lastPathComponent)
    if FileManager.default.fileExists(atPath: destination.path) {
      let name = destination.deletingPathExtension().lastPathComponent
      destination = directory.appendingPathComponent(
        "\(name)-\(Int(Date().timeIntervalSince1970)).\(destination.pathExtension)")
    }
    do {
      try FileManager.default.moveItem(at: url, to: destination)
    } catch {
      do {
        try FileManager.default.copyItem(at: url, to: destination)
      } catch {
        return false
      }
    }
    pendingIncoming.append(destination.path)
    flushPending()
    return true
  }

  private func flushPending() {
    guard let sink = eventSink, !pendingIncoming.isEmpty else { return }
    let files = pendingIncoming
    pendingIncoming.removeAll()
    sink(files)
  }
}
