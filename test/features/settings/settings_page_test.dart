import 'package:flutter/foundation.dart' show LicenseRegistry;
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart'
    show Brightness, LicensePage, MaterialApp, Scaffold, Scrollable, Size;
import 'package:muse_player/app/theme.dart';
import 'package:muse_player/features/settings/cover_credits.dart';
import 'package:muse_player/features/settings/settings_page.dart';

/// 设置页：关于、演示封面的来源与许可、开源许可入口。
void main() {
  test('封面来源记录能解析出四条，许可与作者齐全', () async {
    final credits = await loadCoverCredits();
    expect(credits, hasLength(4));
    expect(credits.map((credit) => credit.license).toSet(), {
      'CC0 1.0',
      'CC BY-SA 4.0',
      'CC BY-SA 3.0',
      'CC BY 3.0',
    });
    for (final credit in credits) {
      expect(credit.author, isNotEmpty);
      expect(credit.originalTitle, isNotEmpty);
      expect(credit.licenseUrl.scheme, 'https');
      expect(credit.sourceUrl.host, 'commons.wikimedia.org');
      expect(credit.summary, isNotEmpty);
    }
    expect(() => parseCoverCredits('{"not":"a list"}'), throwsFormatException);
    registerCoverLicenses(credits);
    // 封面的许可登记进系统的许可注册表，和开源软件的许可列在一起。
    final entries = await LicenseRegistry.licenses.toList();
    final coverEntries = entries.where(
      (entry) => entry.packages.any((String name) => name.startsWith('演示封面：')),
    );
    expect(coverEntries, hasLength(4));
    expect(
      coverEntries.any(
        (entry) => entry.packages.contains('演示封面：雾谷（Vallee-brouillard）'),
      ),
      isTrue,
    );
  });

  testWidgets('设置页列出四张封面的署名，读不到版本时显示预览版，可点击目标都有名字', (tester) async {
    final handle = tester.ensureSemantics();
    // 手机尺寸的视口；列表底部的入口要滚到可见范围才找得到。
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    // 资源文件的真实读取在模拟时间里完不成：先在真实时间里读一次，再交给页面。
    final credits = (await tester.runAsync(loadCoverCredits))!;
    await tester.pumpWidget(
      MaterialApp(
        theme: museTheme(Brightness.light),
        home: Scaffold(
          body: SettingsPage(
            loadCredits: () async => credits,
            loadVersion: () async => null,
          ),
        ),
      ),
    );
    // 资源读取与版本信息是异步的，推进几帧。
    for (var frame = 0; frame < 12; frame++) {
      await tester.pump(const Duration(milliseconds: 100));
    }

    expect(find.text('设置'), findsOneWidget);
    expect(find.text('Muse'), findsOneWidget);
    // 测试环境里没有平台实现，读不到版本号。
    expect(find.text('预览版'), findsOneWidget);

    expect(find.text('维多利亚港之夜'), findsOneWidget);
    expect(find.text('雾山'), findsOneWidget);
    expect(find.text('里吉山雾海'), findsOneWidget);
    expect(find.text('雾谷'), findsOneWidget);
    expect(
      find.text('Wilfredo Rodríguez (Wilfredor) · CC0 1.0'),
      findsOneWidget,
    );
    expect(find.text('Timothy A. Gonsalves · CC BY-SA 4.0'), findsOneWidget);
    expect(
      find.textContaining('creativecommons.org/licenses/by-sa/4.0/'),
      findsOneWidget,
    );

    final openLicenses = find.text('查看开源许可');
    await tester.scrollUntilVisible(
      openLicenses,
      200,
      scrollable: find.byType(Scrollable).first,
    );
    // 滚动只保证它被构建出来，再把这一行完整挪进视口。
    await tester.ensureVisible(openLicenses);
    for (var frame = 0; frame < 4; frame++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
    expect(openLicenses, findsOneWidget);
    await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));
    await expectLater(tester, meetsGuideline(textContrastGuideline));

    // 打开许可页再返回：演示封面的许可也登记在里面。
    await tester.tap(openLicenses);
    for (var frame = 0; frame < 12; frame++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
    // 许可页是懒加载的长列表，封面条目排在末尾；这里只确认页面打开，登记内容在上面直接读注册表验证。
    expect(find.byType(LicensePage), findsOneWidget);
    handle.dispose();
  }, timeout: const Timeout(Duration(seconds: 90)));
}
