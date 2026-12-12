import 'package:muse_player/data/lyrics/lrc.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('parseLrc 的时间标签', () {
    test('两位百分秒', () {
      final lyrics = parseLrc('[00:12.50] hello');
      expect(lyrics.lines.single.at, const Duration(milliseconds: 12500));
      expect(lyrics.lines.single.text, 'hello');
    });

    test('三位毫秒', () {
      final lyrics = parseLrc('[01:02.345]x');
      expect(lyrics.lines.single.at, const Duration(milliseconds: 62345));
    });

    test('冒号分隔的百分秒', () {
      final lyrics = parseLrc('[00:12:34]x');
      expect(lyrics.lines.single.at, const Duration(milliseconds: 12340));
    });

    test('没有小数部分', () {
      final lyrics = parseLrc('[02:30]x');
      expect(lyrics.lines.single.at, const Duration(minutes: 2, seconds: 30));
    });

    test('秒数超过 59 不是时间标签', () {
      final lyrics = parseLrc('[00:75]x');
      expect(lyrics, isA<Lyrics>());
      expect(lyrics.hasLines, isFalse);
    });
  });

  group('parseLrc 的多时间标签', () {
    test('一行多个时间标签各生成一行', () {
      final lyrics = parseLrc('[00:10.00][01:30.00]副歌');
      expect(lyrics.lines, hasLength(2));
      expect(lyrics.lines[0].at, const Duration(seconds: 10));
      expect(lyrics.lines[1].at, const Duration(seconds: 90));
      expect(lyrics.lines.map((l) => l.text), everyElement('副歌'));
    });

    test('多时间标签的行排序后交错', () {
      final lyrics = parseLrc('[00:20.00][00:05.00]B\n[00:10.00]A');
      expect(lyrics.lines.map((l) => l.text), ['B', 'A', 'B']);
    });
  });

  group('parseLrc 的元数据', () {
    test('offset 正值让歌词提前', () {
      final lyrics = parseLrc('[offset:500]\n[00:10.00]x');
      expect(lyrics.lines.single.at, const Duration(milliseconds: 9500));
    });

    test('offset 负值让歌词推后', () {
      final lyrics = parseLrc('[offset:-200]\n[00:10.00]x');
      expect(lyrics.lines.single.at, const Duration(milliseconds: 10200));
    });

    test('ti ar al by 被忽略不进行', () {
      final lyrics = parseLrc(
        '[ti:歌名]\n[ar:歌手]\n[al:专辑]\n[by:工具]\n[00:01.00]x',
      );
      expect(lyrics.lines, hasLength(1));
      expect(lyrics.lines.single.text, 'x');
    });

    test('没有时间标签的说明行不进行', () {
      final lyrics = parseLrc('[00:01.00]x\n作词：某人\n作曲：另一人');
      expect(lyrics.lines, hasLength(1));
    });
  });

  group('parseLrc 的特殊输入', () {
    test('空字符串', () {
      expect(parseLrc('').hasLines, isFalse);
    });

    test('没有任何时间标签返回 none', () {
      final lyrics = parseLrc('只是一段文字\n没有标签');
      expect(lyrics.hasLines, isFalse);
      expect(lyrics.isInstrumental, isFalse);
    });

    test('声明纯音乐', () {
      final lyrics = parseLrc('[纯音乐]\n[00:00.00]');
      expect(lyrics.isInstrumental, isTrue);
    });

    test('instrumental 标签', () {
      final lyrics = parseLrc('[instrumental]');
      expect(lyrics.isInstrumental, isTrue);
    });

    test('Windows 换行', () {
      final lyrics = parseLrc('[00:01.00]a\r\n[00:02.00]b');
      expect(lyrics.lines.map((l) => l.text), ['a', 'b']);
    });

    test('增强格式的单词时间标签被剥掉', () {
      final lyrics = parseLrc('[00:10.00]<00:10.00>你<00:10.50>好');
      expect(lyrics.lines.single.text, '你好');
    });

    test('空文本的行保留（间奏）', () {
      final lyrics = parseLrc('[00:05.00]\n[00:10.00]x');
      expect(lyrics.lines, hasLength(2));
      expect(lyrics.lines.first.isEmpty, isTrue);
    });
  });

  group('Lyrics.lineAt', () {
    final lyrics = parseLrc(
      '[00:00.00]前奏\n[00:10.00]第一句\n[00:20.00]第二句\n[00:30.00]第三句',
    );

    test('正好在某一行的开始', () {
      expect(lyrics.lineAt(const Duration(seconds: 10))?.text, '第一句');
    });

    test('在两行之间', () {
      expect(lyrics.lineAt(const Duration(seconds: 15))?.text, '第一句');
    });

    test('还没到第一行', () {
      expect(lyrics.lineAt(const Duration(seconds: -1)), isNull);
    });

    test('最后一行之后', () {
      expect(lyrics.lineAt(const Duration(seconds: 99))?.text, '第三句');
    });

    test('没有行', () {
      expect(const Lyrics.none().lineAt(Duration.zero), isNull);
    });
  });
}
