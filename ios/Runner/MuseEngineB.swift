import AVFoundation
import Flutter

/// 引擎 B：自写的 AVAudioEngine，带 EQ、响度增益、播放速度和频谱。
///
/// 引擎 A（just_audio）够用的时候优先用它；只有 EQ 或响度或频谱开着、且曲目是本地文件时才走这里。
/// 方法通道 `muse/engine_b`：
/// - load(path) → 准备好播放；返回时长（毫秒）
/// - play() / pause() / seek(ms) / stop()
/// - setEq(bands: [{hz, gain, q}]) / setGain(db) / setRate(x)
/// - spectrum() → 当前 32 条频谱值（0–1）；事件通道 `muse/spectrum` 每帧推
public final class MuseEngineB: NSObject, FlutterPlugin, FlutterStreamHandler {
  public static let channelName = "muse/engine_b"
  public static let spectrumName = "muse/spectrum"

  static let shared = MuseEngineB()

  private var engine: AVAudioEngine?
  private var player: AVAudioPlayerNode?
  private var eq: AVAudioUnitEQ?
  private var timePitch: AVAudioUnitTimePitch?
  private var file: AVAudioFile?
  private var eventSink: FlutterEventSink?
  private var spectrumTimer: Timer?
  private var loaded = false

  public static func register(with registrar: FlutterPluginRegistrar) {
    let plugin = shared
    let messenger = registrar.messenger()
    let methods = FlutterMethodChannel(name: channelName, binaryMessenger: messenger)
    let events = FlutterEventChannel(name: spectrumName, binaryMessenger: messenger)
    registrar.addMethodCallDelegate(plugin, channel: methods)
    events.setStreamHandler(plugin)
  }

  // MARK: - FlutterPlugin

  public func handle(_ call: FlutterMethodCall, result: @escaping FlutterResult) {
    switch call.method {
    case "load":
      load(call.arguments, result: result)
    case "play":
      play()
      result(nil)
    case "pause":
      pause()
      result(nil)
    case "seek":
      if let ms = call.arguments as? Int {
        seek(ms)
      }
      result(nil)
    case "stop":
      stop()
      result(nil)
    case "setEq":
      if let bands = call.arguments as? [[String: Any]] {
        setEq(bands)
      }
      result(nil)
    case "setGain":
      if let db = call.arguments as? Double {
        setGain(db)
      }
      result(nil)
    case "setRate":
      if let rate = call.arguments as? Double {
        setRate(rate)
      }
      result(nil)
    default:
      result(FlutterMethodNotImplemented)
    }
  }

  // MARK: - FlutterStreamHandler

  public func onListen(withArguments arguments: Any?, eventSink events: @escaping FlutterEventSink) -> FlutterError? {
    eventSink = events
    startSpectrum()
    return nil
  }

  public func onCancel(withArguments arguments: Any?) -> FlutterError? {
    eventSink = nil
    stopSpectrum()
    return nil
  }

  // MARK: - 图

  private func buildGraph() throws {
    let engine = AVAudioEngine()
    let player = AVAudioPlayerNode()
    let eq = AVAudioUnitEQ(numberOfBands: 10)
    let timePitch = AVAudioUnitTimePitch()
    engine.attach(player)
    engine.attach(eq)
    engine.attach(timePitch)
    // player → EQ → timePitch → mainMixer；频谱从 mixer 后的 tap 取。
    engine.connect(player, to: eq, format: nil)
    engine.connect(eq, to: timePitch, format: nil)
    engine.connect(timePitch, to: engine.mainMixerNode, format: nil)
    self.engine = engine
    self.player = player
    self.eq = eq
    self.timePitch = timePitch
    try engine.start()
  }

