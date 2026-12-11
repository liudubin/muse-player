import 'dart:convert';
import 'dart:typed_data';

/// 音频文件的标签。空字段为 null。
class AudioTags {
  const AudioTags({
    this.title,
    this.artist,
    this.album,
    this.albumArtist,
    this.genre,
    this.year,
    this.trackNumber,
    this.trackTotal,
    this.discNumber,
    this.discTotal,
  });

  final String? title;
  final String? artist;
  final String? album;
  final String? albumArtist;
  final String? genre;
  final int? year;
  final int? trackNumber;
  final int? trackTotal;
  final int? discNumber;
  final int? discTotal;

  bool get isEmpty =>
      title == null &&
      artist == null &&
      album == null &&
      albumArtist == null &&
      genre == null &&
      year == null &&
      trackNumber == null &&
      trackTotal == null &&
      discNumber == null &&
      discTotal == null;
}

/// 音频流的基本属性。
class AudioProperties {
  const AudioProperties({
    required this.container,
    this.sampleRate,
    this.channels,
    this.bitrate,
    this.duration,
  });

  /// 容器：`id3v2.2`、`id3v2.3`、`id3v2.4`、`mp3`、`flac`、`mp4`。
  final String container;
  final int? sampleRate;
  final int? channels;

  /// 每秒比特数。
  final int? bitrate;

  /// 能从容器精确读出，或按帧估算。
  final Duration? duration;
}

/// 图片的像素尺寸。
class ImageSize {
  const ImageSize(this.width, this.height);

  final int width;
  final int height;

  @override
  bool operator ==(Object other) =>
      other is ImageSize && other.width == width && other.height == height;

  @override
  int get hashCode => Object.hash(width, height);
}

/// 文件内嵌的封面。
class EmbeddedPicture {
  const EmbeddedPicture({
    required this.mimeType,
    required this.bytes,
    this.size,
  });

  final String mimeType;
  final Uint8List bytes;
  final ImageSize? size;
}

/// 解析结果。
class AudioMetadata {
  const AudioMetadata({
    required this.tags,
    required this.properties,
    this.picture,
  });

  final AudioTags tags;
  final AudioProperties properties;
  final EmbeddedPicture? picture;
}

/// 文件不是可识别的音频，或数据不完整。
class AudioMetadataException implements Exception {
  const AudioMetadataException(this.message);

  final String message;

  @override
  String toString() => 'AudioMetadataException: $message';
}

const List<int> _id3Magic = [0x49, 0x44, 0x33];
const List<int> _flacMagic = [0x66, 0x4C, 0x61, 0x43];
const List<int> _ftyp = [0x66, 0x74, 0x79, 0x70];
final RegExp _fourDigits = RegExp(r'\d{4}');
final RegExp _numberPair = RegExp(r'^(\d+)(?:\s*/\s*(\d+))?');
final RegExp _genreNumber = RegExp(r'^\((\d+)\)\s*(.*)$');

/// 从文件字节解析标签、流属性与内嵌封面。
///
/// 支持 ID3v2.2 / 2.3 / 2.4（含扩展头、页脚、四种文本编码、APIC）、FLAC
/// （STREAMINFO、VORBIS_COMMENT、PICTURE）、MP4 / M4A（mvhd、mdhd、mp4a 的
/// esds、iTunes ilst）以及无标签的 MPEG 帧。
///
/// [extractPicture] 为 false 时不读封面，扫描曲库时可省去大量字节拷贝。
/// 文件不是音频、或声明长度超出实际数据时抛出 [AudioMetadataException]。
AudioMetadata parseAudioMetadata(
  Uint8List bytes, {
  bool extractPicture = true,
}) {
  if (bytes.length < 4) {
    throw const AudioMetadataException('文件为空或过短');
  }
  final reader = _Reader(bytes);
  try {
    if (reader.startsWith(_id3Magic)) {
      return _parseId3(reader, extractPicture: extractPicture);
    }
    if (reader.startsWith(_flacMagic)) {
      return _parseFlac(reader, extractPicture: extractPicture);
    }
    if (reader.startsWith(_ftyp, 4)) {
      return _parseMp4(reader, extractPicture: extractPicture);
    }
    if (_readMpegFrameHeader(reader, 0) case final first?) {
      return _mpegOnly(reader, 0, first, 'mp3');
    }
    throw const AudioMetadataException('不是可识别的音频容器');
  } on _Truncated catch (error) {
    throw AudioMetadataException('文件被截断：${error.what}');
  }
}

class _Truncated implements Exception {
  const _Truncated(this.what);

  final String what;
}

class _Reader {
  _Reader(this.bytes) : view = ByteData.sublistView(bytes);

  final Uint8List bytes;
  final ByteData view;

  int get length => bytes.length;

  void require(int offset, int count) {
    if (offset < 0 || count < 0 || offset + count > bytes.length) {
      throw _Truncated('偏移 $offset 处需要 $count 字节，文件只有 $length 字节');
    }
  }

  int u8(int offset) {
    require(offset, 1);
    return view.getUint8(offset);
  }

