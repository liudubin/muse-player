import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/providers.dart';
import '../../domain/track.dart';

/// 编辑一首本地曲目的信息：标题、艺术家、专辑、专辑艺术家、流派、年份。
///
/// 只改应用里的记录，不动原文件——文件可能是只读的、可能在自托管服务器上、
/// 改坏了也没法撤。改动进 `tag_overrides` 表，读的时候叠在文件标签上。
/// 远端曲目的信息由服务器决定，这里不让改。
Future<void> showTagEditor(BuildContext context, WidgetRef ref, Track track) {
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    builder: (context) => _TagEditorSheet(track: track),
  );
}

class _TagEditorSheet extends ConsumerStatefulWidget {
  const _TagEditorSheet({required this.track});

  final Track track;

  @override
  ConsumerState<_TagEditorSheet> createState() => _TagEditorSheetState();
}

class _TagEditorSheetState extends ConsumerState<_TagEditorSheet> {
  final _formKey = GlobalKey<FormState>();
  late final Map<String, TextEditingController> _fields;
  Map<String, Object?> _existing = const {};

  static const _names = {
    'title': '标题',
    'artist': '艺术家',
    'album': '专辑',
    'albumArtist': '专辑艺术家',
    'genre': '流派',
    'year': '年份',
  };

  @override
  void initState() {
    super.initState();
    final t = widget.track;
    _fields = {
      'title': TextEditingController(text: t.title),
      'artist': TextEditingController(text: t.artist ?? ''),
      'album': TextEditingController(text: t.album ?? ''),
      'albumArtist': TextEditingController(text: t.albumArtist ?? ''),
      'genre': TextEditingController(text: t.genre ?? ''),
      'year': TextEditingController(text: t.year?.toString() ?? ''),
    };
    _loadExisting();
  }

  Future<void> _loadExisting() async {
    final db = ref.read(depsProvider).db;
    final existing = await db.tagOverrideFor(widget.track.id.key);
    if (!mounted) return;
    setState(() {
      _existing = existing;
      // 已有覆盖的字段用覆盖值填表单。
      for (final entry in existing.entries) {
        final c = _fields[entry.key];
        if (c != null) c.text = entry.value?.toString() ?? '';
      }
    });
  }

  @override
  void dispose() {
    for (final c in _fields.values) {
      c.dispose();
    }
    super.dispose();
  }

  Future<void> _save() async {
    if (!_formKey.currentState!.validate()) return;
    final changes = <String, Object?>{};
    for (final entry in _fields.entries) {
      final text = entry.value.text.trim();
      final key = entry.key;
      final before = _existing[key]?.toString() ?? '';
      // 空串表示清空；只有改了的才写。
      if (text == before) continue;
      if (key == 'year') {
        changes[key] = text.isEmpty ? null : int.tryParse(text);
      } else {
        changes[key] = text.isEmpty ? null : text;
      }
    }
    if (changes.isEmpty) {
      Navigator.of(context).maybePop();
      return;
    }
    final db = ref.read(depsProvider).db;
    await db.setTagOverride(widget.track.id.key, changes, DateTime.now());
    if (!mounted) return;
    // 让资料库重新读一遍。
    ref.invalidate(tracksProvider);
    Navigator.of(context).maybePop();
  }

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    return Padding(
      // 键盘弹起时跟着上移。
      padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
      child: SafeArea(
        child: Form(
          key: _formKey,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 16, 16, 24),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('编辑信息', style: textTheme.titleMedium),
                const SizedBox(height: 4),
                Text(
                  '只改 Muse 里的记录，不动原文件。',
                  style: textTheme.bodySmall,
                ),
                const SizedBox(height: 12),
                for (final entry in _names.entries)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 8),
                    child: TextFormField(
                      controller: _fields[entry.key],
                      decoration: InputDecoration(labelText: entry.value),
                      keyboardType: entry.key == 'year'
                          ? TextInputType.number
                          : null,
                      validator: entry.key == 'year'
                          ? (v) {
                              final t = v?.trim() ?? '';
                              if (t.isEmpty) return null;
                              final n = int.tryParse(t);
                              if (n == null || n < 1000 || n > 9999) {
                                return '年份是四位数';
                              }
                              return null;
                            }
                          : null,
                    ),
                  ),
                const SizedBox(height: 8),
                Row(
                  mainAxisAlignment: MainAxisAlignment.end,
                  children: [
                    TextButton(
                      onPressed: () => Navigator.of(context).maybePop(),
                      child: const Text('取消'),
                    ),
                    const SizedBox(width: 8),
                    FilledButton(
                      onPressed: () => _save(),
                      child: const Text('保存'),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
