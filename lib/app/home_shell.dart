import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../audio/player_controller.dart';
import '../features/library/library_page.dart';
import '../features/online/online_search_page.dart';
import '../features/player/mini_player.dart';
import '../features/player/now_playing_page.dart';
import '../features/playlists/playlists_page.dart';
import '../features/radio/radio_page.dart';
import '../features/server/server_page.dart';
import '../features/settings/appearance_page.dart';
import '../features/settings/eq_page.dart';
import '../features/settings/netease_login_page.dart';
import '../features/settings/qq_login_page.dart';
import '../features/settings/server_form_page.dart';
import '../features/settings/settings_page.dart';
import '../widgets/glass.dart';
import 'providers.dart';

/// 资料库、电台、歌单、设置四个页签共用一个外壳，底部导航上面挂着迷你播放条。
class HomeShell extends StatelessWidget {
  const HomeShell({super.key, required this.navigationShell});

  final StatefulNavigationShell navigationShell;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      // 内容延伸到底部玻璃后面：导航胶囊与迷你条是液态玻璃，列表从其下方滚过。
      extendBody: true,
      body: navigationShell,
      bottomNavigationBar: Padding(
        padding: const EdgeInsets.fromLTRB(12, 4, 12, 10),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const _MiniPlayerHost(),
            const SizedBox(height: 8),
            MuseGlass(
              borderRadius: BorderRadius.circular(24),
              child: NavigationBar(
                backgroundColor: Colors.transparent,
                selectedIndex: navigationShell.currentIndex,
                onDestinationSelected: (index) => navigationShell.goBranch(
                  index,
                  // 再点一次当前页签回到这一页的起点。
                  initialLocation: index == navigationShell.currentIndex,
                ),
                destinations: const [
                  NavigationDestination(
                    icon: Icon(Icons.library_music_outlined),
                    selectedIcon: Icon(Icons.library_music),
                    label: '资料库',
                  ),
                  NavigationDestination(
                    icon: Icon(Icons.radio_outlined),
                    selectedIcon: Icon(Icons.radio),
                    label: '电台',
                  ),
                  NavigationDestination(
                    icon: Icon(Icons.queue_music_outlined),
                    selectedIcon: Icon(Icons.queue_music),
                    label: '歌单',
                  ),
                  NavigationDestination(
                    icon: Icon(Icons.settings_outlined),
                    selectedIcon: Icon(Icons.settings),
                    label: '设置',
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _MiniPlayerHost extends ConsumerWidget {
  const _MiniPlayerHost();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final snapshot =
        ref.watch(playerSnapshotProvider).value ?? PlayerSnapshot.empty;
    return MiniPlayer(
      controller: ref.read(depsProvider).player,
      snapshot: snapshot,
      onOpen: () => context.push('/now-playing'),
    );
  }
}

/// 全屏播放页：订阅播放状态。
class NowPlayingHost extends ConsumerWidget {
  const NowPlayingHost({super.key, this.initialShowLyrics = false});

  final bool initialShowLyrics;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final snapshot =
        ref.watch(playerSnapshotProvider).value ?? PlayerSnapshot.empty;
    return NowPlayingPage(
      controller: ref.read(depsProvider).player,
      snapshot: snapshot,
      lyricsResolver: ref.read(lyricsResolverProvider),
      initialShowLyrics: initialShowLyrics,
    );
  }
}

/// 根导航的钥匙：全屏页和「添加服务器」要盖在页签外壳上面。
final _rootNavigatorKey = GlobalKey<NavigatorState>();

/// 路由：三页签外壳，加上一层全屏播放页。
GoRouter buildRouter() {
  return GoRouter(
    navigatorKey: _rootNavigatorKey,
    initialLocation: '/',
    routes: [
      StatefulShellRoute.indexedStack(
        builder: (context, state, navigationShell) =>
            HomeShell(navigationShell: navigationShell),
        branches: [
          StatefulShellBranch(
            routes: [
              GoRoute(
                path: '/',
                builder: (context, state) => const LibraryPage(),
                routes: [
                  // 一台服务器：首页、专辑、歌单、艺人。都在资料库这个页签里。
                  GoRoute(
                    path: 'server/:serverId',
                    builder: (context, state) =>
                        ServerPage(serverId: state.pathParameters['serverId']!),
                    routes: [
                      GoRoute(
                        path: 'album/:albumId',
                        builder: (context, state) => RemoteCollectionPage(
                          serverId: state.pathParameters['serverId']!,
                          collectionId: Uri.decodeComponent(
                            state.pathParameters['albumId']!,
                          ),
                          kind: 'album',
                        ),
                      ),
                      GoRoute(
                        path: 'playlist/:playlistId',
                        builder: (context, state) => RemoteCollectionPage(
                          serverId: state.pathParameters['serverId']!,
                          collectionId: Uri.decodeComponent(
                            state.pathParameters['playlistId']!,
                          ),
                          kind: 'playlist',
                        ),
                      ),
                      GoRoute(
                        path: 'artist/:artistId',
                        builder: (context, state) => ArtistPage(
                          serverId: state.pathParameters['serverId']!,
                          artistId: Uri.decodeComponent(
                            state.pathParameters['artistId']!,
                          ),
                          name: state.uri.queryParameters['name'] ?? '艺人',
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ],
          ),
          StatefulShellBranch(
            routes: [
              GoRoute(
                path: '/radio',
                builder: (context, state) => const RadioPage(),
              ),
            ],
          ),
          StatefulShellBranch(
            routes: [
              GoRoute(
                path: '/playlists',
                builder: (context, state) => const PlaylistsPage(),
              ),
            ],
          ),
          StatefulShellBranch(
            routes: [
              GoRoute(
                path: '/settings',
                builder: (context, state) => const SettingsPage(),
                routes: [
                  GoRoute(
                    path: 'netease/search',
                    builder: (context, state) =>
                        const OnlineSearchPage(platform: 'netease'),
                  ),
                  GoRoute(
                    path: 'qq/search',
                    builder: (context, state) =>
                        const OnlineSearchPage(platform: 'qq'),
                  ),
                  GoRoute(
                    path: 'kugou/search',
                    builder: (context, state) =>
                        const OnlineSearchPage(platform: 'kugou'),
                  ),
                  GoRoute(
                    path: 'qq/login',
                    builder: (context, state) => const QqLoginPage(),
                  ),
                  GoRoute(
                    path: 'eq',
                    builder: (context, state) => const EqPage(),
                  ),
                  GoRoute(
                    path: 'appearance',
                    builder: (context, state) => const AppearancePage(),
                  ),
                  GoRoute(
                    path: 'netease/login',
                    builder: (context, state) => const NetEaseLoginPage(),
                  ),
                  GoRoute(
                    path: 'servers/new',
                    // 「添加服务器」是新的一页，不在页签外壳里。
                    parentNavigatorKey: _rootNavigatorKey,
                    builder: (context, state) => const ServerFormPage(),
                  ),
                  GoRoute(
                    path: 'servers/:serverId',
                    parentNavigatorKey: _rootNavigatorKey,
                    builder: (context, state) => ServerFormPage(
                      serverId: state.pathParameters['serverId'],
                    ),
                  ),
                ],
              ),
            ],
          ),
        ],
      ),
      GoRoute(
        path: '/now-playing',
        pageBuilder: (context, state) => nowPlayingPage(
          context,
          state,
          // ?face=lyrics 打开就停在歌词面；演示截图用。
          initialShowLyrics: state.uri.queryParameters['face'] == 'lyrics',
        ),
      ),
    ],
  );
}

/// 正在播放页的入口：从下往上推开，封面在两页之间原地放大。减弱动效时不做转场。
Page<void> nowPlayingPage(
  BuildContext context,
  GoRouterState state, {
  bool initialShowLyrics = false,
}) {
  final reduceMotion = MediaQuery.disableAnimationsOf(context);
  const duration = Duration(milliseconds: 380);
  return CustomTransitionPage<void>(
    key: state.pageKey,
    transitionDuration: reduceMotion ? Duration.zero : duration,
    reverseTransitionDuration: reduceMotion ? Duration.zero : duration,
    transitionsBuilder: (context, animation, secondaryAnimation, child) {
      final curved = CurvedAnimation(
        parent: animation,
        curve: const Cubic(0.2, 0.8, 0.2, 1),
      );
      return FadeTransition(
        opacity: CurvedAnimation(
          parent: animation,
          curve: const Interval(0, 0.6),
        ),
        child: SlideTransition(
          position: Tween<Offset>(
            begin: const Offset(0, 0.08),
            end: Offset.zero,
          ).animate(curved),
          child: child,
        ),
      );
    },
    child: NowPlayingHost(initialShowLyrics: initialShowLyrics),
  );
}
