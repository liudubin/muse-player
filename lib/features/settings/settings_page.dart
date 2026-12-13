import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:muse_player/domain/server.dart';
import 'package:package_info_plus/package_info_plus.dart';

import '../../app/appearance.dart';
import '../../widgets/apple_group.dart';
import '../../widgets/apple_large_title.dart';
import 'cover_credits.dart';
import 'server_providers.dart';

/// 设置。现在只有关于、演示封面的来源与许可以及开源许可入口；
/// 音质、均衡器、同步这些设置项随后续版本加入，没有的就不放空占位。
class SettingsPage extends ConsumerStatefulWidget {
  const SettingsPage({super.key, this.loadCredits, this.loadVersion});

  /// 读取封面来源记录；默认从随包资源里读。测试里注入，免得依赖真实文件读取。
  final Future<List<CoverCredit>> Function()? loadCredits;

  /// 返回显示用的版本说明，读不到时返回 null；默认读安装包里的版本信息。
  final Future<String?> Function()? loadVersion;

  @override
  ConsumerState<SettingsPage> createState() => _SettingsPageState();
}

class _SettingsPageState extends ConsumerState<SettingsPage> {
  late final Future<(String?, List<CoverCredit>)> _loaded = _load();

  Future<(String?, List<CoverCredit>)> _load() async {
    String? version;
    try {
      version = await (widget.loadVersion ?? _readVersion)();
    } on Exception {
      // 读不到版本信息时显示预览版，而不是留空。
      version = null;
    }
    var credits = const <CoverCredit>[];
    try {
      credits = await (widget.loadCredits ?? loadCoverCredits)();
    } on Exception {
      credits = const [];
    }
    registerCoverLicenses(credits);
    return (version, credits);
  }

