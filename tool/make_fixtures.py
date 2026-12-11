#!/usr/bin/env python3
"""生成音频标签解析的测试素材，并用 mutagen 独立回读核对。

用法：
  python3 tool/make_fixtures.py            生成到 test/fixtures/tags/
  python3 tool/make_fixtures.py --verify   生成后用 mutagen 回读，并与 expected.json 逐项核对

素材是手工构造的最小文件：带标签的 ID3v2.2 / 2.3 / 2.4、FLAC、MP4，以及应当报错的坏文件。
expected.json 是 Dart 解析器（lib/data/library/）单测的黄金样本。
"""

from __future__ import annotations

import json
import struct
import sys
import zlib
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
OUT = ROOT / "test" / "fixtures" / "tags"

LATIN1, UTF16, UTF16BE, UTF8 = 0, 1, 2, 3
MP3_FRAMES = 40
MP3_FRAME_BYTES = 418
MP3_SAMPLE_RATE = 44100
MP3_BITRATE = 128000
MP3_DURATION_MS = round(MP3_FRAMES * 1152 * 1000 / MP3_SAMPLE_RATE)
MP4_BITRATE = 128000


# ---------- 基础编码 ----------


def be(value: int, size: int) -> bytes:
    return int(value).to_bytes(size, "big")


def le(value: int, size: int) -> bytes:
    return int(value).to_bytes(size, "little")


def syncsafe(value: int) -> bytes:
    """ID3 的 28 位同步安全整数：每字节最高位为 0。"""
    return bytes(((value >> 21) & 0x7F, (value >> 14) & 0x7F, (value >> 7) & 0x7F, value & 0x7F))


def encode_text(text: str, encoding: int) -> bytes:
    if encoding == LATIN1:
        return text.encode("latin-1")
    if encoding == UTF16:
        return b"\xff\xfe" + text.encode("utf-16-le")
    if encoding == UTF16BE:
        return text.encode("utf-16-be")
    return text.encode("utf-8")


def terminator(encoding: int) -> bytes:
    return b"\x00\x00" if encoding in (UTF16, UTF16BE) else b"\x00"


def png(width: int, height: int, rgb: tuple[int, int, int] = (0x33, 0x66, 0x99)) -> bytes:
    def chunk(kind: bytes, data: bytes) -> bytes:
        return be(len(data), 4) + kind + data + be(zlib.crc32(kind + data) & 0xFFFFFFFF, 4)

    rows = b"".join(b"\x00" + bytes(rgb) * width for _ in range(height))
    header = struct.pack(">IIBBBBB", width, height, 8, 2, 0, 0, 0)
    return b"\x89PNG\r\n\x1a\n" + chunk(b"IHDR", header) + chunk(b"IDAT", zlib.compress(rows, 9)) + chunk(b"IEND", b"")


# ---------- ID3v2 ----------


def id3_frame(frame_id: str, payload: bytes, version: int) -> bytes:
    if version == 2:
        return frame_id.encode("ascii") + be(len(payload), 3) + payload
    size = syncsafe(len(payload)) if version == 4 else be(len(payload), 4)
    return frame_id.encode("ascii") + size + b"\x00\x00" + payload


def text_frame(frame_id: str, text: str, version: int, encoding: int = LATIN1) -> bytes:
    return id3_frame(frame_id, bytes([encoding]) + encode_text(text, encoding), version)


def apic_frame(image: bytes, version: int, encoding: int = LATIN1, mime: bytes = b"image/png", description: str = "") -> bytes:
    payload = (
        bytes([encoding]) + mime + b"\x00" + bytes([3]) + encode_text(description, encoding) + terminator(encoding) + image
    )
    return id3_frame("APIC", payload, version)


def id3_extended_header(version: int) -> bytes:
    if version == 3:
        return be(4, 4) + be(0, 4)
    return syncsafe(5) + b"\x00"