  int u16be(int offset) {
    require(offset, 2);
    return view.getUint16(offset, Endian.big);
  }

  int u24be(int offset) {
    require(offset, 3);
    return (u8(offset) << 16) | (u8(offset + 1) << 8) | u8(offset + 2);
  }

  int u32be(int offset) {
    require(offset, 4);
    return view.getUint32(offset, Endian.big);
  }

  int u32le(int offset) {
    require(offset, 4);
    return view.getUint32(offset, Endian.little);
  }

  bool startsWith(List<int> prefix, [int offset = 0]) {
    if (offset + prefix.length > bytes.length) {
      return false;
    }
    for (var index = 0; index < prefix.length; index += 1) {
      if (bytes[offset + index] != prefix[index]) {
        return false;
      }
    }
    return true;
  }

  Uint8List slice(int start, int end) {
    require(start, end - start);
    return Uint8List.sublistView(bytes, start, end);
  }
}

/// 按位读取，用于 MPEG-4 的 AudioSpecificConfig。
class _BitReader {
  _BitReader(this.bytes) : bitCount = bytes.length * 8;

  final Uint8List bytes;
  final int bitCount;
  int position = 0;

  int bits(int count) {
    var value = 0;
    for (var index = 0; index < count; index += 1) {
      if (position >= bitCount) {
        throw _Truncated('AudioSpecificConfig');
      }
      value =
          (value << 1) | ((bytes[position >> 3] >> (7 - (position & 7))) & 1);
      position += 1;
    }
    return value;
  }
}

// ---------------------------------------------------------------------------
// ID3v2
// ---------------------------------------------------------------------------

AudioMetadata _parseId3(_Reader reader, {required bool extractPicture}) {
  final major = reader.u8(3);
  if (major < 2 || major > 4) {
    throw AudioMetadataException('不支持的 ID3v2.$major');
  }
  final flags = reader.u8(5);
  final declaredSize = _syncsafe(
    reader.u8(6),
    reader.u8(7),
    reader.u8(8),
    reader.u8(9),
  );
  final hasFooter = flags & 0x10 != 0;
  final bodyEnd = 10 + declaredSize;
  if (bodyEnd + (hasFooter ? 10 : 0) > reader.length) {
    throw _Truncated('ID3 标签声明 $declaredSize 字节');
  }

  var body = reader.slice(10, bodyEnd);
  if (flags & 0x80 != 0) {
    body = _removeUnsynchronisation(body);
  }
  final frames = _Reader(body);
  final builder = _TagBuilder();
  EmbeddedPicture? picture;
  var position = 0;

  if (flags & 0x40 != 0) {
    // 扩展头：2.4 的大小是同步安全整数且包含长度字段自身；2.3 的大小不含自身 4 字节。
    position += major == 4
        ? _syncsafe(frames.u8(0), frames.u8(1), frames.u8(2), frames.u8(3))
        : 4 + frames.u32be(0);
    if (position > frames.length) {
      throw const _Truncated('ID3 扩展头');
    }
  }

  final idLength = major == 2 ? 3 : 4;
  final headerSize = major == 2 ? 6 : 10;
  while (position + headerSize <= frames.length) {
    if (frames.bytes[position] == 0) break; // 填充区
    final id = String.fromCharCodes(
      frames.slice(position, position + idLength),
    );
    final frameSize = switch (major) {
      2 => frames.u24be(position + 3),
      4 => _syncsafe(
        frames.u8(position + 4),
        frames.u8(position + 5),
        frames.u8(position + 6),
        frames.u8(position + 7),
      ),
      _ => frames.u32be(position + 4),
    };
    final frameFlags = major == 2 ? 0 : frames.u16be(position + 8);
    final payloadStart = position + headerSize;
    final payloadEnd = payloadStart + frameSize;
    if (payloadEnd > frames.length) {
      throw _Truncated('ID3 帧 $id');
    }
    position = payloadEnd;

    // 2.3：第二字节最高位是压缩（需要 zlib），不支持，跳过。
    if (major == 3 && frameFlags & 0x0080 != 0) {
      continue;
    }
    // 2.4：第二字节 0x08 压缩、0x04 加密，跳过；0x02 本帧做了逆同步；0x01 带 4 字节数据长度。
    if (major == 4 && frameFlags & 0x000C != 0) {
      continue;
    }

    var payload = frames.slice(payloadStart, payloadEnd);
    if (major == 4 && frameFlags & 0x0002 != 0) {
      payload = _removeUnsynchronisation(payload);
    }
    if (major == 4 && frameFlags & 0x0001 != 0) {
      if (payload.length < 4) {
        continue;
      }
      payload = Uint8List.sublistView(payload, 4);
    }

    if ((id == 'APIC' || id == 'PIC') && extractPicture) {
      picture ??= _parseId3Picture(payload, version: major);
      continue;
    }
    if (id.codeUnitAt(0) != 0x54) continue; // 只处理 T*** 文本帧
    final text = _decodeId3Text(payload);
    if (text.isEmpty) {
      continue;
    }
    _applyTextFrame(builder, id, text);
  }

  final info = _findMpegFrames(reader, bodyEnd + (hasFooter ? 10 : 0));
  return AudioMetadata(
    tags: builder.build(),
    properties: AudioProperties(
      container: 'id3v2.$major',
      sampleRate: info?.first.sampleRate,
      channels: info?.first.channels,
      bitrate: info?.first.bitrate,
      duration: info?.duration,
    ),
    picture: picture,
  );
}

