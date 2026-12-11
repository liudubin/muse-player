import 'dart:convert';

import 'package:flutter/foundation.dart'
    show LicenseEntryWithLineBreaks, LicenseRegistry;
import 'package:flutter/services.dart' show rootBundle;
import 'package:material_ui/material_ui.dart';

/// 一张演示封面的来源与许可。数据在 assets/demo/credits.json。
class CoverCredit {
  const CoverCredit({
    required this.file,
    required this.title,
    required this.originalTitle,
    required this.author,
    required this.license,
    required this.licenseUrl,
    required this.summary,
    required this.sourceUrl,
  });

  final String file;

  /// 中文标题，只在应用里用来指代这张图。
  final String title;

  /// 原作品名，署名时要用。
  final String originalTitle;
  final String author;

  /// 许可的标准名称，保留原文。
  final String license;
  final Uri licenseUrl;

  /// 一句平实的说明，讲清这份许可允许什么、要求什么。
  final String summary;
  final Uri sourceUrl;

  static CoverCredit fromJson(Map<String, Object?> json) {
    return CoverCredit(
      file: json['file']! as String,
      title: json['title']! as String,
      originalTitle: json['originalTitle']! as String,
      author: json['author']! as String,
      license: json['license']! as String,
      licenseUrl: Uri.parse(json['licenseUrl']! as String),
      summary: json['summary']! as String,
      sourceUrl: Uri.parse(json['sourceUrl']! as String),
    );
  }
}

List<CoverCredit> parseCoverCredits(String json) {
  final decoded = jsonDecode(json);
  if (decoded is! List<Object?>) {
    throw const FormatException('封面来源记录应该是一个数组');
  }
  return [
    for (final item in decoded)
      CoverCredit.fromJson(item! as Map<String, Object?>),
  ];
}

Future<List<CoverCredit>> loadCoverCredits() async {
  final raw = await rootBundle.loadString('assets/demo/credits.json');
  return parseCoverCredits(raw);
}

bool _coverLicensesRegistered = false;

/// 把演示封面的许可登记进系统的许可页，和开源软件的许可列在一起。
/// 许可要求写全作品名、作者、许可与来源链接，所以这里用原作品名。
void registerCoverLicenses(List<CoverCredit> credits) {
  if (_coverLicensesRegistered) {
    return;
  }
  _coverLicensesRegistered = true;
  LicenseRegistry.addLicense(() async* {
    for (final credit in credits) {
      yield LicenseEntryWithLineBreaks(
        ['演示封面：${credit.title}（${credit.originalTitle}）'],
        '作者：${credit.author}\n'
        '许可：${credit.license}（${credit.summary}）\n'
        '许可全文：${credit.licenseUrl}\n'
        '来源：${credit.sourceUrl}\n'
        '改动：只做了缩放，没有裁剪或调色。',
      );
    }
  });
}
