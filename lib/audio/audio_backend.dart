import '../domain/track.dart';
import 'play_queue.dart';

/// 播放器的状态。
enum PlayerStatus { idle, loading, buffering, ready, completed }

/// 交给引擎播放的一项。
class Playable {
  const Playable({required this.track, this.uri, this.headers});

  final Track track;

  /// 播放地址；需要先解析地址的来源（在线平台）在没有地址时为空，引擎会跳过。
  final Uri? uri;
  final Map<String, String>? headers;
}

/// 播放引擎的抽象：引擎 A（just_audio）与引擎 B（原生 AVAudioEngine）都实现它。
///
/// 引擎只管按顺序播一个列表；顺序、循环、随机由 [PlayerController] 决定，
/// 所以循环与随机以「重新下发列表」或 [setRepeat] 的方式生效。
abstract class AudioBackend {
  /// 替换整个播放列表，停在第一项但不播放。
  Future<void> setQueue(List<Playable> items);

  Future<void> playIndex(int index, {Duration? startPosition});

  Future<void> play();

  Future<void> pause();

  Future<void> seek(Duration position);

  Future<void> setVolume(double volume);

  Future<void> setSpeed(double speed);

  Future<void> setRepeat(RepeatMode mode);

  Stream<Duration> get position;

  Stream<Duration?> get duration;

  Stream<bool> get playing;

  /// 引擎里的当前下标；列表循环、系统控制中心切歌都会让它变化。
  Stream<int?> get currentIndex;

  /// 一张列表播完时发出 [PlayerStatus.completed]（只在 [RepeatMode.off] 下出现）。
  Stream<PlayerStatus> get status;

  Stream<Object> get errors;

  Future<void> dispose();
}
