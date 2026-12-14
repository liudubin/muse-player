import 'dart:async';
import 'dart:io';

import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../audio/eq_models.dart';
import '../audio/media_session.dart';
import '../audio/playable_resolver.dart';
import '../audio/queue_sync.dart';
import '../audio/sleep_timer.dart';
import '../audio/switchable_backend.dart';
import '../data/db/database.dart' show ServerRow;
import '../data/downloads/download_manager.dart';
import '../data/lyrics/lyrics_resolver.dart';
import '../data/providers/server_connector.dart';
import '../data/settings/secret_store.dart';
import '../domain/music_source.dart';
import '../domain/server.dart';
import '../features/online/netease_providers.dart';
import '../features/server/server_providers.dart' show serverConfigProvider;
import '../features/settings/lastfm_providers.dart';
import '../features/settings/server_providers.dart';
import 'app_dependencies.dart';
import 'appearance.dart';
import 'demo.dart';
import 'home_shell.dart';
import 'providers.dart';
import 'theme.dart';

/// 应用根组件：注入依赖、装上路由；带演示计划时，第一帧之后把应用带到指定画面。
class MuseApp extends StatefulWidget {
  const MuseApp({super.key, required this.deps, this.demo});

  final AppDependencies deps;

  /// 只在以 `--muse-demo` 启动时有值。
  final DemoPlan? demo;

  @override
  State<MuseApp> createState() => _MuseAppState();
}

class _MuseAppState extends State<MuseApp> {
  late final GoRouter _router = buildRouter();

  /// 演示模式下的电台目录：固定内容，不联网，截图可复现。

  /// 演示模式下的秘密只放在内存里，连接服务器的那套流程和界面共用它。
  MemorySecretStore? _demoSecrets;

  @override
  void initState() {
    super.initState();
    // 第一帧后再挂「一首播完」的监听：要读 ProviderScope 里的睡眠定时和 Last.fm，
    // 而 ProviderScope 在 build 里、 initState 时还没有。
    WidgetsBinding.instance.addPostFrameCallback((_) => _wireTrackFinished());
    WidgetsBinding.instance.addPostFrameCallback((_) => _applyAudioSettings());
    final demo = widget.demo;
    if (demo != null) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        unawaited(runDemoPlan(demo, widget.deps, _router));
      });
    }
  }

  /// 启动时把存盘的 EQ 和响度喂给引擎——不然每次打开都是 flat，要进 EQ 页点一下才生效。
  void _applyAudioSettings() {
    final backend = widget.deps.player.backend;
    if (backend is! SwitchableBackend) return;
    final context = _router.routerDelegate.navigatorKey.currentContext;
    if (context == null || !context.mounted) return;
    final container = ProviderScope.containerOf(context, listen: false);
    // 读一次盘就够：EQ 页改了会直接调 backend，不用这里跟着。
    unawaited(
      container.read(appearanceProvider.future).then((settings) {
        if (!mounted) return;
        backend.setEq(_eqFromString(settings.eq));
        backend.setLoudness(settings.loudness);
        // 频谱条是全屏页的一部分，默认开——它让引擎 B 在播本地文件时跑 FFT。
        // 以前 spectrumOn 默认 false 且没有入口，频谱条从来没动过。
        backend.setSpectrum(true);
      }),
    );
  }

  static EqPreset _eqFromString(String? raw) {
    if (raw == null || raw.isEmpty) return EqPreset.flat;
    final colon = raw.indexOf(':');
    final id = colon < 0 ? raw : raw.substring(0, colon);
    var preset = EqPreset.byId(id) ?? EqPreset.flat;
    if (colon < 0) return preset;
    final gains = raw.substring(colon + 1).split(',');
    for (var i = 0; i < gains.length && i < preset.bands.length; i++) {
      preset = preset.withGain(i, double.tryParse(gains[i]) ?? 0);
    }
    return preset;
  }

  void _wireTrackFinished() {
    final context = _router.routerDelegate.navigatorKey.currentContext;
    if (context == null || !context.mounted) return;
    final container = ProviderScope.containerOf(context, listen: false);
    widget.deps.player.onTrackFinished = (track, listened, total) {
      // 睡眠定时：「本曲结束」就是靠这个触发的。
      container.read(sleepTimerProvider).onTrackCompleted();
      // Last.fm：听够一半（或四分钟）才记；没登录时 Scrobbler 是 null。
      container
          .read(scrobblerProvider.future)
          .then(
            (scrobbler) => scrobbler?.onTrackFinished(track, listened, total),
          );
    };
  }

  @override
  Widget build(BuildContext context) {
    return ProviderScope(
      overrides: [
        depsProvider.overrideWithValue(widget.deps),
        // 演示模式不碰系统钥匙串；服务器是固定内容的假服务器，不联网。
        if (widget.demo != null)
          secretStoreProvider.overrideWithValue(
            _demoSecrets ??= MemorySecretStore(),
          ),
        if (widget.demo != null)
          serverConnectorProvider.overrideWithValue(
            ServerConnector(
              db: widget.deps.db,
              secrets: _demoSecrets!,
              clientFactory: DemoLibraryServer.new,
            ),
          ),
        // 演示曲目没有真实文件，歌词由这张表给：按标题对上「夜车窗外」。
        if (widget.demo != null)
          lyricsResolverProvider.overrideWithValue(
            // 曲目经过数据库往返后标识会变，按标题对。
            const LyricsResolver(overridesByTitle: {'夜车窗外': kDemoLyrics}),
          ),
      ],
      // 播放器与锁屏在状态管理建好之后才会知道该向哪台服务器要地址；演示模式不做队列同步。
      child: _ResolverInstaller(
        router: _router,
        sync: widget.demo == null,
        child: Consumer(
          builder: (context, ref, _) {
            final appearance = ref.watch(appearanceProvider).value;
            return MaterialApp.router(
              title: 'Muse',
              debugShowCheckedModeBanner: false,
              locale: const Locale('zh', 'CN'),
              supportedLocales: const [Locale('zh', 'CN'), Locale('en')],
              localizationsDelegates: const [
                GlobalMaterialLocalizations.delegate,
                GlobalCupertinoLocalizations.delegate,
              ],
              theme: museTheme(
                Brightness.light,
                palette: appearance?.lightPalette,
                fontFamily: appearance?.fontFamily,
              ),
              darkTheme: museTheme(
                Brightness.dark,
                palette: appearance?.darkPalette,
                fontFamily: appearance?.fontFamily,
              ),
              themeMode: appearance?.themeMode ?? ThemeMode.system,
              routerConfig: _router,
            );
          },
        ),
      ),
    );
  }
}