def id3_tag(frames: list[bytes], version: int, flags: int = 0, padding: int = 0, footer: bool = False) -> bytes:
    body = (id3_extended_header(version) if flags & 0x40 else b"") + b"".join(frames) + b"\x00" * padding
    size = len(body)
    tag = b"ID3" + bytes([version, 0, flags]) + syncsafe(size) + body
    if footer:
        tag += b"3DI" + bytes([version, 0, flags]) + syncsafe(size)
    return tag


def mpeg_frames(count: int = MP3_FRAMES) -> bytes:
    """MPEG-1 Layer III：128 kbps、44100 Hz、立体声、带填充位，每帧 418 字节。

    第三字节 = 码率索引 1001（128 kbps）+ 采样率索引 00（44100 Hz）+ 填充位 1 + 保留位 0，即 0x92。
    """
    header = bytes([0xFF, 0xFB, 0x92, 0x00])
    return (header + b"\x00" * (MP3_FRAME_BYTES - 4)) * count


# ---------- FLAC ----------


def flac_block(block_type: int, payload: bytes, last: bool) -> bytes:
    return bytes([(0x80 if last else 0) | block_type]) + be(len(payload), 3) + payload


def streaminfo(sample_rate: int, channels: int, bits_per_sample: int, total_samples: int) -> bytes:
    packed = (sample_rate << 44) | ((channels - 1) << 41) | ((bits_per_sample - 1) << 36) | total_samples
    return be(4096, 2) + be(4096, 2) + be(0, 3) + be(0, 3) + packed.to_bytes(8, "big") + bytes(16)


def vorbis_comment(comments: list[tuple[str, str]], vendor: bytes = b"muse fixtures") -> bytes:
    parts = [le(len(vendor), 4), vendor, le(len(comments), 4)]
    for key, value in comments:
        entry = f"{key}={value}".encode("utf-8")
        parts += [le(len(entry), 4), entry]
    return b"".join(parts)


def flac_picture(image: bytes, width: int, height: int, depth: int = 24, mime: bytes = b"image/png", description: str = "") -> bytes:
    described = description.encode("utf-8")
    return (
        be(3, 4)
        + be(len(mime), 4)
        + mime
        + be(len(described), 4)
        + described
        + be(width, 4)
        + be(height, 4)
        + be(depth, 4)
        + be(0, 4)
        + be(len(image), 4)
        + image
    )


def flac_file(sample_rate: int, channels: int, bits_per_sample: int, total_samples: int, comments: list[tuple[str, str]], picture: bytes | None) -> bytes:
    width = height = 0
    blocks = [flac_block(0, streaminfo(sample_rate, channels, bits_per_sample, total_samples), picture is None and not comments)]
    if comments:
        blocks.append(flac_block(4, vorbis_comment(comments), picture is None))
    if picture is not None:
        width, height = struct.unpack(">II", picture[16:24])
        blocks.append(flac_block(6, flac_picture(picture, width, height), True))
    return b"fLaC" + b"".join(blocks) + b"\xff\xf8" + bytes(13)


# ---------- MP4 ----------


def box(kind: bytes, *payload: bytes) -> bytes:
    data = b"".join(payload)
    return be(8 + len(data), 4) + kind + data


def fullbox(kind: bytes, *payload: bytes) -> bytes:
    return box(kind, b"\x00\x00\x00\x00", *payload)


def itunes_data(value: bytes | str, kind: int) -> bytes:
    payload = value.encode("utf-8") if isinstance(value, str) else value
    return box(b"data", bytes([0, 0, 0, kind]), be(0, 4), payload)


MATRIX = be(0x00010000, 4) + bytes(12) + be(0x00010000, 4) + bytes(12) + be(0x40000000, 4)


def descriptor(tag: int, body: bytes) -> bytes:
    """MPEG-4 描述符：标签 + 可变长度的长度（本脚本里的长度都小于 128，占 1 字节）。"""
    assert len(body) < 128
    return bytes([tag, len(body)]) + body


