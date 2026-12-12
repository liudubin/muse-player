import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../audio/player_controller.dart';
import '../features/library/library_page.dart';
import '../features/player/mini_player.dart';
import '../features/player/now_playing_page.dart';
import '../features/radio/radio_page.dart';
import '../features/server/server_page.dart';
import '../features/settings/server_form_page.dart';
import '../features/settings/settings_page.dart';
import 'providers.dart';

/// 资料库、电台、歌单、设置四个页签共用一个外壳，底部导航上面挂着迷你播放条。
class HomeShell extends StatelessWidget {
  const HomeShell({super.key, required this.navigationShell});

  final StatefulNavigationShell navigationShell;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: Column(
        children: [
          Expanded(child: navigationShell),
          const _MiniPlayerHost(),
        ],
      ),
      bottomNavigationBar: NavigationBar(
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
  const NowPlayingHost({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final snapshot =
        ref.watch(playerSnapshotProvider).value ?? PlayerSnapshot.empty;
    return NowPlayingPage(
      controller: ref.read(depsProvider).player,
      snapshot: snapshot,
    );
  }
}

/// 还没做的页面先如实说明，不放空的占位卡片。
class PlaceholderPage extends StatelessWidget {
  const PlaceholderPage({super.key, required this.title, required this.body});

  final String title;
  final String body;

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    return Scaffold(
      appBar: AppBar(title: Text(title)),
      body: Center(
        child: Padding(
          padding: const EdgeInsets.all(32),
          child: Text(
            body,
            textAlign: TextAlign.center,
            style: textTheme.bodyLarge?.copyWith(height: 1.7),
          ),
        ),
      ),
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
                          collectionId: state.uri.decodeComponent(
                            state.pathParameters['albumId']!,
                          ),
                          kind: 'album',
                        ),
                      ),
                      GoRoute(
                        path: 'playlist/:playlistId',
                        builder: (context, state) => RemoteCollectionPage(
                          serverId: state.pathParameters['serverId']!,
                          collectionId: state.uri.decodeComponent(
                            state.pathParameters['playlistId']!,
                          ),
                          kind: 'playlist',
                        ),
                      ),
                      GoRoute(
                        path: 'artist/:artistId',
                        builder: (context, state) => ArtistPage(
                          serverId: state.pathParameters['serverId']!,
                          artistId: state.uri.decodeComponent(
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
                builder: (context, state) => const PlaceholderPage(
                  title: '歌单',
                  body: '歌单还没做好。目前可以把歌加入播放队列，队列会在下次启动时恢复。',
                ),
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
        pageBuilder: (context, state) => nowPlayingPage(context, state),
      ),
    ],
  );
}

/// 正在播放页的入口：从下往上推开，封面在两页之间原地放大。减弱动效时不做转场。
Page<void> nowPlayingPage(BuildContext context, GoRouterState state) {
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
    child: const NowPlayingHost(),
  );
}