/// 不画任何东西：建好之后给播放器装上「会问服务器的」地址解析器。
class _ResolverInstaller extends ConsumerStatefulWidget {
  const _ResolverInstaller({
    required this.child,
    required this.router,
    required this.sync,
  });

  final Widget child;
  final GoRouter router;

  /// 是否启动队列同步（进后台存、回前台问）。演示模式关着。
  final bool sync;

  @override
  ConsumerState<_ResolverInstaller> createState() => _ResolverInstallerState();
}

class _ResolverInstallerState extends ConsumerState<_ResolverInstaller> {
  QueueSync? _queueSync;
  AppLifecycleListener? _lifecycle;

  Future<MusicSource> _sourceFor(String sourceId) =>
      ref.read(serverSourcesProvider.notifier).source(sourceId);

  @override
  void initState() {
    super.initState();
    Future<void>.microtask(_wire);
  }

  /// 状态管理建好之后才做的事：给播放器装上会问服务器的地址解析器，给锁屏装上封面定位，
  /// 启动队列同步（进后台立刻存，回到前台先问再接着听）。
  Future<void> _wire() async {
    if (!mounted) {
      return;
    }
    final deps = ref.read(depsProvider);
    final manager = DownloadManager(
      db: deps.db,
      root: Directory('${deps.documentsDirectory}/Downloads'),
      sourceFor: _sourceFor,
    );
    deps.player.resolver = SourcePlayableResolver(
      sourceFor: _sourceFor,
      onlineFor: (platform) => onlineSourceFor(ref, platform),
      downloads: manager,
    );
    deps.handler.cover = (track) =>
        remoteCover(ref.read(serverSourcesProvider), track);
    if (!widget.sync) {
      return;
    }
    final sync = QueueSync(
      player: deps.player,
      sourceFor: _sourceFor,
      ask: _ask,
    );
    _queueSync = sync..attach();
    _lifecycle = AppLifecycleListener(
      onPause: () => unawaited(sync.flush()),
      onResume: () => unawaited(_restore(sync)),
    );
    await _restore(sync);
  }

  Future<void> _restore(QueueSync sync) async {
    final List<ServerRow> rows;
    try {
      final db = ref.read(depsProvider).db;
      rows = await db.select(db.servers).get();
    } on Exception {
      // 应用正在关闭、数据库已经关了：不问了。
      return;
    }
    if (!mounted) {
      return;
    }
    await sync.restore(rows.map((row) => row.id));
  }

  /// 问用户要不要接着别的设备听。按钮写动作，不写「是/否」。
  Future<bool> _ask(QueueOffer offer) async {
    ServerConfig? server;
    try {
      server = await ref.read(serverConfigProvider(offer.serverId).future);
    } on Exception {
      server = null;
    }
    if (!mounted) {
      return false;
    }
    final context = widget.router.routerDelegate.navigatorKey.currentContext;
    if (context == null || !context.mounted) {
      return false;
    }
    final who = offer.username == null ? '' : '（${offer.username}）';
    final answer = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('在其它设备继续？'),
        content: Text(
          '「${server?.name ?? '服务器'}」上正在播放「${offer.title}」$who。要在这里接着听吗？',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: const Text('不了'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(context).pop(true),
            child: const Text('接着听'),
          ),
        ],
      ),
    );
    return answer ?? false;
  }

  @override
  void dispose() {
    _lifecycle?.dispose();
    _queueSync?.detach();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    // 来源加载好之后，把当前这首的封面重新发给系统，锁屏上的封面才会更新。
    ref.listen(serverSourcesProvider, (previous, next) {
      final deps = ref.read(depsProvider);
      deps.handler.cover = deps.handler.coverLocator;
    });
    return widget.child;
  }
}