void _applyTextFrame(_TagBuilder builder, String id, String text) {
  switch (id) {
    case 'TIT2':
    case 'TT2':
      builder.title ??= text;
    case 'TPE1':
    case 'TP1':
      builder.artist ??= text;
    case 'TALB':
    case 'TAL':
      builder.album ??= text;
    case 'TPE2':
      builder.albumArtist ??= text;
    case 'TCON':
    case 'TCO':
      builder.genre ??= _stripGenreNumber(text);
    case 'TYER':
    case 'TYE':
    case 'TDRC':
    case 'TDRL':
    case 'TDOR':
      builder.year ??= _parseYear(text);
    case 'TRCK':
    case 'TRK':
      builder.applyTrack(text);
    case 'TPOS':
    case 'TPA':
      builder.applyDisc(text);
  }
}

/// 解析「序号」或「序号/总数」，已有的值不被覆盖。
(int?, int?) _numberOrKeep(int? currentNumber, int? currentTotal, String text) {
  final match = _numberPair.firstMatch(text.trim());
  if (match == null) {
    return (currentNumber, currentTotal);
  }
  return (
    currentNumber ?? int.tryParse(match.group(1)!),
    currentTotal ?? int.tryParse(match.group(2) ?? ''),
  );
}

int? _parseYear(String text) {
  final match = _fourDigits.firstMatch(text);
  return match == null ? null : int.tryParse(match.group(0)!);
}

/// 「(17)Rock」去掉编号前缀；只有编号时保留编号。
String _stripGenreNumber(String text) {
  final match = _genreNumber.firstMatch(text.trim());
  if (match == null) {
    return text;
  }
  final rest = match.group(2)!.trim();
  return rest.isEmpty ? match.group(1)! : rest;
}

String _decodeId3Text(Uint8List payload) {
  if (payload.isEmpty) {
    return '';
  }
  final encoding = payload[0];
  final body = Uint8List.sublistView(payload, 1);
  final text = switch (encoding) {
    1 => _decodeUtf16(body, defaultLittleEndian: true),
    2 => _decodeUtf16(body, defaultLittleEndian: false),
    3 => utf8.decode(body, allowMalformed: true),
    _ => latin1.decode(body),
  };
  final parts = text
      .split('\u0000')
      .map((part) => part.replaceAll('\uFEFF', '').trim())
      .where((part) => part.isNotEmpty);
  return parts.isEmpty ? '' : parts.first;
}

String _decodeUtf16(Uint8List body, {required bool defaultLittleEndian}) {
  var littleEndian = defaultLittleEndian;
  var start = 0;
  if (body.length >= 2 && body[0] == 0xFF && body[1] == 0xFE) {
    littleEndian = true;
    start = 2;
  } else if (body.length >= 2 && body[0] == 0xFE && body[1] == 0xFF) {
    littleEndian = false;
    start = 2;
  }
  final units = <int>[];
  for (var index = start; index + 1 < body.length; index += 2) {
    units.add(
      littleEndian
          ? body[index] | (body[index + 1] << 8)
          : (body[index] << 8) | body[index + 1],
    );
  }
  return String.fromCharCodes(units);
}

EmbeddedPicture? _parseId3Picture(Uint8List payload, {required int version}) {
  if (payload.isEmpty) {
    return null;
  }
  final encoding = payload[0];
  var position = 1;
  String mimeType;
  if (version == 2) {
    if (payload.length < position + 4) {
      return null;
    }
    final format = String.fromCharCodes(
      payload,
      position,
      position + 3,
    ).toUpperCase();
    mimeType = switch (format) {
      'PNG' => 'image/png',
      'JPG' || 'JPEG' => 'image/jpeg',
      _ => 'image/${format.toLowerCase()}',
    };
    position += 3;
  } else {
    final terminator = payload.indexOf(0, position);
    if (terminator < 0) {
      return null;
    }
    mimeType = latin1.decode(payload.sublist(position, terminator));
    position = terminator + 1;
  }
  if (position >= payload.length) {
    return null;
  }
  position += 1; // 图片类型
  position = _skipTerminatedString(payload, position, encoding);
  if (position < 0 || position > payload.length) {
    return null;
  }
  final bytes = Uint8List.fromList(payload.sublist(position));
  return EmbeddedPicture(
    mimeType: mimeType.isEmpty ? _sniffImageMime(bytes) : mimeType,
    bytes: bytes,
    size: _readImageSize(bytes),
  );
}

