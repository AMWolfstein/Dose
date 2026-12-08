import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/models.dart';
import '../../core/providers.dart';
import '../../l10n/s.dart';
import '../../ui/dialogs.dart';
import '../../ui/profiles.dart';

/// Bottom sheet to add a profile ([profile] null) or edit / delete an existing one.
Future<void> showProfileEditor(
  BuildContext context,
  WidgetRef ref, {
  Profile? profile,
  required int profileCount,
  required int medicationCount,
}) {
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    builder: (_) => _ProfileEditor(
      profile: profile,
      canDelete: profile != null && profileCount > 1,
      medicationCount: medicationCount,
    ),
  );
}

class _ProfileEditor extends ConsumerStatefulWidget {
  const _ProfileEditor({
    required this.profile,
    required this.canDelete,
    required this.medicationCount,
  });

  final Profile? profile;
  final bool canDelete;
  final int medicationCount;

  @override
  ConsumerState<_ProfileEditor> createState() => _ProfileEditorState();
}

class _ProfileEditorState extends ConsumerState<_ProfileEditor> {
  late final TextEditingController _name;
  late int _color;
  String? _tone; // null follows the app-wide tone
  String? _toneTitle;
  bool _busy = false;
  bool _submitted = false;

  @override
  void initState() {
    super.initState();
    final p = widget.profile;
    _name = TextEditingController(text: p == null ? '' : p.name);
    _color = p?.color ?? 0;
    _tone = p?.tone;
    _toneTitle = p?.toneTitle;
  }

  @override
  void dispose() {
    _name.dispose();
    super.dispose();
  }

  Future<void> _run(Future<void> Function() work) async {
    setState(() => _busy = true);
    try {
      await work();
      if (mounted) Navigator.of(context).pop();
    } on NativeException catch (e) {
      if (mounted) {
        setState(() => _busy = false);
        await showError(context, e);
      }
    }
  }

  Future<void> _save() async {
    setState(() => _submitted = true);
    final name = _name.text.trim();
    if (name.isEmpty || name.length > 40) return;
    final actions = ref.read(actionsProvider);
    final p = widget.profile;
    await _run(
      () async => p == null
          ? await actions.createProfile(name, _color, tone: _tone)
          : await actions.updateProfile(p.id, name, _color, tone: _tone),
    );
  }

  Future<void> _pickTone() async {
    try {
      final pick = await ref.read(actionsProvider).pickTone(_tone);
      if (pick != null && mounted) {
        setState(() {
          _tone = pick.value;
          _toneTitle = pick.title;
        });
      }
    } on NativeException catch (e) {
      if (mounted) await showError(context, e);
    }
  }

  Future<void> _delete() async {
    final s = S.of(context);
    final p = widget.profile!;
    final ok = await confirm(
      context,
      title: s.t('profile_delete_title', {'name': profileLabel(s, p)}),
      body: s.t('profile_delete_body', {'n': '${widget.medicationCount}'}),
      confirmLabel: s.t('delete'),
      destructive: true,
    );
    if (!ok || !mounted) return;
    await _run(() => ref.read(actionsProvider).deleteProfile(p.id));
  }

  @override
  Widget build(BuildContext context) {
    final s = S.of(context);
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final empty = _submitted && _name.text.trim().isEmpty;
    return Padding(
      padding: EdgeInsets.fromLTRB(
        20,
        4,
        20,
        20 + MediaQuery.viewInsetsOf(context).bottom,
      ),
      child: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              s.t(widget.profile == null ? 'profile_add' : 'profile_edit'),
              style: theme.textTheme.titleLarge,
            ),
            const SizedBox(height: 16),
            TextField(
              controller: _name,
              autofocus: widget.profile == null,
              textCapitalization: TextCapitalization.words,
              maxLength: 40,
              decoration: InputDecoration(
                labelText: s.t('profile_name'),
                hintText: s.t('profile_name_ph'),
                counterText: '',
                errorText: empty ? s.t('err_profile_name') : null,
              ),
              onChanged: (_) => setState(() {}),
            ),
            const SizedBox(height: 16),
            Text(s.t('profile_color'), style: theme.textTheme.titleSmall),
            const SizedBox(height: 8),
            Wrap(
              spacing: 10,
              runSpacing: 10,
              children: [
                for (var i = 0; i < Profile.colorCount; i++)
                  Semantics(
                    button: true,
                    selected: _color == i,
                    label: '${s.t('profile_color')} ${i + 1}',
                    child: GestureDetector(
                      onTap: () => setState(() => _color = i),
                      child: Container(
                        width: 44,
                        height: 44,
                        decoration: BoxDecoration(
                          color: profileColors(scheme, i).container,
                          shape: BoxShape.circle,
                          border: Border.all(
                            color: _color == i
                                ? scheme.primary
                                : scheme.outlineVariant,
                            width: _color == i ? 3 : 1,
                          ),
                        ),
                        child: _color == i
                            ? Icon(
                                Icons.check_rounded,
                                color: profileColors(scheme, i).onContainer,
                              )
                            : null,
                      ),
                    ),
                  ),
              ],
            ),
            const SizedBox(height: 16),
            Text(s.t('tone_title'), style: theme.textTheme.titleSmall),
            const SizedBox(height: 4),
            ListTile(
              contentPadding: EdgeInsets.zero,
              leading: Icon(Icons.music_note_rounded, color: scheme.primary),
              title: Text(toneLabel(s, _tone, _toneTitle)),
              trailing: _tone == null
                  ? null
                  : TextButton(
                      onPressed: () => setState(() {
                        _tone = null;
                        _toneTitle = null;
                      }),
                      child: Text(s.t('tone_use_app')),
                    ),
              onTap: _pickTone,
            ),
            const SizedBox(height: 12),
            FilledButton(
              onPressed: _busy ? null : _save,
              child: Text(s.t('save')),
            ),
            if (widget.canDelete) ...[
              const SizedBox(height: 8),
              TextButton(
                onPressed: _busy ? null : _delete,
                style: TextButton.styleFrom(foregroundColor: scheme.error),
                child: Text(s.t('profile_delete')),
              ),
            ],
          ],
        ),
      ),
    );
  }
}
