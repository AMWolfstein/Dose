import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/format.dart';
import '../../core/models.dart';
import '../../core/providers.dart';
import '../../core/updater.dart';
import '../../l10n/s.dart';
import '../../ui/dialogs.dart';
import '../../ui/profiles.dart';
import '../../ui/widgets.dart';
import 'profile_editor.dart';

const snoozeChoices = [5, 10, 15, 30];

class SettingsTab extends ConsumerWidget {
  const SettingsTab({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return SnapshotGate(builder: (context, data) => _SettingsList(data: data));
  }
}

class _SettingsList extends ConsumerWidget {
  const _SettingsList({required this.data});
  final Snapshot data;

  Future<void> _set(
    BuildContext context,
    WidgetRef ref,
    String key,
    Object value,
  ) async {
    try {
      await ref.read(actionsProvider).setSetting(key, value);
    } on NativeException catch (e) {
      if (context.mounted) await showError(context, e);
    }
  }

  int _countFor(int profileId) =>
      data.medications.where((m) => m.profileId == profileId).length;

  Future<void> _export(BuildContext context, WidgetRef ref) async {
    final s = S.of(context);
    try {
      final saved = await ref.read(actionsProvider).export();
      if (saved && context.mounted) showToast(context, s.t('export_done'));
    } on NativeException catch (e) {
      if (context.mounted) await showError(context, e);
    }
  }

  Future<void> _import(BuildContext context, WidgetRef ref) async {
    final s = S.of(context);
    final actions = ref.read(actionsProvider);
    try {
      final preview = await actions.importPick();
      if (preview == null || !context.mounted) return;
      final fmt = Fmt(s, ref.read(clockProvider)());
      final ok = await confirm(
        context,
        title: s.t('import_title'),
        body: s.t('import_body', {
          'meds': s.plural('meds', preview.medicationCount, {
            'n': fmt.number(preview.medicationCount),
          }),
          'doses': s.plural('doses', preview.doseCount, {
            'n': fmt.number(preview.doseCount),
          }),
          't': fmt.dateTime(preview.exportedAt),
        }),
        confirmLabel: s.t('import_confirm'),
        destructive: true,
      );
      if (!ok) {
        await actions.importCancel();
        return;
      }
      await actions.importConfirm();
      if (context.mounted) showToast(context, s.t('import_done'));
    } on NativeException catch (e) {
      if (context.mounted) await showError(context, e);
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final s = S.of(context);
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final settings = data.settings;
    final perms = data.permissions;
    final fmt = Fmt(s, data.nowMs);

    const languages = ['system', 'en', 'ar'];
    const themes = ['system', 'light', 'dark'];

    Widget segmentRow<T>(
      String title,
      List<(T, String)> options,
      T selected,
      ValueChanged<T> onChanged,
    ) => Padding(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(title, style: theme.textTheme.bodyLarge),
          const SizedBox(height: 10),
          SegmentedButton<T>(
            showSelectedIcon: false,
            segments: [
              for (final (value, text) in options)
                ButtonSegment<T>(value: value, label: Text(text)),
            ],
            selected: {selected},
            onSelectionChanged: (set) => onChanged(set.first),
          ),
        ],
      ),
    );

    Widget switchRow(String title, bool value, ValueChanged<bool> onChanged) =>
        SwitchListTile(
          title: Text(title),
          value: value,
          contentPadding: const EdgeInsetsDirectional.only(start: 16, end: 12),
          onChanged: onChanged,
        );

    Widget statusRow({
      required bool ok,
      required String title,
      String? detail,
      String? action,
      VoidCallback? onAction,
    }) {
      return ListTile(
        minTileHeight: 64,
        contentPadding: const EdgeInsetsDirectional.only(start: 16, end: 8),
        leading: Icon(
          ok ? Icons.check_circle_rounded : Icons.warning_amber_rounded,
          color: ok ? scheme.primary : scheme.error,
        ),
        title: Text(title),
        subtitle: detail == null ? null : Text(detail),
        trailing: action != null && onAction != null
            ? TextButton(onPressed: onAction, child: Text(action))
            : null,
      );
    }

    Future<void> guarded(Future<void> Function() call) async {
      try {
        await call();
      } on NativeException catch (e) {
        if (context.mounted) await showError(context, e);
      }
    }

    Widget footer(String text) => Padding(
      padding: const EdgeInsetsDirectional.fromSTEB(16, 8, 16, 0),
      child: Text(
        text,
        style: theme.textTheme.bodySmall?.copyWith(
          color: scheme.onSurfaceVariant,
        ),
      ),
    );