/// 跳过以编码对应终止符结束的字符串，返回终止符之后的偏移；找不到返回 -1。
int _skipTerminatedString(Uint8List bytes, int start, int encoding) {
  if (encoding == 1 || encoding == 2) {
    for (var index = start; index + 1 < bytes.length; index += 2) {
      if (bytes[index] == 0 && bytes[index + 1] == 0) {
        return index + 2;
      }
    }
    return -1;
  }
  return bytes.indexOf(0, start) < 0 ? -1 : bytes.indexOf(0, start) + 1;
}

Uint8List _removeUnsynchronisation(Uint8List bytes) {
  if (!_containsUnsynchronisation(bytes)) {
    return bytes;
  }
  final output = BytesBuilder(copy: false);
  for (var index = 0; index < bytes.length; index += 1) {
    output.addByte(bytes[index]);
    if (bytes[index] == 0xFF &&
        index + 1 < bytes.length &&
        bytes[index + 1] == 0x00) {
      index += 1;
    }
  }
  return output.takeBytes();
}

bool _containsUnsynchronisation(Uint8List bytes) {
  for (var index = 0; index + 1 < bytes.length; index += 1) {
    if (bytes[index] == 0xFF && bytes[index + 1] == 0x00) {
      return true;
    }
  }
  return false;
}

int _syncsafe(int a, int b, int c, int d) =>
    (a << 21) | (b << 14) | (c << 7) | d;

// ---------------------------------------------------------------------------
// 图片尺寸
// ---------------------------------------------------------------------------

ImageSize? _readImageSize(Uint8List bytes) {
  if (bytes.length >= 24 && bytes[0] == 0x89 && bytes[1] == 0x50) {
    final view = ByteData.sublistView(bytes);
    return ImageSize(
      view.getUint32(16, Endian.big),
      view.getUint32(20, Endian.big),
    );
  }
  if (bytes.length >= 4 && bytes[0] == 0xFF && bytes[1] == 0xD8) {
    var position = 2;
    while (position + 4 <= bytes.length) {
      if (bytes[position] != 0xFF) {
        position += 1;
        continue;
      }
      final marker = bytes[position + 1];
      // 无长度的标记：重新开始编号、独立标记本身等。
      if (marker == 0xFF ||
          marker == 0xD8 ||
          marker == 0x01 ||
          (marker >= 0xD0 && marker <= 0xD7)) {
        position += marker == 0xFF ? 1 : 2;
        continue;
      }
      final length = (bytes[position + 2] << 8) | bytes[position + 3];
      final isStartOfFrame =
          marker >= 0xC0 &&
          marker <= 0xCF &&
          marker != 0xC4 &&
          marker != 0xC8 &&
          marker != 0xCC;
      if (isStartOfFrame) {
        if (position + 9 > bytes.length) {
          return null;
        }
        return ImageSize(
          (bytes[position + 7] << 8) | bytes[position + 8],
          (bytes[position + 5] << 8) | bytes[position + 6],
        );
      }
      if (length < 2) {
        return null;
      }
      position += 2 + length;
    }
  }
  return null;
}

String _sniffImageMime(Uint8List bytes) {
  if (bytes.length >= 8 && bytes[0] == 0x89 && bytes[1] == 0x50) {
    return 'image/png';
  }
  if (bytes.length >= 3 && bytes[0] == 0xFF && bytes[1] == 0xD8) {
    return 'image/jpeg';
  }
  if (bytes.length >= 6 &&
      bytes[0] == 0x47 &&
      bytes[1] == 0x49 &&
      bytes[2] == 0x46) {
    return 'image/gif';
  }
  if (bytes.length >= 12 &&
      bytes[0] == 0x52 &&
      bytes[1] == 0x49 &&
      bytes[8] == 0x57 &&
      bytes[9] == 0x45) {
    return 'image/webp';
  }
  return 'application/octet-stream';
}

// ---------------------------------------------------------------------------
// MPEG 帧
// ---------------------------------------------------------------------------

class _MpegFrame {
  const _MpegFrame({
    required this.sampleRate,
    required this.channels,
    required this.bitrate,
    required this.samplesPerFrame,
    required this.frameLength,
  });

  final int sampleRate;
  final int channels;
  final int bitrate;
  final int samplesPerFrame;
  final int frameLength;
}

const List<int> _bitrateV1L1 = [
  0,
  32,
  64,
  96,
  128,
  160,
  192,
  224,
  256,
  288,
  320,
  352,
  384,
  416,
  448,
];
const List<int> _bitrateV1L2 = [
  0,
  32,
  48,
  56,
  64,
  80,
  96,
  112,
  128,
  160,
  192,
  224,
  256,
  320,
  384,
];
const List<int> _bitrateV1L3 = [
  0,
  32,
  40,
  48,
  56,
  64,
  80,
  96,
  112,
  128,
  160,
  192,
  224,
  256,
  320,
];
const List<int> _bitrateV2L1 = [
  0,
  32,
  48,
  56,
  64,
  80,
  96,
  112,
  128,
  144,
  160,
  176,
  192,
  224,
  256,
];
const List<int> _bitrateV2L23 = [
  0,
  8,
  16,
  24,
  32,
  40,
  48,
  56,
  64,
  80,
  96,
  112,
  128,
  144,
  160,
];
const List<int> _sampleRatesV1 = [44100, 48000, 32000];
const List<int> _sampleRatesV2 = [22050, 24000, 16000];
const List<int> _sampleRatesV25 = [11025, 12000, 8000];

