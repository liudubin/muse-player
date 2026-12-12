import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:qr_flutter/qr_flutter.dart';

import '../../data/online/netease/netease_api.dart';
import '../../widgets/glass.dart';
import '../online/netease_providers.dart';
import 'server_providers.dart';

/// 网易云的登录 cookie 在钥匙串里的键名。
const netEaseCookieKey = 'netease.cookie';

/// 登录页的状态。
enum NetEaseLoginState {
  /// 正在拿二维码。
  loading,

  /// 二维码已显示，等用户扫。
  waiting,

  /// 已扫，等手机上确认。
  scanned,

  /// 登录成功。
  done,

  /// 二维码过期，要重新拿。
  expired,
}

/// 网易云扫码登录页。
///
/// 流程：拿 key → 显示二维码 → 每两秒轮询一次 → 成功后把 cookie 存进钥匙串。
/// 页面离开时停轮询；二维码过期了给一个「重新获取」。
class NetEaseLoginPage extends ConsumerStatefulWidget {
  const NetEaseLoginPage({super.key, this.api});

  /// 测试里注入假的接口。
  final NetEaseApi? api;

  @override
  ConsumerState<NetEaseLoginPage> createState() => _NetEaseLoginPageState();
}

class _NetEaseLoginPageState extends ConsumerState<NetEaseLoginPage> {
  NetEaseLoginState _state = NetEaseLoginState.loading;
  String? _qrUrl;
  String? _error;
  Timer? _poll;
  String? _key;

  NetEaseApi get _api => widget.api ?? NetEaseApi();

  @override
  void initState() {
    super.initState();
    unawaited(_start());
  }

  @override
  void dispose() {
    _poll?.cancel();
    super.dispose();
  }

  Future<void> _start() async {
    setState(() {
      _state = NetEaseLoginState.loading;
      _error = null;
    });
    try {
      final key = await _api.qrKey();
      if (!mounted) return;
      setState(() {
        _key = key;
        _qrUrl = NetEaseApi.qrUrl(key).toString();
        _state = NetEaseLoginState.waiting;
      });
      _poll?.cancel();
      _poll = Timer.periodic(
        const Duration(seconds: 2),
        (_) => unawaited(_check()),
      );
      // 立即查一次，别让已经扫了的人等两秒。
      unawaited(_check());
    } on NetEaseException catch (e) {
      if (!mounted) return;
      setState(() {
        _error = e.message;
        _state = NetEaseLoginState.expired;
      });
    }
  }

  Future<void> _check() async {
    final key = _key;
    if (key == null) return;
    try {
      final cookie = await _api.qrCheck(key);
      if (!mounted) return;
      if (cookie == null) return;
      if (cookie.isEmpty) {
        if (_state != NetEaseLoginState.scanned) {
          setState(() => _state = NetEaseLoginState.scanned);
        }
        return;
      }
      // 成功：存 cookie，停轮询。
      _poll?.cancel();
      await ref.read(secretStoreProvider).write(netEaseCookieKey, cookie);
      // 让来源重建，带上新的登录态。
      ref.invalidate(neteaseCookieProvider);
      if (!mounted) return;
      setState(() => _state = NetEaseLoginState.done);
    } on NetEaseException catch (e) {
      if (!mounted) return;
      _poll?.cancel();
      setState(() {
        _error = e.message;
        _state = NetEaseLoginState.expired;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    final scheme = Theme.of(context).colorScheme;
    return Scaffold(
      extendBodyBehindAppBar: true,
      appBar: MuseGlassAppBar(title: const Text('登录网易云音乐')),
      body: Padding(
        padding: EdgeInsets.only(
          top: MediaQuery.paddingOf(context).top + kToolbarHeight,
        ),
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(24),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                _buildQr(scheme),
                const SizedBox(height: 24),
                Text(_headline(), style: textTheme.titleMedium),
                const SizedBox(height: 8),
                Text(
                  _subline(),
                  textAlign: TextAlign.center,
                  style: textTheme.bodyMedium?.copyWith(
                    color: _secondary(context),
                  ),
                ),
                if (_error != null) ...[
                  const SizedBox(height: 16),
                  Text(
                    _error!,
                    textAlign: TextAlign.center,
                    style: textTheme.bodyMedium?.copyWith(color: scheme.error),
                  ),
                ],
                if (_state == NetEaseLoginState.expired) ...[
                  const SizedBox(height: 16),
                  FilledButton(
                    onPressed: () => unawaited(_start()),
                    child: const Text('重新获取二维码'),
                  ),
                ],
                if (_state == NetEaseLoginState.done) ...[
                  const SizedBox(height: 16),
                  FilledButton(
                    onPressed: () => Navigator.of(context).maybePop(),
                    child: const Text('完成'),
                  ),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildQr(ColorScheme scheme) {
    return AnimatedSwitcher(
      duration: const Duration(milliseconds: 220),
      child: switch (_state) {
        NetEaseLoginState.loading => const SizedBox(
          width: 220,
          height: 220,
          child: Center(child: CircularProgressIndicator()),
        ),
        NetEaseLoginState.done => SizedBox(
          width: 220,
          height: 220,
          child: Icon(
            Icons.check_circle_outline_rounded,
            size: 120,
            color: scheme.primary,
          ),
        ),
        _ =>
          _qrUrl == null
              ? const SizedBox(width: 220, height: 220)
              : QrImageView(
                  key: ValueKey(_qrUrl),
                  data: _qrUrl!,
                  size: 220,
                  backgroundColor: Colors.white,
                  padding: const EdgeInsets.all(12),
                ),
      },
    );
  }

  String _headline() => switch (_state) {
    NetEaseLoginState.loading => '正在获取二维码',
    NetEaseLoginState.waiting => '用网易云音乐 App 扫一扫',
    NetEaseLoginState.scanned => '在手机上确认登录',
    NetEaseLoginState.done => '登录成功',
    NetEaseLoginState.expired => '二维码已过期',
  };

  String _subline() => switch (_state) {
    NetEaseLoginState.loading => '稍等一下',
    NetEaseLoginState.waiting => '打开 App，点左上角的扫一扫，对准这个二维码',
    NetEaseLoginState.scanned => '确认后这里会自动变成登录成功',
    NetEaseLoginState.done => '现在可以搜索和播放网易云音乐了',
    NetEaseLoginState.expired => '二维码几分钟不用就会失效，重新拿一个就好',
  };
}

Color _secondary(BuildContext context) {
  return Theme.of(context).brightness == Brightness.dark
      ? const Color(0xFFA89F91)
      : const Color(0xFF6B6257);
}