  @override
  Widget build(BuildContext context) {
    final servers = ref.watch(serversProvider).value ?? const <ServerConfig>[];
    final palette = Theme.of(context).brightness == Brightness.dark
        ? MusePalette.dark
        : MusePalette.light;
    return Scaffold(
      backgroundColor: palette.groupedBackground,
      body: FutureBuilder<(String?, List<CoverCredit>)>(
          future: _loaded,
          builder: (context, snapshot) {
            final version = snapshot.data?.$1;
            final credits = snapshot.data?.$2 ?? const <CoverCredit>[];
            return CustomScrollView(
              slivers: [
                const AppleLargeTitle('设置'),
                SliverPadding(
                  padding: const EdgeInsets.only(bottom: 32),
                  sliver: SliverList(
                    delegate: SliverChildListDelegate([
                const AppleGroupTitle('关于'),
                AppleGroup(
                  children: [
                    ListTile(
                      leading: const _AppMark(),
                      title: const Text('Muse'),
                      subtitle: Text(version == null ? '预览版' : '版本 $version'),
                    ),
                    ListTile(
                      leading: const Icon(Icons.palette_outlined),
                      title: const Text('背景与字体'),
                      trailing: const Icon(Icons.chevron_right),
                      onTap: () => context.push('/settings/appearance'),
                    ),
                  ],
                ),
                const AppleGroupTitle('服务器'),
                AppleGroup(
                  footer: servers.isEmpty
                      ? '还没有添加服务器。添加 Navidrome、Jellyfin 这类自托管的音乐服务器，就能浏览和播放上面的歌。'
                      : null,
                  children: [
                    for (final server in servers)
                      ListTile(
                        leading: Icon(
                          Icons.dns_outlined,
                          semanticLabel: ServerConfig.kindLabel(server.kind),
                        ),
                        ListTile(
                          leading: const Icon(Icons.palette_outlined),
                          title: const Text('背景与字体'),
                          trailing: const Icon(Icons.chevron_right),
                          onTap: () => context.push('/settings/appearance'),
                        ),
                      ],
                    ),
                    const AppleGroupTitle('服务器'),
                    AppleGroup(
                      footer: servers.isEmpty
                          ? '还没有添加服务器。添加 Navidrome、Jellyfin 这类自托管的音乐服务器，就能浏览和播放上面的歌。'
                          : null,
                      children: [
                        for (final server in servers)
                          ListTile(
                            leading: Icon(
                              Icons.dns_outlined,
                              semanticLabel: ServerConfig.kindLabel(
                                server.kind,
                              ),
                            ),
                            title: Text(server.name),
                            subtitle: Text(server.subtitle),
                            trailing: const Icon(Icons.chevron_right),
                            onTap: () =>
                                context.push('/settings/servers/${server.id}'),
                          ),
                        const ListTile(
                          leading: Icon(Icons.add),
                          title: Text('添加服务器'),
                        ),
                        ListTile(
                          leading: const Icon(Icons.tune_rounded),
                          title: const Text('均衡器与响度'),
                          trailing: const Icon(Icons.chevron_right),
                          onTap: () => context.push('/settings/eq'),
                        ),
                      ],
                    ),
                    const AppleGroupTitle('在线平台'),
                    AppleGroup(
                      children: [
                        ListTile(
                          leading: const Icon(Icons.cloud_outlined),
                          title: const Text('网易云音乐'),
                          subtitle: const Text('搜索和播放；没登录的话很多歌播不了'),
                          trailing: const Icon(Icons.chevron_right),
                          onTap: () => context.push('/settings/netease/search'),
                        ),
                        ListTile(
                          leading: const Icon(Icons.music_note_outlined),
                          title: const Text('QQ 音乐'),
                          subtitle: const Text('搜索和播放；要填登录 cookie'),
                          trailing: const Icon(Icons.chevron_right),
                          onTap: () => context.push('/settings/qq/search'),
                        ),
                        ListTile(
                          leading: const Icon(Icons.graphic_eq_outlined),
                          title: const Text('酷狗'),
                          subtitle: const Text('搜索和播放；不用登录，音质低一档'),
                          trailing: const Icon(Icons.chevron_right),
                          onTap: () => context.push('/settings/kugou/search'),
                        ),
                      ],
                    ),
                    const AppleGroupTitle('演示封面的来源'),
                    const Padding(
                      padding: EdgeInsets.fromLTRB(20, 0, 16, 6),
                      child: Text('演示模式里的封面来自 Wikimedia Commons，按各自的许可使用。'),
                    ),
                    AppleGroup(
                      children: [
                        for (final credit in credits)
                          _CreditTile(credit: credit),
                        ListTile(
                          title: const Text('查看开源许可'),
                          subtitle: const Text('应用所用开源软件与演示封面的许可'),
                          trailing: const Icon(Icons.chevron_right),
                          onTap: () => showLicensePage(
                            context: context,
                            applicationName: 'Muse',
                            applicationVersion: version ?? '预览版',
                          ),
                        ),
                      ],
                    ),
                  ]),
                ),
              ),
            ],
          );
        },
      ),
    );
  }
}

Future<String?> _readVersion() async {
  final info = await PackageInfo.fromPlatform();
  return '${info.version}（${info.buildNumber}）';
}

/// 应用标记：图标还没设计，先放一个音符。
class _AppMark extends StatelessWidget {
  const _AppMark();

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Semantics(
      label: 'Muse 图标',
      image: true,
      child: Container(
        width: 40,
        height: 40,
        decoration: BoxDecoration(
          color: scheme.primary,
          borderRadius: BorderRadius.circular(10),
        ),
        child: Icon(Icons.music_note_rounded, color: scheme.onPrimary),
      ),
    );
  }
}

/// 一张封面的署名：标题、作者与许可、一句平实的许可说明、许可链接。
class _CreditTile extends StatelessWidget {
  const _CreditTile({required this.credit});

  final CoverCredit credit;

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    return ListTile(
      title: Text(credit.title),
      subtitle: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const SizedBox(height: 2),
          Text('${credit.author} · ${credit.license}'),
          Text(credit.summary),
          const SizedBox(height: 2),
          // 链接写成许可的地址本身，读屏和长按复制都拿得到完整信息。
          SelectableText(
            credit.licenseUrl.toString(),
            style: textTheme.bodySmall,
          ),
        ],
      ),
    );
  }
}