_MpegFrame? _readMpegFrameHeader(_Reader reader, int offset) {
  if (offset < 0 || offset + 4 > reader.length) {
    return null;
  }
  final first = reader.u8(offset);
  final second = reader.u8(offset + 1);
  if (first != 0xFF || second & 0xE0 != 0xE0) {
    return null;
  }
  final versionBits = (second >> 3) & 0x03;
  final layerBits = (second >> 1) & 0x03;
  if (versionBits == 1 || layerBits == 0) {
    return null;
  }
  final third = reader.u8(offset + 2);
  final fourth = reader.u8(offset + 3);
  final bitrateIndex = third >> 4;
  final sampleRateIndex = (third >> 2) & 0x03;
  final padding = (third >> 1) & 0x01;
  if (bitrateIndex == 0 || bitrateIndex == 15 || sampleRateIndex == 3) {
    return null;
  }

  final isMpeg1 = versionBits == 3;
  final layer = 4 - layerBits;
  final bitrate =
      switch ((isMpeg1, layer)) {
        (true, 1) => _bitrateV1L1[bitrateIndex],
        (true, 2) => _bitrateV1L2[bitrateIndex],
        (true, 3) => _bitrateV1L3[bitrateIndex],
        (false, 1) => _bitrateV2L1[bitrateIndex],
        _ => _bitrateV2L23[bitrateIndex],
      } *
      1000;
  final sampleRate = switch (versionBits) {
    3 => _sampleRatesV1[sampleRateIndex],
    2 => _sampleRatesV2[sampleRateIndex],
    _ => _sampleRatesV25[sampleRateIndex],
  };
  final samplesPerFrame = layer == 1
      ? 384
      : (isMpeg1 || layer == 2 ? 1152 : 576);
  final coefficient = layer == 1 ? 12 : (layer == 3 && !isMpeg1 ? 72 : 144);
  var frameLength = (coefficient * bitrate) ~/ sampleRate + padding;
  if (layer == 1) {
    frameLength *= 4;
  }
  final channels = fourth >> 6 == 3 ? 1 : 2;
  return _MpegFrame(
    sampleRate: sampleRate,
    channels: channels,
    bitrate: bitrate,
    samplesPerFrame: samplesPerFrame,
    frameLength: frameLength,
  );
}

class _MpegScan {
  const _MpegScan(this.first, this.duration);

  final _MpegFrame first;
  final Duration? duration;
}

/// 从 [start] 开始逐帧计数估算时长；中途遇到无效帧头就停，剩余字节按首帧码率补足。
_MpegScan? _findMpegFrames(_Reader reader, int start) {
  final first = _readMpegFrameHeader(reader, start);
  if (first == null) {
    return null;
  }
  var position = start;
  var frames = 0;
  while (position + 4 <= reader.length) {
    final frame = _readMpegFrameHeader(reader, position);
    if (frame == null) {
      break;
    }
    frames += 1;
    position += frame.frameLength;
  }
  var microseconds =
      frames *
      first.samplesPerFrame *
      Duration.microsecondsPerSecond ~/
      first.sampleRate;
  final rest = reader.length - position;
  if (rest > first.frameLength) {
    microseconds += rest * 8 * Duration.microsecondsPerSecond ~/ first.bitrate;
  }
  return _MpegScan(first, Duration(microseconds: microseconds));
}

AudioMetadata _mpegOnly(
  _Reader reader,
  int start,
  _MpegFrame first,
  String container,
) {
  final scan =
      _findMpegFrames(reader, start) ??
      _MpegScan(
        first,
        Duration(
          microseconds:
              first.samplesPerFrame *
              Duration.microsecondsPerSecond ~/
              first.sampleRate,
        ),
      );
  return AudioMetadata(
    tags: const AudioTags(),
    properties: AudioProperties(
      container: container,
      sampleRate: scan.first.sampleRate,
      channels: scan.first.channels,
      bitrate: scan.first.bitrate,
      duration: scan.duration,
    ),
  );
}

// ---------------------------------------------------------------------------
// FLAC
// ---------------------------------------------------------------------------

