import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/providers.dart';
import '../../data/db/database.dart' show ServerRowMapper;
import '../../data/providers/server_connector.dart';
import '../../domain/library_models.dart';
import '../../domain/server.dart';
import '../../domain/track.dart';
import '../../widgets/glass.dart';
import 'server_providers.dart';

/// 添加或编辑一台自托管服务器。新建时 [serverId] 为空。
class ServerFormPage extends ConsumerStatefulWidget {
  const ServerFormPage({super.key, this.serverId});

  final String? serverId;

  @override
  ConsumerState<ServerFormPage> createState() => _ServerFormPageState();
}

class _ServerFormPageState extends ConsumerState<ServerFormPage> {
  final _formKey = GlobalKey<FormState>();
  late final TextEditingController _address;
  late final TextEditingController _username;
  late final TextEditingController _password;
  late final TextEditingController _name;
  SourceKind _kind = SourceKind.subsonic;
  ServerConfig? _existing;

  /// 已有的服务器只读一次，不随重绘重复查库。
  late final Future<void> _loading = _loadExisting();

  bool _testing = false;
  bool _saving = false;

  /// 测试连接的结果：连上后是账号信息，失败是一句说明。
  ServerAccount? _tested;
  String? _testError;

  /// 整张表单的汇总错误，显示在保存按钮上方。
  String? _formError;

  bool get _isNew => widget.serverId == null;

  @override
  void initState() {
    super.initState();
    _address = TextEditingController();
    _username = TextEditingController();
    _password = TextEditingController();
    _name = TextEditingController();
  }

  @override
  void dispose() {
    _address.dispose();
    _username.dispose();
    _password.dispose();
    _name.dispose();
    super.dispose();
  }

  ServerDraft get _draft => ServerDraft(
    kind: _kind,
    address: _address.text,
    username: _username.text,
    password: _password.text.isEmpty ? null : _password.text,
    name: _name.text,
  );

  Future<void> _loadExisting() async {
    if (_isNew) {
      return;
    }
    final row = await ref.read(depsProvider).db.serverById(widget.serverId!);
    if (!mounted) {
      return;
    }
    final config = row?.toDomain();
    setState(() {
      _existing = config;
      if (config != null) {
        _kind = config.kind;
        _address.text = config.address.toString();
        _username.text = config.username;
        _name.text = config.name;
      }
    });
  }

  Future<void> _test() async {
    final problem = _draft.validate(isNew: _isNew);
    setState(() {
      _formError = problem;
      _tested = null;
      _testError = null;
    });
    if (problem != null) {
      return;
    }
    setState(() => _testing = true);
    try {
      final account = await ref.read(serverConnectorProvider).test(_draft);
      if (!mounted) {
        return;
      }
      setState(() => _tested = account);
    } on ServerDraftException catch (error) {
      if (mounted) {
        setState(() => _formError = error.message);
      }
    } on MusicSourceException catch (error) {
      if (mounted) {
        setState(() => _testError = error.message);
      }
    } finally {
      if (mounted) {
        setState(() => _testing = false);
      }
    }
  }

  Future<void> _save() async {
    final problem = _draft.validate(isNew: _isNew);
    setState(() {
      _formError = problem;
      _tested = null;
      _testError = null;
    });
    if (problem != null) {
      return;
    }
    setState(() => _saving = true);
    try {
      final connector = ref.read(serverConnectorProvider);
      final saved = await connector.save(_draft, existing: _existing);
      ref.read(serverSourcesProvider.notifier).invalidate(saved.id);
      if (!mounted) {
        return;
      }
      // 先拿到设置页的提示条再返回：本页卸载后就用不了它的上下文了。
      final messenger = ScaffoldMessenger.of(context);
      Navigator.of(context).pop();
      messenger
        ..hideCurrentSnackBar()
        ..showSnackBar(SnackBar(content: Text('已保存「${saved.name}」')));
    } on ServerDraftException catch (error) {
      if (mounted) {
        setState(() => _formError = error.message);
      }
    } on MusicSourceException catch (error) {
      if (mounted) {
        setState(() => _formError = error.message);
      }
    } finally {
      if (mounted) {
        setState(() => _saving = false);
      }
    }
  }