def esds_box(bitrate: int, channels: int, sampling_frequency_index: int) -> bytes:
    """AAC-LC 的 ESDS：AudioSpecificConfig 为 00010（AAC-LC）+ 采样率索引 + 声道配置。"""
    audio_specific_config = bytes([(2 << 3) | (sampling_frequency_index >> 1), ((sampling_frequency_index & 1) << 7) | (channels << 3)])
    decoder_specific = descriptor(0x05, audio_specific_config)
    decoder_config = descriptor(
        0x04,
        bytes([0x40, 0x15])
        + be(0, 3)
        + be(bitrate, 4)
        + be(bitrate, 4)
        + decoder_specific,
    )
    es_descriptor = descriptor(0x03, be(1, 2) + b"\x00" + decoder_config + descriptor(0x06, b"\x02"))
    return fullbox(b"esds", es_descriptor)


def mp4_file(timescale: int, duration: int, channels: int, sample_rate: int, items: list[tuple[bytes, bytes]]) -> bytes:
    matrix = MATRIX
    mvhd = fullbox(b"mvhd", bytes(8), be(timescale, 4), be(duration, 4), be(0x00010000, 4), be(0x0100, 2), bytes(10), matrix, bytes(24), be(2, 4))
    tkhd = fullbox(b"tkhd", bytes(8), be(1, 4), bytes(4), be(duration, 4), bytes(8), bytes(8), matrix, be(0, 4), be(0, 4))
    tkhd = box(b"tkhd", b"\x00\x00\x00\x07", tkhd[12:])  # flags = 7（enabled + in movie + in preview）
    mdhd = fullbox(b"mdhd", bytes(8), be(timescale, 4), be(duration, 4), be(0x55C4, 2), be(0, 2))
    hdlr = fullbox(b"hdlr", be(0, 4), b"soun", bytes(12), b"SoundHandler\x00")
    frequency_index = {96000: 0, 88200: 1, 64000: 2, 48000: 3, 44100: 4, 32000: 5}[sample_rate]
    mp4a = box(
        b"mp4a",
        bytes(6),
        be(1, 2),
        bytes(8),
        be(channels, 2),
        be(16, 2),
        bytes(4),
        be(sample_rate << 16, 4),
        esds_box(MP4_BITRATE, channels, frequency_index),
    )
    stsd = fullbox(b"stsd", be(1, 4), mp4a)
    stts = fullbox(b"stts", be(1, 4), be(1, 4), be(duration, 4))
    meta_hdlr = fullbox(b"hdlr", be(0, 4), b"mdir", b"appl", bytes(12), b"mdir\x00")
    ilst = box(b"ilst", *[box(kind, itunes_data(value, kind_id)) for kind, kind_id, value in items])
    moov = box(
        b"moov",
        mvhd,
        box(b"trak", tkhd, box(b"mdia", mdhd, hdlr, box(b"minf", box(b"stbl", stsd, stts)))),
        box(b"udta", fullbox(b"meta", meta_hdlr, ilst)),
    )
    ftyp = box(b"ftyp", b"M4A ", be(0, 4), b"M4A mp42isom")
    mdat = box(b"mdat", bytes(4096))
    return ftyp + moov + mdat


# ---------- 素材清单 ----------