AudioMetadata _parseFlac(_Reader reader, {required bool extractPicture}) {
  var position = 4;
  int? sampleRate;
  int? channels;
  Duration? duration;
  final builder = _TagBuilder();
  EmbeddedPicture? picture;

  while (position + 4 <= reader.length) {
    final header = reader.u8(position);
    final isLast = header & 0x80 != 0;
    final type = header & 0x7F;
    final length = reader.u24be(position + 1);
    final start = position + 4;
    final end = start + length;
    if (end > reader.length) {
      throw _Truncated('FLAC 元数据块 #$type');
    }
    if (type == 0 && length >= 18) {
      // 偏移 10 起：20 位采样率 | 3 位声道数减一 | 5 位位深减一 | 36 位总采样数。
      // 位深占第 3 个字节的最低位与第 4 个字节的高 4 位，所以总采样数是第 4 个字节的低 4 位加后 4 个字节。
      final packed = reader.slice(start + 10, start + 18);
      final rate = (packed[0] << 12) | (packed[1] << 4) | (packed[2] >> 4);
      final totalSamples =
          ((packed[3] & 0x0F) << 32) |
          (packed[4] << 24) |
          (packed[5] << 16) |
          (packed[6] << 8) |
          packed[7];
      sampleRate = rate;
      channels = ((packed[2] >> 1) & 0x07) + 1;
      if (rate > 0 && totalSamples > 0) {
        duration = Duration(
          microseconds: totalSamples * Duration.microsecondsPerSecond ~/ rate,
        );
      }
    } else if (type == 4) {
      _parseVorbisComment(reader.slice(start, end), builder);
    } else if (type == 6 && extractPicture && picture == null) {
      picture = _parseFlacPicture(reader.slice(start, end));
    }
    position = end;
    if (isLast) {
      break;
    }
  }
  if (sampleRate == null) {
    throw const AudioMetadataException('FLAC 缺少 STREAMINFO');
  }
  return AudioMetadata(
    tags: builder.build(),
    properties: AudioProperties(
      container: 'flac',
      sampleRate: sampleRate,
      channels: channels,
      duration: duration,
    ),
    picture: picture,
  );
}

void _parseVorbisComment(Uint8List block, _TagBuilder builder) {
  final reader = _Reader(block);
  var position = 4 + reader.u32le(0);
  final count = reader.u32le(position);
  position += 4;
  for (
    var index = 0;
    index < count && position + 4 <= block.length;
    index += 1
  ) {
    final length = reader.u32le(position);
    position += 4;
    if (length < 0 || position + length > block.length) {
      break;
    }
    final entry = utf8.decode(
      Uint8List.sublistView(block, position, position + length),
      allowMalformed: true,
    );
    position += length;
    final equals = entry.indexOf('=');
    if (equals <= 0) {
      continue;
    }
    final value = entry.substring(equals + 1).trim();
    if (value.isEmpty) {
      continue;
    }
    switch (entry.substring(0, equals).toUpperCase()) {
      case 'TITLE':
        builder.title ??= value;
      case 'ARTIST':
        builder.artist ??= value;
      case 'ALBUM':
        builder.album ??= value;
      case 'ALBUMARTIST':
      case 'ALBUM ARTIST':
      case 'ALBUM_ARTIST':
        builder.albumArtist ??= value;
      case 'GENRE':
        builder.genre ??= value;
      case 'DATE':
      case 'YEAR':
      case 'ORIGINALDATE':
        builder.year ??= _parseYear(value);
      case 'TRACKNUMBER':
        builder.applyTrack(value);
      case 'TRACKTOTAL':
      case 'TOTALTRACKS':
        builder.trackTotal ??= int.tryParse(value);
      case 'DISCNUMBER':
        builder.applyDisc(value);
      case 'DISCTOTAL':
      case 'TOTALDISCS':
        builder.discTotal ??= int.tryParse(value);
    }
  }
}

EmbeddedPicture? _parseFlacPicture(Uint8List block) {
  final reader = _Reader(block);
  final mimeLength = reader.u32be(4);
  final mime = latin1.decode(reader.slice(8, 8 + mimeLength));
  var position = 8 + mimeLength;
  final descriptionLength = reader.u32be(position);
  position += 4 + descriptionLength;
  position += 16; // 宽、高、色深、索引色数
  final dataLength = reader.u32be(position);
  position += 4;
  final bytes = Uint8List.fromList(
    reader.slice(position, position + dataLength),
  );
  return EmbeddedPicture(
    mimeType: mime,
    bytes: bytes,
    size: _readImageSize(bytes),
  );
}

// ---------------------------------------------------------------------------
// MP4 / M4A
// ---------------------------------------------------------------------------

class _Mp4State {
  int? movieTimescale;
  int? movieDuration;
  int? mediaTimescale;
  int? mediaDuration;
  bool hasSoundTrack = false;
  int? sampleRate;
  int? channels;
  int? bitrate;
  final builder = _TagBuilder();
  EmbeddedPicture? picture;
}

AudioMetadata _parseMp4(_Reader reader, {required bool extractPicture}) {
  final state = _Mp4State();
  _walkMp4Boxes(
    reader,
    0,
    reader.length,
    '',
    state,
    extractPicture: extractPicture,
  );
  if (!state.hasSoundTrack) {
    throw const AudioMetadataException('MP4 里没有音轨');
  }
  final timescale = state.mediaTimescale ?? state.movieTimescale;
  final duration = state.mediaDuration ?? state.movieDuration;
  Duration? length;
  if (timescale != null && timescale > 0 && duration != null && duration > 0) {
    length = Duration(
      microseconds: duration * Duration.microsecondsPerSecond ~/ timescale,
    );
  }
  return AudioMetadata(
    tags: state.builder.build(),
    properties: AudioProperties(
      container: 'mp4',
      sampleRate: state.sampleRate,
      channels: state.channels,
      bitrate: state.bitrate,
      duration: length,
    ),
    picture: state.picture,
  );
}

