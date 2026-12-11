import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:muse_player/data/library/audio_metadata.dart';

/// 用 tool/make_fixtures.py 生成的素材与 expected.json 做黄金样本比对。
/// expected.json 里缺失的标签字段表示解析结果必须为空。
void main() {
  final fixtures = Directory('test/fixtures/tags');
  final expected = File('${fixtures.path}/expected.json');
  if (!expected.existsSync()) {
    fail('缺少测试素材：先运行 python3 tool/make_fixtures.py');
  }
  final document =
      jsonDecode(expected.readAsStringSync()) as Map<String, Object?>;
  final entries = [
    for (final raw in document['fixtures']! as List<Object?>)
      raw! as Map<String, Object?>,
  ];

  test('素材清单非空且包含各类容器', () {
    expect(entries, isNotEmpty);
    final containers = [
      for (final entry in entries)
        (entry['properties']! as Map<String, Object?>)['container'],
    ];
    expect(
      containers,
      containsAll(<Object?>[
        'id3v2.2',
        'id3v2.3',
        'id3v2.4',
        'flac',
        'mp4',
        'mp3',
      ]),
    );
    expect(
      entries.where((entry) => entry['expectError'] == true).length,
      greaterThanOrEqualTo(3),
    );
  });

  for (final entry in entries) {
    final file = entry['file']! as String;
    test(file, () {
      // 进度行：万一某个用例卡住，日志里最后一个「▶」就是位置。
      debugPrintSynchronously('▶ $file');
      final bytes = File('${fixtures.path}/$file').readAsBytesSync();
      if (entry['expectError'] == true) {
        expect(
          () => parseAudioMetadata(bytes),
          throwsA(isA<AudioMetadataException>()),
          reason: '应当报错',
        );
        debugPrintSynchronously('✓ $file（按预期报错）');
        return;
      }

      final metadata = parseAudioMetadata(bytes);
      final tags = metadata.tags;
      final expectedTags = entry['tags']! as Map<String, Object?>;
      expect(tags.title, expectedTags['title']);
      expect(tags.artist, expectedTags['artist']);
      expect(tags.album, expectedTags['album']);
      expect(tags.albumArtist, expectedTags['albumArtist']);
      expect(tags.genre, expectedTags['genre']);
      expect(tags.year, expectedTags['year']);
      expect(tags.trackNumber, expectedTags['trackNumber']);
      expect(tags.trackTotal, expectedTags['trackTotal']);
      expect(tags.discNumber, expectedTags['discNumber']);
      expect(tags.discTotal, expectedTags['discTotal']);
      expect(tags.isEmpty, expectedTags.isEmpty);

      final properties = metadata.properties;
      final expectedProperties = entry['properties']! as Map<String, Object?>;
      expect(properties.container, expectedProperties['container']);
      expect(properties.sampleRate, expectedProperties['sampleRate']);
      expect(properties.channels, expectedProperties['channels']);
      expect(properties.bitrate, expectedProperties['bitrate']);
      final expectedMilliseconds = expectedProperties['durationMs'] as int?;
      final actualMilliseconds = properties.duration?.inMilliseconds;
      expect(actualMilliseconds, isNotNull);
      expect(
        (actualMilliseconds! - expectedMilliseconds!).abs(),
        lessThanOrEqualTo(50),
        reason: '时长 $actualMilliseconds 毫秒，期望 $expectedMilliseconds 毫秒',
      );

      final expectedPicture = entry['picture'] as Map<String, Object?>?;
      final picture = metadata.picture;
      if (expectedPicture == null) {
        expect(picture, isNull);
      } else {
        expect(picture, isNotNull);
        expect(picture!.mimeType, expectedPicture['mimeType']);
        expect(picture.size?.width, expectedPicture['width']);
        expect(picture.size?.height, expectedPicture['height']);
        expect(picture.bytes.sublist(0, 4), <int>[0x89, 0x50, 0x4E, 0x47]);
        expect(
          parseAudioMetadata(bytes, extractPicture: false).picture,
          isNull,
        );
      }
      debugPrintSynchronously('✓ $file');
    });
  }

  test('空输入直接报错', () {
    expect(
      () => parseAudioMetadata(Uint8List(0)),
      throwsA(isA<AudioMetadataException>()),
    );
    expect(
      () => parseAudioMetadata(Uint8List(3)),
      throwsA(isA<AudioMetadataException>()),
    );
  });
}