    final actions = ref.read(actionsProvider);
    final upd = ref.watch(updateProvider);
    final updater = ref.read(updateProvider.notifier);
    final release = upd.release;
    final v = fmt.digits(release?.version ?? '');

    final busy =
        upd.phase == UpdatePhase.checking ||
        upd.phase == UpdatePhase.downloading;
    final (updateTitle, updateDetail, updateIcon) = switch (upd.phase) {
      UpdatePhase.checking => (s.t('upd_checking'), null, Icons.sync_rounded),
      UpdatePhase.upToDate => (
        s.t('upd_current'),
        null,
        Icons.check_circle_rounded,
      ),
      UpdatePhase.available => (
        s.t('upd_available', {'v': v}),
        null,
        Icons.system_update_rounded,
      ),
      UpdatePhase.downloading => (
        s.t('upd_downloading', {'v': v}),
        null,
        Icons.downloading_rounded,
      ),
      UpdatePhase.ready => (
        s.t('upd_ready', {'v': v}),
        null,
        Icons.system_update_rounded,
      ),
      UpdatePhase.error => (
        s.t('upd_check'),
        errorMessage(s, NativeException(upd.errorCode ?? 'failed')),
        Icons.error_outline_rounded,
      ),
      UpdatePhase.idle => (s.t('upd_check'), null, Icons.refresh_rounded),
    };
    final updateAction = switch (upd.phase) {
      UpdatePhase.available => (s.t('upd_download'), updater.downloadNow),
      UpdatePhase.ready => (s.t('upd_install'), updater.install),
      _ => null,
    };