void _walkMp4Boxes(
  _Reader reader,
  int start,
  int end,
  String parent,
  _Mp4State state, {
  required bool extractPicture,
}) {
  var position = start;
  while (position + 8 <= end) {
    var size = reader.u32be(position);
    var headerSize = 8;
    if (size == 1) {
      if (position + 16 > end) {
        return;
      }
      if (reader.u32be(position + 8) != 0) return; // 超过 4 GiB 的 box 不处理
      size = reader.u32be(position + 12);
      headerSize = 16;
    } else if (size == 0) {
      size = end - position;
    }
    if (size < headerSize || position + size > end) {
      return;
    }
    final type = String.fromCharCodes(reader.slice(position + 4, position + 8));
    final bodyStart = position + headerSize;
    final bodyEnd = position + size;
    switch (type) {
      case 'moov':
      case 'trak':
      case 'mdia':
      case 'minf':
      case 'stbl':
      case 'udta':
      case 'ilst':
        _walkMp4Boxes(
          reader,
          bodyStart,
          bodyEnd,
          type,
          state,
          extractPicture: extractPicture,
        );
      case 'meta':
        _walkMp4Boxes(
          reader,
          bodyStart + 4,
          bodyEnd,
          type,
          state,
          extractPicture: extractPicture,
        );
      case 'mvhd':
        final full = _readMp4Time(reader, bodyStart, bodyEnd);
        state.movieTimescale = full.$1;
        state.movieDuration = full.$2;
      case 'mdhd':
        final full = _readMp4Time(reader, bodyStart, bodyEnd);
        if (!state.hasSoundTrack) {
          state.mediaTimescale = full.$1;
          state.mediaDuration = full.$2;
        }
      case 'hdlr':
        state.hasSoundTrack =
            state.hasSoundTrack ||
            reader.startsWith(const [0x73, 0x6F, 0x75, 0x6E], bodyStart + 8);
      case 'stsd':
        _parseMp4SampleDescription(reader, bodyStart, bodyEnd, state);
      default:
        if (parent == 'ilst') {
          _parseMp4Item(
            reader,
            type,
            bodyStart,
            bodyEnd,
            state,
            extractPicture: extractPicture,
          );
        }
        position = bodyEnd;
    }
  }
}

(int, int) _readMp4Time(_Reader reader, int start, int end) {
  final version = reader.u8(start);
  if (version == 1) {
    return (reader.u32be(start + 20), _mp4Long(reader, start + 24));
  }
  return (reader.u32be(start + 12), reader.u32be(start + 16));
}

int _mp4Long(_Reader reader, int offset) {
  final high = reader.u32be(offset);
  final low = reader.u32be(offset + 4);
  return high == 0 ? low : 0xFFFFFFFF; // 超过 32 位的时长按上限处理
}

void _parseMp4SampleDescription(
  _Reader reader,
  int start,
  int end,
  _Mp4State state,
) {
  var position = start + 8; // version、flags、entry_count
  while (position + 8 <= end) {
    final size = reader.u32be(position);
    final type = String.fromCharCodes(reader.slice(position + 4, position + 8));
    if (size < 8) {
      return;
    }
    final entryEnd = position + size;
    if (entryEnd > end) {
      return;
    }
    if (type == 'mp4a' && size >= 36) {
      // 条目头 8 字节之后：保留 6、数据引用 2、版本 2、修订 2、厂商 4，才是声道数与采样率。
      state.channels = reader.u16be(position + 24);
      state.sampleRate = reader.u32be(position + 32) >> 16;
      var child = position + 36;
      while (child + 8 <= entryEnd) {
        final childSize = reader.u32be(child);
        final childType = String.fromCharCodes(
          reader.slice(child + 4, child + 8),
        );
        if (childSize < 8) {
          break;
        }
        if (childType == 'esds') {
          _parseEsds(reader, child + 12, child + childSize, state);
        }
        child += childSize;
      }
    }
    position = entryEnd;
  }
}