def build_fixtures() -> list[dict]:
    cover = png(3, 2)
    wide_cover = png(5, 4, (0xAA, 0x33, 0x22))
    audio = mpeg_frames()
    common = {"title": "Night Song", "artist": "Muse Fixture", "album": "Fixture Album"}
    fixtures: list[dict] = []

    def add(name: str, data: bytes, tags: dict, container: str, **props) -> None:
        fixtures.append(
            {
                "file": name,
                "format": Path(name).suffix.lstrip("."),
                "expectError": False,
                "tags": tags,
                "properties": {"container": container, **props},
                "picture": None,
                "data": data,
            }
        )

    mp3_props = {"sampleRate": MP3_SAMPLE_RATE, "channels": 2, "bitrate": MP3_BITRATE, "durationMs": MP3_DURATION_MS}
    add(
        "id3v22_basic.mp3",
        id3_tag(
            [
                text_frame("TT2", common["title"], 2),
                text_frame("TP1", common["artist"], 2),
                text_frame("TAL", common["album"], 2),
                text_frame("TYE", "1999", 2),
                text_frame("TRK", "7/14", 2),
            ],
            2,
        )
        + audio,
        {**common, "year": 1999, "trackNumber": 7, "trackTotal": 14},
        "id3v2.2",
        **mp3_props,
    )
    add(
        "id3v23_basic.mp3",
        id3_tag(
            [
                text_frame("TIT2", common["title"], 3),
                text_frame("TPE1", common["artist"], 3),
                text_frame("TALB", common["album"], 3),
                text_frame("TPE2", "Various Fixture Artists", 3),
                text_frame("TCON", "Mandopop", 3),
                text_frame("TYER", "2024", 3),
                text_frame("TRCK", "3/12", 3),
                text_frame("TPOS", "1/2", 3),
            ],
            3,
            padding=100,
        )
        + audio,
        {**common, "albumArtist": "Various Fixture Artists", "genre": "Mandopop", "year": 2024, "trackNumber": 3, "trackTotal": 12, "discNumber": 1, "discTotal": 2},
        "id3v2.3",
        **mp3_props,
    )
    add(
        "id3v23_utf16.mp3",
        id3_tag(
            [
                text_frame("TIT2", "夜曲", 3, UTF16),
                text_frame("TPE1", "测试歌手", 3, UTF16),
                text_frame("TALB", "十一月的作品", 3, UTF16),
            ],
            3,
        )
        + audio,
        {"title": "夜曲", "artist": "测试歌手", "album": "十一月的作品"},
        "id3v2.3",
        **mp3_props,
    )
    add(
        "id3v23_extended_header.mp3",
        id3_tag([text_frame("TIT2", "Extended Header Three", 3)], 3, flags=0x40) + audio,
        {"title": "Extended Header Three"},
        "id3v2.3",
        **mp3_props,
    )
    add(
        "id3v24_cover.mp3",
        id3_tag(
            [
                text_frame("TIT2", "带封面的曲子", 4, UTF8),
                text_frame("TPE1", "封面歌手", 4, UTF8),
                text_frame("TDRC", "2025-03-08", 4),
                apic_frame(wide_cover, 4, UTF8, description="封面"),
            ],
            4,
        )
        + audio,
        {"title": "带封面的曲子", "artist": "封面歌手", "year": 2025},
        "id3v2.4",
        **mp3_props,
    )
    fixtures[-1]["picture"] = {"mimeType": "image/png", "width": 5, "height": 4}
    add(
        "id3v24_utf16be.mp3",
        id3_tag([text_frame("TIT2", "Big Endian Title", 4, UTF16BE), text_frame("TRCK", "9/9", 4, UTF16BE)], 4) + audio,
        {"title": "Big Endian Title", "trackNumber": 9, "trackTotal": 9},
        "id3v2.4",
        **mp3_props,
    )
    add(
        "id3v24_footer.mp3",
        id3_tag([text_frame("TIT2", "Footer Tag", 4), text_frame("TALB", "Footer Album", 4)], 4, flags=0x10, footer=True) + audio,
        {"title": "Footer Tag", "album": "Footer Album"},
        "id3v2.4",
        **mp3_props,
    )
    add(
        "id3v24_extended_header.mp3",
        id3_tag([text_frame("TIT2", "Extended Header Four", 4, UTF8)], 4, flags=0x40) + audio,
        {"title": "Extended Header Four"},
        "id3v2.4",
        **mp3_props,
    )
    add(
        "flac_basic.flac",
        flac_file(
            44100,
            2,
            16,
            44100,
            [
                ("TITLE", common["title"]),
                ("ARTIST", common["artist"]),
                ("ALBUM", common["album"]),
                ("ALBUMARTIST", "Fixture Album Artist"),
                ("GENRE", "Jazz"),
                ("DATE", "2021-06-30"),
                ("TRACKNUMBER", "5"),
                ("TRACKTOTAL", "10"),
                ("DISCNUMBER", "2"),
                ("DISCTOTAL", "3"),
            ],
            cover,
        ),
        {**common, "albumArtist": "Fixture Album Artist", "genre": "Jazz", "year": 2021, "trackNumber": 5, "trackTotal": 10, "discNumber": 2, "discTotal": 3},
        "flac",
        sampleRate=44100,
        channels=2,
        bitrate=None,
        durationMs=1000,
    )
    fixtures[-1]["picture"] = {"mimeType": "image/png", "width": 3, "height": 2}
    add(
        "flac_utf8.flac",
        flac_file(48000, 1, 24, 96000, [("TITLE", "海边的一天"), ("ARTIST", "无损歌手"), ("ALBUM", "高解析"), ("DATE", "2023")], None),
        {"title": "海边的一天", "artist": "无损歌手", "album": "高解析", "year": 2023},
        "flac",
        sampleRate=48000,
        channels=1,
        bitrate=None,
        durationMs=2000,
    )
    add(
        "m4a_basic.m4a",
        mp4_file(
            44100,
            88200,
            2,
            44100,
            [
                (b"\xa9nam", 1, common["title"]),
                (b"\xa9ART", 1, common["artist"]),
                (b"\xa9alb", 1, common["album"]),
                (b"aART", 1, "Fixture Album Artist"),
                (b"\xa9gen", 1, "Electronic"),
                (b"\xa9day", 1, "2022"),
                (b"trkn", 0, be(0, 2) + be(2, 2) + be(8, 2) + be(0, 2)),
                (b"disk", 0, be(0, 2) + be(1, 2) + be(1, 2) + be(0, 2)),
                (b"covr", 13, wide_cover),
            ],
        ),
        {**common, "albumArtist": "Fixture Album Artist", "genre": "Electronic", "year": 2022, "trackNumber": 2, "trackTotal": 8, "discNumber": 1, "discTotal": 1},
        "mp4",
        sampleRate=44100,
        channels=2,
        bitrate=MP4_BITRATE,
        durationMs=2000,
    )
    fixtures[-1]["picture"] = {"mimeType": "image/png", "width": 5, "height": 4}
    add("no_tags.mp3", audio, {}, "mp3", **mp3_props)

    truncated = id3_frame("TIT2", bytes([LATIN1]) + b"Truncated Title", 3)
    fixtures.append(
        {
            "file": "truncated_id3.mp3",
            "format": "mp3",
            "expectError": True,
            "tags": {},
            "properties": {"container": "id3v2.3"},
            "picture": None,
            "data": b"ID3\x03\x00\x00" + syncsafe(400) + truncated[:14],
        }
    )
    fixtures.append({"file": "empty.bin", "format": "bin", "expectError": True, "tags": {}, "properties": {"container": "unknown"}, "picture": None, "data": b""})
    fixtures.append(
        {
            "file": "not_audio.bin",
            "format": "bin",
            "expectError": True,
            "tags": {},
            "properties": {"container": "unknown"},
            "picture": None,
            "data": b"This is a plain text file that is not audio at all.\n" * 4,
        }
    )
    return fixtures