    return TabPage(
      title: s.t('tab_settings'),
      slivers: [
        Gutter(
          sliver: SliverList.list(
            children: [
              SectionLabel(s.t('section_profiles')),
              TileGroup(
                children: [
                  for (final p in data.profiles)
                    InfoTile(
                      title: profileLabel(s, p),
                      leading: Container(
                        width: 36,
                        height: 36,
                        alignment: Alignment.center,
                        decoration: BoxDecoration(
                          color: profileColors(scheme, p.color).container,
                          shape: BoxShape.circle,
                        ),
                        child: Text(
                          profileLabel(s, p).characters.first.toUpperCase(),
                          style: theme.textTheme.titleMedium?.copyWith(
                            color: profileColors(scheme, p.color).onContainer,
                          ),
                        ),
                      ),
                      value: s.plural('meds', _countFor(p.id), {
                        'n': fmt.number(_countFor(p.id)),
                      }),
                      onTap: () => showProfileEditor(
                        context,
                        ref,
                        profile: p,
                        profileCount: data.profiles.length,
                        medicationCount: _countFor(p.id),
                      ),
                    ),
                  InfoTile(
                    title: s.t('profile_add'),
                    leading: Icon(
                      Icons.person_add_alt_1_rounded,
                      color: scheme.primary,
                    ),
                    onTap: () => showProfileEditor(
                      context,
                      ref,
                      profileCount: data.profiles.length,
                      medicationCount: 0,
                    ),
                  ),
                ],
              ),
              footer(s.t('profiles_desc')),
              SectionLabel(s.t('section_appearance')),
              TileGroup(
                children: [
                  segmentRow<String>(
                    s.t('language'),
                    [
                      ('system', s.t('language_system')),
                      ('en', s.t('language_en')),
                      ('ar', s.t('language_ar')),
                    ],
                    languages.contains(settings.language)
                        ? settings.language
                        : 'system',
                    (v) => _set(context, ref, SettingKeys.language, v),
                  ),
                  segmentRow<String>(
                    s.t('theme'),
                    [
                      ('system', s.t('theme_system')),
                      ('light', s.t('theme_light')),
                      ('dark', s.t('theme_dark')),
                    ],
                    themes.contains(settings.theme) ? settings.theme : 'system',
                    (v) => _set(context, ref, SettingKeys.theme, v),
                  ),
                ],
              ),
              SectionLabel(s.t('section_reminders')),
              TileGroup(
                children: [
                  switchRow(
                    s.t('sound'),
                    settings.reminderSound,
                    (v) => _set(context, ref, SettingKeys.reminderSound, v),
                  ),
                  switchRow(
                    s.t('vibration'),
                    settings.reminderVibration,
                    (v) => _set(context, ref, SettingKeys.reminderVibration, v),
                  ),
                  InfoTile(
                    title: s.t('tone_title'),
                    leading: Icon(
                      Icons.music_note_rounded,
                      color: scheme.primary,
                    ),
                    value: toneLabel(
                      s,
                      settings.alarmTone,
                      settings.alarmToneTitle,
                    ),
                    onTap: () => guarded(() async {
                      final pick = await ref
                          .read(actionsProvider)
                          .pickTone(settings.alarmTone);
                      if (pick != null && context.mounted) {
                        await _set(
                          context,
                          ref,
                          SettingKeys.alarmTone,
                          pick.value,
                        );
                      }
                    }),
                  ),
                  segmentRow<int>(
                    s.t('snooze_length'),
                    [
                      for (final m in snoozeChoices)
                        (m, s.t('dur_min', {'n': fmt.number(m)})),
                    ],
                    snoozeChoices.contains(settings.snoozeMinutes)
                        ? settings.snoozeMinutes
                        : snoozeChoices.first,
                    (v) => _set(context, ref, SettingKeys.snoozeMinutes, v),
                  ),
                ],
              ),
              footer(s.t('tone_desc')),
              SectionLabel(s.t('section_permissions')),
              TileGroup(
                children: [
                  if (perms.fullyReliable)
                    statusRow(ok: true, title: s.t('perm_ok'))
                  else ...[
                    if (!perms.notificationsOk)
                      statusRow(
                        ok: false,
                        title: s.t('perm_notifications'),
                        detail: s.t('perm_notifications_desc'),
                        action: s.t(
                          perms.notificationsEnabled
                              ? 'perm_enable'
                              : 'perm_open_settings',
                        ),
                        onAction: () => guarded(
                          perms.notificationsEnabled
                              ? actions.requestNotifications
                              : actions.openNotificationSettings,
                        ),
                      ),
                    if (!perms.exactAlarms)
                      statusRow(
                        ok: false,
                        title: s.t('perm_exact'),
                        detail: s.t('perm_exact_desc'),
                        action: s.t('perm_open_settings'),
                        onAction: () => guarded(actions.openExactAlarmSettings),
                      ),
                  ],
                  if (!perms.batteryUnrestricted)
                    statusRow(
                      ok: false,
                      title: s.t('perm_battery'),
                      detail: s.t('perm_battery_desc'),
                    ),
                ],
              ),
              footer(s.t('perm_reboot')),
              SectionLabel(s.t('section_backup')),
              TileGroup(
                children: [
                  InfoTile(
                    title: s.t('export'),
                    leading: const Icon(Icons.upload_file_rounded),
                    onTap: () => _export(context, ref),
                  ),
                  InfoTile(
                    title: s.t('import'),
                    leading: const Icon(Icons.download_rounded),
                    onTap: () => _import(context, ref),
                  ),
                ],
              ),
              footer('${s.t('export_desc')} ${s.t('import_desc')}'),
              SectionLabel(s.t('section_updates')),
              TileGroup(
                children: [
                  switchRow(
                    s.t('upd_auto'),
                    upd.info?.autoUpdate ?? true,
                    updater.setAuto,
                  ),
                  ListTile(
                    minTileHeight: 64,
                    contentPadding: const EdgeInsetsDirectional.only(
                      start: 16,
                      end: 8,
                    ),
                    leading: busy
                        ? const SizedBox(
                            width: 24,
                            height: 24,
                            child: CircularProgressIndicator(strokeWidth: 3),
                          )
                        : Icon(
                            updateIcon,
                            color: upd.phase == UpdatePhase.error
                                ? scheme.error
                                : scheme.primary,
                          ),
                    title: Text(updateTitle),
                    subtitle: updateDetail == null ? null : Text(updateDetail),
                    trailing: updateAction == null
                        ? null
                        : FilledButton.tonal(
                            onPressed: updateAction.$2,
                            child: Text(updateAction.$1),
                          ),
                    onTap: busy || updateAction != null ? null : updater.check,
                  ),
                  if (upd.info != null && !upd.info!.canInstall)
                    statusRow(
                      ok: false,
                      title: s.t('upd_perm'),
                      detail: s.t('upd_perm_desc'),
                      action: s.t('perm_open_settings'),
                      onAction: () => guarded(updater.openInstallPermission),
                    ),
                ],
              ),
              footer(s.t('upd_auto_desc')),
              SectionLabel(s.t('section_about')),
              TileGroup(
                children: [
                  InfoTile(
                    title: s.t('version'),
                    value: fmt.digits(upd.info?.versionName ?? ''),
                  ),
                ],
              ),
              footer(s.t('about_text')),
              const SizedBox(height: 24),
              Text(
                s.t('notice'),
                textAlign: TextAlign.center,
                style: theme.textTheme.bodySmall?.copyWith(
                  color: scheme.onSurfaceVariant,
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }
}