void _parseEsds(_Reader reader, int start, int end, _Mp4State state) {
  final body = reader.slice(start, end);
  // ES_Descriptor：ES_ID 两字节、标志一字节，标志位决定后面是否跟着可选字段。
  var position = _enterDescriptor(body, 0, 0x03);
  if (position < 0 || position + 3 > body.length) {
    return;
  }
  final flags = body[position + 2];
  position += 3;
  if (flags & 0x40 != 0) position += 2; // 依赖的流
  if (flags & 0x20 != 0) {
    if (position >= body.length) {
      return;
    }
    position += 1 + body[position]; // URL 长度与内容
  }
  if (flags & 0x10 != 0) position += 2; // OCR 流

  // DecoderConfigDescriptor：对象类型 1、流类型 1、缓冲区 3、最大码率 4、平均码率 4。
  position = _enterDescriptor(body, position, 0x04);
  if (position < 0 || position + 13 > body.length) {
    return;
  }
  state.bitrate = reader.u32be(start + position + 9);

  // DecoderSpecificInfo：AudioSpecificConfig 的采样率索引与声道配置更准确。
  if (position + 13 >= body.length || body[position + 13] != 0x05) {
    return;
  }
  final config = _enterDescriptor(body, position + 13, 0x05);
  if (config < 0) {
    return;
  }
  final bits = _BitReader(body)..position = config * 8;
  try {
    if (bits.bits(5) == 31) bits.bits(6); // 扩展的对象类型
    final frequencyIndex = bits.bits(4);
    final channelConfiguration = bits.bits(4);
    const frequencies = [
      96000,
      88200,
      64000,
      48000,
      44100,
      32000,
      24000,
      22050,
      16000,
      12000,
      11025,
      8000,
      7350,
    ];
    if (frequencyIndex < frequencies.length) {
      state.sampleRate = frequencies[frequencyIndex];
    }
    if (channelConfiguration > 0) {
      state.channels = channelConfiguration;
    }
  } on _Truncated {
    return;
  }
}

/// 校验描述符标签并返回「标签 + 可变长度字段」之后的偏移；不是该标签返回 -1。
int _enterDescriptor(Uint8List body, int position, int tag) {
  if (position < 0 || position >= body.length || body[position] != tag) {
    return -1;
  }
  var cursor = position + 1;
  var length = 0;
  var count = 0;
  while (cursor < body.length && count < 4) {
    final byte = body[cursor];
    cursor += 1;
    count += 1;
    length = (length << 7) | (byte & 0x7F);
    if (byte & 0x80 == 0) {
      break;
    }
  }
  if (cursor + length > body.length) {
    return -1;
  }
  return cursor;
}

void _parseMp4Item(
  _Reader reader,
  String type,
  int start,
  int end,
  _Mp4State state, {
  required bool extractPicture,
}) {
  final builder = state.builder;
  var position = start;
  while (position + 8 <= end) {
    final size = reader.u32be(position);
    if (size < 16) {
      return;
    }
    final payloadStart = position + 16;
    final payloadEnd = position + size;
    if (payloadEnd > end) {
      return;
    }
    final dataType = reader.u8(position + 11);
    final payload = reader.slice(payloadStart, payloadEnd);
    final text = dataType == 1
        ? utf8.decode(payload, allowMalformed: true).trim()
        : '';
    switch (type) {
      case '\u00A9nam':
        builder.title ??= text;
      case '\u00A9ART':
        builder.artist ??= text;
      case '\u00A9alb':
        builder.album ??= text;
      case 'aART':
        builder.albumArtist ??= text;
      case '\u00A9gen':
        builder.genre ??= text;
      case '\u00A9day':
        builder.year ??= _parseYear(text);
      case 'trkn':
      case 'disk':
        if (payload.length >= 6) {
          final view = ByteData.sublistView(payload);
          final number = view.getUint16(2, Endian.big);
          final total = view.getUint16(4, Endian.big);
          if (type == 'trkn') {
            builder.trackNumber ??= number;
            builder.trackTotal ??= total == 0 ? null : total;
          } else {
            builder.discNumber ??= number;
            builder.discTotal ??= total == 0 ? null : total;
          }
        }
      case 'covr':
        if (extractPicture && state.picture == null) {
          state.picture = EmbeddedPicture(
            mimeType: dataType == 14
                ? 'image/jpeg'
                : (dataType == 13 ? 'image/png' : _sniffImageMime(payload)),
            bytes: Uint8List.fromList(payload),
            size: _readImageSize(payload),
          );
        }
    }
    position = payloadEnd;
  }
}

// ---------------------------------------------------------------------------
// 标签收集
// ---------------------------------------------------------------------------

class _TagBuilder {
  String? title;
  String? artist;
  String? album;
  String? albumArtist;
  String? genre;
  int? year;
  int? trackNumber;
  int? trackTotal;
  int? discNumber;
  int? discTotal;

  /// 解析「序号」或「序号/总数」，已有的值不被覆盖。
  void applyTrack(String text) {
    final pair = _numberOrKeep(trackNumber, trackTotal, text);
    trackNumber = pair.$1;
    trackTotal = pair.$2;
  }

  void applyDisc(String text) {
    final pair = _numberOrKeep(discNumber, discTotal, text);
    discNumber = pair.$1;
    discTotal = pair.$2;
  }

  AudioTags build() => AudioTags(
    title: title,
    artist: artist,
    album: album,
    albumArtist: albumArtist,
    genre: genre,
    year: year,
    trackNumber: trackNumber,
    trackTotal: trackTotal,
    discNumber: discNumber,
    discTotal: discTotal,
  );
}
