import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/providers.dart';
import '../../data/scrobble/lastfm_api.dart';
import 'lastfm_providers.dart';
import 'server_providers.dart';

/// Last.fm：填 API key、secret、账号密码，登录后记录听了什么。
///
/// Last.fm 的 API key 要用户自己去 last.fm/api/account 申请——Muse 不内置一个，
/// 内置的 key 会被所有人共用，一旦被限流所有人都用不了。
class LastFmLoginPage extends ConsumerStatefulWidget {
  const LastFmLoginPage({super.key});

  @override
  ConsumerState<LastFmLoginPage> createState() => _LastFmLoginPageState();
}

class _LastFmLoginPageState extends ConsumerState<LastFmLoginPage> {
  final _form = GlobalKey<FormState>();
  final _apiKey = TextEditingController();
  final _secret = TextEditingController();
  final _username = TextEditingController();
  final _password = TextEditingController();
  bool _busy = false;
  String? _error;

  @override
  void dispose() {
    _apiKey.dispose();
    _secret.dispose();
    _username.dispose();
    _password.dispose();
    super.dispose();
  }

  Future<void> _login() async {
    if (!_form.currentState!.validate()) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    final api = LastFmApi(
      apiKey: _apiKey.text.trim(),
      sharedSecret: _secret.text.trim(),
    );
    try {
      final session = await api.login(
        _username.text.trim(),
        _password.text,
      );
      final secrets = ref.read(secretStoreProvider);
      await secrets.write(lastFmApiKeyKey, _apiKey.text.trim());
      await secrets.write(lastFmSecretKey, _secret.text.trim());
      await secrets.write(lastFmSessionKey, session);
      ref.invalidate(lastFmSessionProvider);
      if (!mounted) return;
      Navigator.of(context).maybePop();
    } on LastFmException catch (e) {
      if (!mounted) return;
      setState(() {
        _busy = false;
        _error = e.message;
      });
    } finally {
      api.close();
    }
  }

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    final scheme = Theme.of(context).colorScheme;
    final loggedIn = ref.watch(lastFmSessionProvider).value != null;
    return Scaffold(
      appBar: AppBar(title: const Text('Last.fm')),
      body: Form(
        key: _form,
        child: ListView(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 32),
          children: [
            Text(
              loggedIn
                  ? '已登录。听够一半的歌会记到 Last.fm。'
                  : '填你在 Last.fm 申请的 API key、secret，以及账号密码。',
              style: textTheme.bodyMedium,
            ),
            const SizedBox(height: 8),
            Text(
              '没有 API key？去 last.fm/api/account 申请一个，填「应用名」就行。',
              style: textTheme.bodySmall?.copyWith(color: scheme.onSurfaceVariant),
            ),
            const SizedBox(height: 16),
            _Field(
              controller: _apiKey,
              label: 'API key',
              hint: '32 位字母数字',
              validator: (v) => (v == null || v.trim().length < 32)
                  ? 'API key 是 32 位'
                  : null,
            ),
            _Field(
              controller: _secret,
              label: 'Shared secret',
              hint: '32 位字母数字',
              validator: (v) => (v == null || v.trim().length < 32)
                  ? 'secret 是 32 位'
                  : null,
            ),
            const SizedBox(height: 12),
            _Field(
              controller: _username,
              label: '用户名',
              validator: (v) =>
                  (v == null || v.trim().isEmpty) ? '填用户名' : null,
            ),
            _Field(
              controller: _password,
              label: '密码',
              obscure: true,
              validator: (v) => (v == null || v.isEmpty) ? '填密码' : null,
            ),
            if (_error != null) ...[
              const SizedBox(height: 12),
              Text(
                _error!,
                style: textTheme.bodySmall?.copyWith(color: scheme.error),
              ),
            ],
            const SizedBox(height: 20),
            FilledButton(
              onPressed: _busy ? null : _login,
              child: Text(_busy ? '登录中…' : '登录'),
            ),
            if (loggedIn) ...[
              const SizedBox(height: 8),
              TextButton(
                onPressed: () async {
                  final secrets = ref.read(secretStoreProvider);
                  await secrets.delete(lastFmSessionKey);
                  ref.invalidate(lastFmSessionProvider);
                },
                child: const Text('退出登录'),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

class _Field extends StatelessWidget {
  const _Field({
    required this.controller,
    required this.label,
    this.hint,
    this.validator,
    this.obscure = false,
  });

  final TextEditingController controller;
  final String label;
  final String? hint;
  final String? Function(String?)? validator;
  final bool obscure;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: TextFormField(
        controller: controller,
        decoration: InputDecoration(labelText: label, hintText: hint),
        obscureText: obscure,
        autocorrect: !obscure,
        enableSuggestions: !obscure,
        validator: validator,
      ),
    );
  }
}