  /// 移除后可以撤销：密码在移除前读出来，撤销时原样写回。
  Future<void> _remove() async {
    final config = _existing;
    if (config == null) {
      return;
    }
    final deps = ref.read(depsProvider);
    final connector = ref.read(serverConnectorProvider);
    final secrets = ref.read(secretStoreProvider);
    final password = await secrets.read(ServerConnector.passwordKey(config.id));
    await connector.remove(config);
    ref.read(serverSourcesProvider.notifier).invalidate(config.id);
    if (!mounted) {
      return;
    }
    final messenger = ScaffoldMessenger.of(context);
    Navigator.of(context).pop();
    messenger
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          content: Text('已移除「${config.name}」'),
          action: SnackBarAction(
            label: '撤销',
            onPressed: () async {
              await deps.db.upsertServer(config);
              if (password != null && password.isNotEmpty) {
                await secrets.write(
                  ServerConnector.passwordKey(config.id),
                  password,
                );
              }
            },
          ),
        ),
      );
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;
    return Scaffold(
      extendBodyBehindAppBar: true,
      appBar: MuseGlassAppBar(title: Text(_isNew ? '添加服务器' : '编辑服务器')),
      body: Padding(
        padding: EdgeInsets.only(
          top: MediaQuery.paddingOf(context).top + kToolbarHeight,
        ),
        child: FutureBuilder(
          // 已有的服务器先读出来填进表单。
          future: _loading,
          builder: (context, snapshot) {
            if (snapshot.connectionState != ConnectionState.done) {
              return const Center(child: CircularProgressIndicator());
            }
            if (_existing == null && !_isNew) {
              return const Center(child: Text('这台服务器已经不存在了'));
            }
            return Form(
              key: _formKey,
              child: ListView(
                padding: const EdgeInsets.fromLTRB(16, 8, 16, 150),
                children: [
                  if (_isNew) ...[
                    Text('服务器类型', style: textTheme.titleSmall),
                    const SizedBox(height: 8),
                    SegmentedButton<SourceKind>(
                      segments: const [
                        ButtonSegment(
                          value: SourceKind.subsonic,
                          label: Text('Subsonic 兼容'),
                        ),
                        ButtonSegment(
                          value: SourceKind.jellyfin,
                          label: Text('Jellyfin'),
                        ),
                      ],
                      selected: {_kind},
                      // 选类型只是切换，不会顺手提交任何东西。
                      onSelectionChanged: (selection) => setState(() {
                        _kind = selection.first;
                        _tested = null;
                        _testError = null;
                      }),
                    ),
                    const SizedBox(height: 4),
                    Text(switch (_kind) {
                      SourceKind.subsonic =>
                        'Navidrome、Airsonic 这类用 Subsonic 兼容。',
                      SourceKind.jellyfin => 'Jellyfin 10.8 及以上。',
                      _ => '',
                    }, style: textTheme.bodySmall?.copyWith(height: 1.5)),
                  ] else ...[
                    ListTile(
                      contentPadding: EdgeInsets.zero,
                      title: const Text('服务器类型'),
                      subtitle: Text(ServerConfig.kindLabel(_kind)),
                    ),
                  ],
                  const SizedBox(height: 8),
                  TextFormField(
                    controller: _address,
                    keyboardType: TextInputType.url,
                    textInputAction: TextInputAction.next,
                    autocorrect: false,
                    autofillHints: const [AutofillHints.url],
                    decoration: const InputDecoration(
                      labelText: '服务器地址',
                      hintText: 'https://music.example.com',
                      border: OutlineInputBorder(),
                    ),
                  ),
                  const SizedBox(height: 12),
                  TextFormField(
                    controller: _username,
                    textInputAction: TextInputAction.next,
                    autocorrect: false,
                    autofillHints: const [AutofillHints.username],
                    decoration: const InputDecoration(
                      labelText: '用户名',
                      border: OutlineInputBorder(),
                    ),
                  ),
                  const SizedBox(height: 12),
                  TextFormField(
                    controller: _password,
                    obscureText: true,
                    autocorrect: false,
                    enableSuggestions: false,
                    textInputAction: TextInputAction.next,
                    autofillHints: const [AutofillHints.password],
                    decoration: InputDecoration(
                      labelText: '密码',
                      // 占位只放补充提示，标签始终在。
                      hintText: _isNew ? null : '留空表示不修改',
                      border: const OutlineInputBorder(),
                    ),
                  ),
                  const SizedBox(height: 12),
                  TextFormField(
                    controller: _name,
                    textInputAction: TextInputAction.done,
                    decoration: const InputDecoration(
                      labelText: '名字（可选）',
                      hintText: '留空就用服务器自己的名字',
                      border: OutlineInputBorder(),
                    ),
                  ),
                  const SizedBox(height: 20),
                  // 错误出现在用户正在操作的地方，并且能被读屏播报。
                  if (_formError != null)
                    Semantics(
                      liveRegion: true,
                      child: Padding(
                        padding: const EdgeInsets.only(bottom: 12),
                        child: Text(
                          _formError!,
                          style: textTheme.bodyMedium?.copyWith(
                            color: scheme.error,
                          ),
                        ),
                      ),
                    ),
                  Row(
                    children: [
                      OutlinedButton(
                        onPressed: _testing || _saving ? null : _test,
                        child: Text(_testing ? '正在连接…' : '测试连接'),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Semantics(
                          liveRegion: true,
                          child: _connectionResult(textTheme, scheme),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 20),
                  FilledButton(
                    onPressed: _saving || _testing ? null : _save,
                    child: Text(_saving ? '正在保存…' : '保存'),
                  ),
                  if (!_isNew) ...[
                    const SizedBox(height: 12),
                    TextButton(
                      onPressed: _saving || _testing ? null : _remove,
                      child: Text(
                        '移除这台服务器',
                        style: TextStyle(color: scheme.error),
                      ),
                    ),
                  ],
                ],
              ),
            );
          },
        ),
      ),
    );
  }

  Widget? _connectionResult(TextTheme textTheme, ColorScheme scheme) {
    final tested = _tested;
    if (tested != null) {
      final where = [
        tested.serverName,
        if (tested.software != null) tested.software,
        if (tested.serverVersion != null) tested.serverVersion,
      ].whereType<String>().where((part) => part.isNotEmpty).toList();
      return Text(
        where.isEmpty ? '连上了' : '连上了：${where.join(' · ')}',
        style: textTheme.bodyMedium,
      );
    }
    final error = _testError;
    if (error != null) {
      return Text(
        error,
        style: textTheme.bodyMedium?.copyWith(color: scheme.error),
      );
    }
    return null;
  }
}
