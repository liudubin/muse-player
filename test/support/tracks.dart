import 'package:muse_player/domain/track.dart';

/// 本地测试曲目：/a.mp3 → 标题 A。
Track local(String name) {
  return Track(
    id: TrackId(kind: SourceKind.local, value: '1/$name.mp3'),
    title: name.toUpperCase(),
    location: Uri.file('/$name.mp3'),
  );
}
