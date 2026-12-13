import Accelerate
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

  /// 把 PCM 缓冲区做一次 FFT，按对数频率聚合成 32 条。
  ///
  /// 用 Accelerate 的 vDSP：先加汉宁窗压泄漏，再做实数 FFT，取幅度。
  /// 频率按对数分（30 Hz 到 16 kHz）：人耳听 100→200 和 1k→2k 是一样的距离，条才均匀。
  private var fftSetup: FFTSetup?
  private var fftLog2n: vDSP_Length = 10
  private var window: [Float] = []

  private func pushSpectrum(_ buffer: AVAudioPCMBuffer) {
    guard let channel = buffer.floatChannelData?[0] else { return }
    let n = Int(buffer.frameLength)
    guard n >= 1024 else { return }
    let fftSize = 1024
    if fftSetup == nil {
      fftLog2n = vDSP_Length(log2(Double(fftSize)))
      fftSetup = vDSP_create_fftsetup(fftLog2n, FFTRadix(kFFTRadix2))
      window = [Float](repeating: 0, count: fftSize)
      vDSP_hann_window(&window, vDSP_Length(fftSize), Int32(vDSP_HANN_NORM))
    }
    guard let setup = fftSetup else { return }

    // 加窗后做实数 FFT。vDSP 的实数 FFT 要 DSPSplitComplex（实部虚部分开），
    // 先用 vDSP_ctoz 把交错数组拆进去，再做，再用 vDSP_zvabs 取幅度。
    var input = [Float](repeating: 0, count: fftSize)
    for i in 0..<fftSize { input[i] = channel[i] * window[i] }
    var realp = [Float](repeating: 0, count: fftSize / 2)
    var imagp = [Float](repeating: 0, count: fftSize / 2)
    var magnitudes = [Float](repeating: 0, count: fftSize / 2)
    input.withUnsafeBufferPointer { inPtr in
      realp.withUnsafeMutableBufferPointer { realPtr in
        imagp.withUnsafeMutableBufferPointer { imagPtr in
          var split = DSPSplitComplex(realp: realPtr.baseAddress!, imagp: imagPtr.baseAddress!)
          vDSP_ctoz(UnsafePointer<DSPComplex>(OpaquePointer(inPtr.baseAddress!)), 2, &split, 1, vDSP_Length(fftSize / 2))
          vDSP_fft_zrip(setup, &split, 1, fftLog2n, FFTDirection(FFT_FORWARD))
          magnitudes.withUnsafeMutableBufferPointer { magPtr in
            vDSP_zvabs(&split, 1, magPtr.baseAddress!, 1, vDSP_Length(fftSize / 2))
          }
        }
      }
    }

    // 按对数频率聚合成 32 条。
    let sampleRate = buffer.format.sampleRate
    let hzPerBin = sampleRate / Double(fftSize)
    let bands = 32
    let lowHz = 30.0, highHz = 16000.0
    let ratio = pow(highHz / lowHz, 1.0 / Double(bands))
    var out = [Double](repeating: 0, count: bands)
    var low = lowHz
    for i in 0..<bands {
      let high = low * ratio
      let from = Int(low / hzPerBin)
      let to = max(from + 1, Int(high / hzPerBin))
      var peak: Float = 0
      for k in from..<min(to, magnitudes.count) where k >= 0 {
        if magnitudes[k] > peak { peak = magnitudes[k] }
      }
      // 幅度转 dB 再压到 0–1：−60 dB 以下当 0，0 dB 当 1。汉宁窗的相干增益约 0.5，补回去。
      let db = peak > 0 ? 20 * log10(Double(peak) * 2) : -60
      out[i] = max(0, min(1, (db + 60) / 60))
      low = high
    }
    latestSpectrum = out
  }

  private func emitSpectrum() {
    guard let sink = eventSink, let spec = latestSpectrum else { return }
    sink(spec)
  }
}
