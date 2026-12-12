import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../domain/library_models.dart';
import '../../widgets/glass.dart';
import '../online/netease_providers.dart';
import 'server_providers.dart';

/// QQ 音乐登录页：手动填 cookie。
///
/// QQ 没有像网易云那样干净的扫码接口，先让用户从浏览器里拿 cookie 贴进来：
/// 在 y.qq.com 登录后，开发者工具里找 `uin` 与 `qqmusic_key` 两项。
/// 填完验证一次（搜一首歌能拿到地址就算成功），存进钥匙串。
class QqLoginPage extends ConsumerStatefulWidget {
  const QqLoginPage({super.key, this.verify});

  /// 测试里注入假的验证函数；返回 null 表示通过，否则是错误原因。
  final Future<String?> Function(String cookie)? verify;

  @override
  ConsumerState<QqLoginPage> createState() => _QqLoginPageState();
}

class _QqLoginPageState extends ConsumerState<QqLoginPage> {
  final _formKey = GlobalKey<FormState>();
  final _uin = TextEditingController();
  final _key = TextEditingController();
  String? _error;
  bool _saving = false;

  @override
  void dispose() {
    _uin.dispose();
    _key.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    if (!_formKey.currentState!.validate()) return;
    setState(() {
      _saving = true;
      _error = null;
    });
    final cookie = 'uin=${_uin.text.trim()}; qqmusic_key=${_key.text.trim()}';
    final failure = await (widget.verify ?? _defaultVerify)(cookie);
    if (!mounted) return;
    if (failure != null) {
      setState(() {
        _saving = false;
        _error = failure;
      });
      return;
    }
    await ref.read(secretStoreProvider).write(qqCookieKey, cookie);
    ref.invalidate(qqCookieProvider);
    if (!mounted) return;
    setState(() => _saving = false);
    Navigator.of(context).maybePop();
  }

  /// 默认验证：搜一首歌，能拿到播放地址就算 cookie 有效。
  Future<String?> _defaultVerify(String cookie) async {
    try {
      final source = await ref.read(qqSourceProvider.future);
      final results = await source.search('周杰伦');
      if (results.tracks.isEmpty) return '搜不到歌，cookie 可能不对';
      final playable = await source.playUrl(results.tracks.first);
      if (playable?.uri == null) return '能搜到但拿不到播放地址，cookie 可能过期了';
      return null;
    } on MusicSourceException catch (e) {
      return e.message;
    } on Object {
      return '验证失败，请检查 cookie 和网络';
    }
  }

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    final scheme = Theme.of(context).colorScheme;
    return Scaffold(
      extendBodyBehindAppBar: true,
      appBar: MuseGlassAppBar(title: const Text('登录 QQ 音乐')),
      body: Padding(
        padding: EdgeInsets.only(
          top: MediaQuery.paddingOf(context).top + kToolbarHeight,
        ),
        child: Form(
          key: _formKey,
          child: ListView(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 150),
            children: [
              Text('从浏览器里拿 cookie', style: textTheme.titleSmall),
              const SizedBox(height: 8),
              Text(
                '在电脑浏览器里打开 y.qq.com 并登录，然后按 F12 打开开发者工具，'
                '切到「应用」或「存储」→ Cookie → https://y.qq.com，'
                '找到下面两项的值贴进来。',
                style: textTheme.bodyMedium?.copyWith(
                  color: _secondary(context),
                ),
              ),
              const SizedBox(height: 20),
              TextFormField(
                controller: _uin,
                decoration: const InputDecoration(
                  labelText: 'uin',
                  hintText: '例如 123456789',
                  border: OutlineInputBorder(),
                ),
                keyboardType: TextInputType.number,
                validator: (value) =>
                    (value == null || value.trim().isEmpty) ? '要填 uin' : null,
              ),
              const SizedBox(height: 12),
              TextFormField(
                controller: _key,
                decoration: const InputDecoration(
                  labelText: 'qqmusic_key',
                  border: OutlineInputBorder(),
                ),
                obscureText: true,
                validator: (value) => (value == null || value.trim().isEmpty)
                    ? '要填 qqmusic_key'
                    : null,
              ),
              if (_error != null) ...[
                const SizedBox(height: 16),
                Text(
                  _error!,
                  style: textTheme.bodyMedium?.copyWith(color: scheme.error),
                ),
              ],
              const SizedBox(height: 24),
              FilledButton(
                onPressed: _saving ? null : () => unawaited(_save()),
                child: Text(_saving ? '正在验证…' : '验证并保存'),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

Color _secondary(BuildContext context) {
  return Theme.of(context).brightness == Brightness.dark
      ? const Color(0xFFA89F91)
      : const Color(0xFF6B6257);
}