# ---------- 生成与核对 ----------


def expected_document(fixtures: list[dict]) -> dict:
    return {
        "generatedBy": "tool/make_fixtures.py",
        "note": "Dart 解析器单测的黄金样本；durationMs 允许 ±50 毫秒误差；缺失的标签字段表示解析结果应为空。",
        "fixtures": [{k: v for k, v in item.items() if k != "data"} for item in fixtures],
    }


def write_all(fixtures: list[dict]) -> None:
    OUT.mkdir(parents=True, exist_ok=True)
    for item in fixtures:
        (OUT / item["file"]).write_bytes(item["data"])
    (OUT / "expected.json").write_text(json.dumps(expected_document(fixtures), ensure_ascii=False, indent=2) + "\n", encoding="utf-8")


def png_size(data: bytes) -> tuple[int, int]:
    if data[:8] != b"\x89PNG\r\n\x1a\n":
        raise ValueError("not a PNG")
    return struct.unpack(">II", data[16:24])


def verify(fixtures: list[dict]) -> int:
    try:
        import mutagen
    except ImportError:
        print("verify 需要 mutagen：python3 -m pip install --target <dir> mutagen")
        return 2

    failures = 0
    tag_keys = ("title", "artist", "album", "albumArtist", "genre", "year", "trackNumber", "trackTotal", "discNumber", "discTotal")

    def check(label: str, actual: object, expected: object, tolerance: int | None = None) -> None:
        nonlocal failures
        if expected is None:
            return  # 期望值为空表示不断言这一项
        ok = actual == expected if tolerance is None else isinstance(actual, (int, float)) and abs(actual - expected) <= tolerance
        if not ok:
            failures += 1
            print(f"  MISMATCH {label}: mutagen={actual!r} expected={expected!r}")

    def first(tags: dict, *keys: str) -> object | None:
        """取第一个值：ID3 帧取 .text[0]，FLAC / MP4 取列表第一项。"""
        for key in keys:
            value = tags.get(key)
            if value is None:
                continue
            if hasattr(value, "text"):
                return value.text[0] if value.text else None
            if isinstance(value, (list, tuple)) and value and hasattr(value[0], "text"):
                return value[0].text[0] if value[0].text else None
            if isinstance(value, (list, tuple)):
                return value[0] if value else None
            return value
        return None

    def number(value: object, index: int = 0) -> int | None:
        if value is None:
            return None
        if isinstance(value, (list, tuple)) and not isinstance(value, str):
            return int(value[index]) if len(value) > index else None
        parts = str(value).split("/")
        try:
            return int(parts[index])
        except (ValueError, IndexError):
            digits = "".join(ch for ch in parts[index] if ch.isdigit())[:4]
            return int(digits) if digits else None

    for item in fixtures:
        print(f"- {item['file']}")
        try:
            audio = mutagen.File(OUT / item["file"], easy=False)
        except Exception as error:  # noqa: BLE001 - 坏文件允许任何异常
            if item["expectError"]:
                print(f"    rejected as expected ({type(error).__name__})")
                continue
            failures += 1
            print(f"  UNEXPECTED ERROR: {error!r}")
            continue
        if item["expectError"]:
            tags = getattr(audio, "tags", None)
            complete = tags is not None and len(tags) > 0
            # 被截断的帧允许读到其它完整帧，但不应读到被截断的那个标题。
            leaked = bool(complete and "Truncated Title" in str(tags.get("TIT2", "")))
            if (complete and not item["file"].startswith("truncated")) or leaked:
                failures += 1
                print(f"  EXPECTED ERROR but mutagen parsed tags: {tags}")
            else:
                print("    rejected or incomplete as expected")
            continue
        if audio is None:
            failures += 1
            print("  UNEXPECTED: mutagen returned None")
            continue

        tags = audio.tags or {}
        kind = audio.__class__.__name__
        got: dict[str, object] = {}

        if kind == "FLAC":
            got["title"], got["artist"], got["album"] = first(tags, "title"), first(tags, "artist"), first(tags, "album")
            got["albumArtist"], got["genre"] = first(tags, "albumartist"), first(tags, "genre")
            got["year"] = number(first(tags, "date"))
            got["trackNumber"], got["trackTotal"] = number(first(tags, "tracknumber")), number(first(tags, "tracktotal"))
            got["discNumber"], got["discTotal"] = number(first(tags, "discnumber")), number(first(tags, "disctotal"))
            info = audio.info
            props = {"sampleRate": info.sample_rate, "channels": info.channels, "bitrate": None, "durationMs": round(info.length * 1000)}
            picture = audio.pictures[0] if audio.pictures else None
            pic = None if picture is None else {"mimeType": picture.mime, "width": picture.width, "height": picture.height}
        elif kind == "MP4":
            got["title"], got["artist"], got["album"] = first(tags, "\xa9nam"), first(tags, "\xa9ART"), first(tags, "\xa9alb")
            got["albumArtist"], got["genre"] = first(tags, "aART"), first(tags, "\xa9gen")
            got["year"] = number(first(tags, "\xa9day"))
            got["trackNumber"], got["trackTotal"] = number(first(tags, "trkn"), 0), number(first(tags, "trkn"), 1)
            got["discNumber"], got["discTotal"] = number(first(tags, "disk"), 0), number(first(tags, "disk"), 1)
            info = audio.info
            props = {"sampleRate": info.sample_rate, "channels": info.channels, "bitrate": info.bitrate, "durationMs": round(info.length * 1000)}
            covr = tags.get("covr")
            pic = None
            if covr:
                width, height = png_size(bytes(covr[0]))
                pic = {"mimeType": "image/png", "width": width, "height": height}
        else:
            got["title"], got["artist"], got["album"] = first(tags, "TIT2", "TT2"), first(tags, "TPE1", "TP1"), first(tags, "TALB", "TAL")
            got["albumArtist"], got["genre"] = first(tags, "TPE2"), first(tags, "TCON")
            got["year"] = number(first(tags, "TDRC", "TYER", "TYE"))
            got["trackNumber"] = number(first(tags, "TRCK", "TRK"), 0)
            got["trackTotal"] = number(first(tags, "TRCK", "TRK"), 1)
            got["discNumber"] = number(first(tags, "TPOS"), 0)
            got["discTotal"] = number(first(tags, "TPOS"), 1)
            info = audio.info
            props = {"sampleRate": info.sample_rate, "channels": info.channels, "bitrate": info.bitrate, "durationMs": round(info.length * 1000)}
            # mutagen 把封面的键存成 "APIC:描述"，按帧类型前缀找。
            apic = next((value for key, value in tags.items() if key.split(":")[0] == "APIC"), None)
            if isinstance(apic, list):
                apic = apic[0] if apic else None
            pic = None
            if apic is not None:
                width, height = png_size(apic.data)
                pic = {"mimeType": apic.mime, "width": width, "height": height}

        for key in tag_keys:
            check(f"tags.{key}", got.get(key), item["tags"].get(key))
        for key, expected in item["properties"].items():
            if key == "container":
                continue
            check(f"properties.{key}", props.get(key), expected, tolerance=50 if key == "durationMs" else None)
        if item["picture"] is None:
            if pic is not None:
                failures += 1
                print(f"  EXTRA picture: {pic}")
        else:
            for key, expected in item["picture"].items():
                check(f"picture.{key}", (pic or {}).get(key), expected)

    print(f"\n核对 {len(fixtures)} 个素材，{failures} 处不一致。")
    return 1 if failures else 0


def main() -> int:
    fixtures = build_fixtures()
    write_all(fixtures)
    total = sum(len(item["data"]) for item in fixtures)
    print(f"已生成 {len(fixtures)} 个素材，共 {total} 字节 → {OUT.relative_to(ROOT)}")
    if "--verify" in sys.argv[1:]:
        return verify(fixtures)
    return 0


if __name__ == "__main__":
    sys.exit(main())
