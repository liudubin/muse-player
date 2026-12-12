/// 一行歌词：到这一行的开头要等多久，以及这一行唱什么。
///
/// 行里的文字已经去掉了时间标签；同一时间有多行（原文与译文叠在一起）时，
/// 它们是独立的 [LyricLine]，时间相同，由展示层决定怎么排。
class LyricLine implements Comparable<LyricLine> {
  const LyricLine({required this.at, required this.text});

  /// 距歌曲开头的时长。
  final Duration at;

  /// 这一行唱的内容；间奏之类的元数据行（「作词」「作曲」）也在这里。
  final String text;

  bool get isEmpty => text.trim().isEmpty;

  @override
  int compareTo(LyricLine other) => at.compareTo(other.at);

  @override
  bool operator ==(Object other) =>
      other is LyricLine && other.at == at && other.text == text;

  @override
  int get hashCode => Object.hash(at, text);

  @override
  String toString() => 'LyricLine(${at.inMilliseconds}ms, "$text")';
}

/// 一首歌的歌词：按时间排好的行，加上文件头里的元数据。
///
/// 纯音乐没有行，只有 [isInstrumental] 为真；展示层据此显示「纯音乐」而不是空白。
class Lyrics {
  const Lyrics({required this.lines, this.isInstrumental = false});

  /// 纯音乐：没有可唱的行。
  const Lyrics.instrumental() : this(lines: const [], isInstrumental: true);

  /// 没有歌词（找不到、或者还没加载）：与纯音乐区分开，纯音乐是「本来就没有」。
  const Lyrics.none() : this(lines: const []);

  /// 按时间升序；同一时间的多行保持文件里的先后顺序。
  final List<LyricLine> lines;

  /// 文件头声明这是纯音乐（LRC 里的「纯音乐」或「instrumental」）。
  final bool isInstrumental;

  bool get hasLines => lines.isNotEmpty;

  /// [position] 时刻正在唱的那一行：最后一个开始时间不晚于 [position] 的行。
  ///
  /// 还没到第一行（前奏）时返回空；同一时间有多行时返回其中第一行。
  LyricLine? lineAt(Duration position) {
    // 行已排好序，二分找到最后一行「at <= position」。
    var low = 0;
    var high = lines.length;
    while (low < high) {
      final mid = (low + high) >> 1;
      if (lines[mid].at <= position) {
        low = mid + 1;
      } else {
        high = mid;
      }
    }
    return low == 0 ? null : lines[low - 1];
  }

  @override
  String toString() =>
      'Lyrics(${lines.length} lines${isInstrumental ? ', instrumental' : ''})';
}

/// 解析 LRC 文本。
///
/// 支持的写法：
/// - 时间标签 `[mm:ss]`、`[mm:ss.xx]`、`[mm:ss.xxx]`、`[mm:ss:xx]`（冒号分隔的百分秒）；
/// - 一行里多个时间标签（`[00:12.00][01:30.00]同一句`），每个时间各生成一行；
/// - 元数据标签 `[ti:]`、`[ar:]`、`al:`、`by:]`、`offset:]`（整首的时间偏移，毫秒，正值提前）；
/// - 增强格式里的单词时间 `<mm:ss.xx>` 被剥掉，只留文字（逐字高亮留给以后的引擎）。
///
/// 不是 LRC 的输入（没有任何时间标签）返回 [Lyrics.none]；带时间标签的行才进 [Lyrics.lines]。
Lyrics parseLrc(String source) {
  // [offset:] 让整首歌词提前或推后；正值提前。
  var offsetMs = 0;
  final lines = <LyricLine>[];
  var instrumental = false;
  var sawTimestamp = false;

  for (final raw in source.split(RegExp(r'\r\n|\r|\n'))) {
    final line = raw.trim();
    if (line.isEmpty) continue;

    // 行首连续的方括号标签：时间标签收集起来，元数据标签当场处理。
    final tags = <String>[];
    var rest = line;
    final tagPattern = RegExp(r'^\[([^\]]*)\]');
    while (true) {
      final match = tagPattern.firstMatch(rest);
      if (match == null) break;
      tags.add(match.group(1)!.trim());
      rest = rest.substring(match.end());
    }

    final times = <Duration>[];
    for (final tag in tags) {
      final time = _parseTimestamp(tag);
      if (time != null) {
        times.add(time);
        continue;
      }
      // 元数据标签：只认 offset，其余（ti/ar/al/by）不是歌词行，跳过。
      final meta = _parseMetadata(tag);
      if (meta != null) {
        if (meta.$1 == 'offset') {
          offsetMs = int.tryParse(meta.$2) ?? 0;
        }
        continue;
      }
      // 既不是时间也不是认识的元数据：当作元数据行里的说明文字（「作词」之类），
      // 但只有它整行都不是时间标签时才算。
    }

    // 增强格式的单词时间标签剥掉。
    final text = rest
        .replaceAll(RegExp(r'<\d{1,3}:\d{1,2}(?:[.:]\d{1,3})?>'), '')
        .trim();

    if (times.isEmpty) {
      // 没有时间标签的行：只在整首都没出现过时间标签时才算「有歌词但没时间」。
      // 这里先记下，最后决定是不是 none。
      continue;
    }
    sawTimestamp = true;
    for (final time in times) {
      lines.add(
        LyricLine(
          at: time - Duration(milliseconds: offsetMs),
          text: text,
        ),
      );
    }
  }

  if (!sawTimestamp) {
    // 一行时间标签都没有：看文件头是不是声明了纯音乐。
    if (RegExp(
      r'\[(?:纯音乐|instrumental)\]',
      caseSensitive: false,
    ).hasMatch(source)) {
      return const Lyrics.instrumental();
    }
    return const Lyrics.none();
  }

  lines.sort();
  return Lyrics(lines: lines, isInstrumental: instrumental);
}

Duration? _parseTimestamp(String tag) {
  // mm:ss、mm:ss.xx、mm:ss.xxx、mm:ss:xx
  final match = RegExp(
    r'^(\d{1,3}):(\d{1,2})(?:[.:](\d{1,3}))?$',
  ).firstMatch(tag);
  if (match == null) return null;
  final minutes = int.parse(match.group(1)!);
  final seconds = int.parse(match.group(2)!);
  if (seconds > 59) return null;
  var fraction = match.group(3) ?? '';
  // 两位是百分秒、三位是毫秒；一位按十分之一秒。
  final fractionValue = int.parse(fraction.padRight(3, '0'));
  return Duration(
    milliseconds: ((minutes * 60 + seconds) * 1000) + fractionValue,
  );
}

(String, String)? _parseMetadata(String tag) {
  final colon = tag.indexOf(':');
  if (colon <= 0) return null;
  final key = tag.substring(0, colon).trim().toLowerCase();
  final value = tag.substring(colon + 1).trim();
  return (key, value);
}