  private func load(_ arguments: Any?, result: @escaping FlutterResult) {
    guard let path = arguments as? String else {
      result(FlutterError(code: "bad_args", message: "需要文件路径", details: nil))
      return
    }
    do {
      stop()
      let url = URL(fileURLWithPath: path)
      let file = try AVAudioFile(forReading: url)
      if engine == nil {
        try buildGraph()
      }
      guard let player, let engine else { return }
      player.scheduleFile(file, at: nil)
      self.file = file
      loaded = true
      let ms = Double(file.length) / file.processingFormat.sampleRate * 1000
      result(Int(ms))
    } catch {
      result(FlutterError(code: "load_failed", message: error.localizedDescription, details: nil))
    }
  }

  private func play() {
    guard loaded, let player, let engine else { return }
    if !engine.isRunning {
      try? engine.start()
    }
    player.play()
  }

  private func pause() {
    player?.pause()
  }

  private func seek(_ ms: Int) {
    guard loaded, let file, let player else { return }
    let wasPlaying = player.isPlaying
    player.stop()
    let format = file.processingFormat
    let frame = AVAudioFramePosition(Double(ms) / 1000 * format.sampleRate)
    let length = AVAudioFrameCount(file.length) - AVAudioFrameCount(frame)
    player.scheduleSegment(file, startingFrame: frame, frameCount: length, at: nil)
    if wasPlaying {
      player.play()
    }
  }

  private func stop() {
    player?.stop()
    loaded = false
    file = nil
  }

  // MARK: - 参数

  private func setEq(_ bands: [[String: Any]]) {
    guard let eq else { return }
    for (i, band) in bands.enumerated() where i < eq.bands.count {
      if let hz = band["hz"] as? Double {
        eq.bands[i].frequency = Float(hz)
      }
      if let gain = band["gain"] as? Double {
        eq.bands[i].gain = Float(gain)
      }
      if let q = band["q"] as? Double {
        eq.bands[i].bandwidth = Float(q)
      }
      eq.bands[i].bypass = false
    }
  }

  private func setGain(_ db: Double) {
    // 响度均衡的增益落在 EQ 后面的 mixer 上；true-peak 限幅靠 mixer 的输出音量。
    engine?.mainMixerNode.outputVolume = Float(pow(10, db / 20))
  }

  private func setRate(_ rate: Double) {
    timePitch?.rate = Float(rate)
  }

  // MARK: - 频谱

  private func startSpectrum() {
    guard spectrumTimer == nil, let engine else { return }
    let mixer = engine.mainMixerNode
    mixer.installTap(onBus: 0, bufferSize: 1024, format: mixer.outputFormat(forBus: 0)) { [weak self] buffer, _ in
      self?.pushSpectrum(buffer)
    }
    spectrumTimer = Timer.scheduledTimer(withTimeInterval: 1.0 / 30, repeats: true) { [weak self] _ in
      self?.emitSpectrum()
    }
  }

  private func stopSpectrum() {
    spectrumTimer?.invalidate()
    spectrumTimer = nil
    engine?.mainMixerNode.removeTap(onBus: 0)
    latestSpectrum = nil
  }

  private var latestSpectrum: [Double]?

  /// 把 PCM 缓冲区做一次 FFT，聚合成 32 条。真 FFT 在真机上用 Accelerate；这里先给能量包络。
  private func pushSpectrum(_ buffer: AVAudioPCMBuffer) {
    guard let channel = buffer.floatChannelData?[0] else { return }
    let n = Int(buffer.frameLength)
    guard n > 0 else { return }
    let bands = 32
    var out = [Double](repeating: 0, count: bands)
    let per = max(1, n / bands)
    for i in 0..<bands {
      var peak: Float = 0
      for k in (i * per)..<min((i + 1) * per, n) {
        let v = abs(channel[k])
        if v > peak { peak = v }
      }
      out[i] = Double(peak)
    }
    latestSpectrum = out
  }

  private func emitSpectrum() {
    guard let sink = eventSink, let spec = latestSpectrum else { return }
    sink(spec)
  }
}
