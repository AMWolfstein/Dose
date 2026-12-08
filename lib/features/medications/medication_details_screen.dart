import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/format.dart';
import '../../core/models.dart';
import '../../core/providers.dart';
import '../../l10n/s.dart';
import '../../ui/dialogs.dart';
import '../../ui/profiles.dart';
import '../../ui/shapes.dart';
import '../../ui/widgets.dart';
import '../history/dose_actions.dart';
import 'log_flow.dart';
import 'medication_form_screen.dart';

class MedicationDetailsScreen extends ConsumerWidget {
  const MedicationDetailsScreen({super.key, required this.medicationId});
  final int medicationId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final s = S.of(context);
    final snapshot = ref.watch(snapshotProvider).value;
    final med = snapshot?.medication(medicationId);
    final doses = snapshot?.dosesFor(medicationId) ?? const <DoseRecord>[];

    return Scaffold(
      appBar: AppBar(
        title: Text(med?.name ?? s.t('details_title')),
        actions: [
          if (med != null)
            IconButton(
              tooltip: s.t('edit'),
              icon: const Icon(Icons.edit_rounded),
              onPressed: () => Navigator.of(context).push(
                MaterialPageRoute<void>(
                  fullscreenDialog: true,
                  builder: (_) => MedicationFormScreen(editing: med),
                ),
              ),
            ),
        ],
      ),
      body: med == null
          ? Center(child: Text(s.t('err_NOT_FOUND')))
          : _Body(med: med, doses: doses),
    );
  }
}

class _Body extends ConsumerWidget {
  const _Body({required this.med, required this.doses});
  final Medication med;
  final List<DoseRecord> doses;

  String _statusLabel(S s) => switch (med.display) {
    DisplayStatus.active => s.t('status_active'),
    DisplayStatus.paused => s.t('status_paused'),
    DisplayStatus.archived => s.t('status_archived'),
    DisplayStatus.completed => s.t('status_completed'),
  };

  Future<void> _run(
    BuildContext context,
    Future<void> Function() action,
  ) async {
    try {
      await action();
    } on NativeException catch (e) {
      if (context.mounted) await showError(context, e);
    }
  }

  Future<void> _logEarlier(BuildContext context, WidgetRef ref) async {
    final s = S.of(context);
    final now = ref.read(clockProvider)();
    final picked = await pickDateTime(
      context,
      title: s.t('log_earlier_title'),
      initialMs: now,
      maxMs: now,
    );
    if (picked != null && context.mounted) {
      await logDoseFlow(context, ref, med, takenAt: picked);
    }
  }

  Future<void> _resume(BuildContext context, WidgetRef ref) async {
    final s = S.of(context);
    final actions = ref.read(actionsProvider);
    final choice = await chooseOne(
      context,
      title: s.t('resume_title', {'name': med.name}),
      message: s.t('resume_body'),
      options: [s.t('resume_keep'), s.t('resume_new')],
    );
    if (choice == null || !context.mounted) return;
    if (choice == 0) {
      await _run(context, () => actions.resume(med.id));
      return;
    }
    final now = ref.read(clockProvider)();
    final picked = await pickDateTime(
      context,
      title: s.t('planned_time_title'),
      initialMs: now + 3600000,
      minMs: now,
    );
    if (picked != null && context.mounted) {
      await _run(context, () => actions.resume(med.id, newPlanAt: picked));
    }
  }

  Future<void> _restart(BuildContext context, WidgetRef ref) async {
    final s = S.of(context);
    final now = ref.read(clockProvider)();
    final picked = await pickDateTime(
      context,
      title: s.t('restart_body'),
      initialMs: now + 3600000,
      minMs: now,
    );
    if (picked != null && context.mounted) {
      await _run(
        context,
        () => ref.read(actionsProvider).restart(med.id, picked),
      );
    }
  }

  Future<void> _confirmAndRun(
    BuildContext context, {
    required String title,
    required String body,
    required String label,
    required Future<void> Function() action,
    bool destructive = false,
    bool popAfter = false,
  }) async {
    final ok = await confirm(
      context,
      title: title,
      body: body,
      confirmLabel: label,
      destructive: destructive,
    );
    if (!ok || !context.mounted) return;
    await _run(context, action);
    if (popAfter && context.mounted) Navigator.of(context).pop();
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final s = S.of(context);
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final actions = ref.read(actionsProvider);
    final now = ref.watch(clockProvider)();
    final fmt = Fmt(s, now);
    final display = med.display;
    final due = med.nextDueAt;
    final accent = accentFor(scheme, med.id);

    final owner = ownerOf(ref, med);
    final facts = <Widget>[
      if (owner != null)
        InfoTile(
          title: s.t('field_profile'),
          trailing: OwnerTag(profile: owner),
        ),
      InfoTile(title: s.t('status'), value: _statusLabel(s)),
      if (med.dosage != null && med.dosage!.isNotEmpty)
        InfoTile(title: s.t('dosage'), value: med.dosage),
      InfoTile(title: s.t('interval'), value: fmt.every(med.intervalMinutes)),
      InfoTile(
        title: s.t('treatment'),
        value: med.endAt == null
            ? s.t('treatment_ongoing')
            : s.t(med.completed ? 'treatment_completed' : 'treatment_ends', {
                't': fmt.dateTime(med.endAt!),
              }),
      ),
      InfoTile(
        title: s.t('reminder'),
        value: s.t(med.remindersOn ? 'mode_alarm' : 'mode_schedule'),
      ),
      InfoTile(
        title: s.t('last_taken'),
        value: med.latestTakenAt == null
            ? s.t('never_taken')
            : fmt.dayTime(med.latestTakenAt!),
      ),
      if (due != null && display != DisplayStatus.completed)
        InfoTile(title: s.t('next_dose'), value: fmt.dayTime(due)),
    ];

    Widget archiveTile() => InfoTile(
      title: s.t('archive'),
      leading: const Icon(Icons.inventory_2_outlined),
      onTap: () => _confirmAndRun(
        context,
        title: s.t('archive_title', {'name': med.name}),
        body: s.t('archive_body'),
        label: s.t('archive'),
        action: () => actions.archive(med.id),
        popAfter: true,
      ),
    );

    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 4, 16, 32),
      children: [
        if (med.isRunning && due != null)
          Card(
            color: accent.container,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(32),
            ),
            child: Padding(
              padding: const EdgeInsets.all(20),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Center(
                    child: ShapeBadge(
                      shape: accent.shape,
                      color: scheme.surface.withValues(alpha: 0.55),
                      iconColor: accent.onContainer,
                      icon: accent.icon,
                      size: 80,
                    ),
                  ),
                  const SizedBox(height: 12),
                  Center(
                    child: CountdownText(
                      dueAt: due,
                      center: true,
                      color: accent.onContainer,
                      style: theme.textTheme.displaySmall,
                    ),
                  ),
                  if (med.isPlanned)
                    Padding(
                      padding: const EdgeInsets.only(top: 6),
                      child: Text(
                        s.t('planned_first'),
                        textAlign: TextAlign.center,
                        style: theme.textTheme.bodyMedium?.copyWith(
                          color: accent.onContainer,
                        ),
                      ),
                    ),
                  const SizedBox(height: 16),
                  FilledButton.icon(
                    icon: const Icon(Icons.check_rounded),
                    label: Text(s.t('log_now')),
                    onPressed: () => logDoseFlow(context, ref, med),
                  ),
                  const SizedBox(height: 8),
                  FilledButton.tonal(
                    style: FilledButton.styleFrom(
                      backgroundColor: scheme.surface.withValues(alpha: 0.55),
                      foregroundColor: accent.onContainer,
                    ),
                    onPressed: () => _logEarlier(context, ref),
                    child: Text(s.t('log_earlier')),
                  ),
                ],
              ),
            ),
          ),
        const SizedBox(height: 8),
        TileGroup(children: facts),
        SectionLabel(s.t('recent_doses')),
        TileGroup(
          children: [
            if (doses.isEmpty)
              ListTile(
                title: Text(
                  s.t('no_doses'),
                  style: TextStyle(color: scheme.onSurfaceVariant),
                ),
              )
            else
              for (final d in doses.take(5))
                InfoTile(
                  title: fmt.dayTime(d.takenAt),
                  trailing: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        sourceLabel(s, d),
                        style: theme.textTheme.bodyMedium?.copyWith(
                          color: scheme.onSurfaceVariant,
                        ),
                      ),
                      const SizedBox(width: 8),
                      Icon(
                        Icons.more_vert_rounded,
                        color: scheme.onSurfaceVariant,
                      ),
                    ],
                  ),
                  onTap: () => showDoseMenu(context, ref, d),
                ),
          ],
        ),
        const SizedBox(height: 20),
        if (display == DisplayStatus.active)
          TileGroup(
            children: [
              InfoTile(
                title: s.t('pause'),
                leading: const Icon(Icons.pause_circle_outline_rounded),
                onTap: () => _confirmAndRun(
                  context,
                  title: s.t('pause_title', {'name': med.name}),
                  body: s.t('pause_body'),
                  label: s.t('pause'),
                  action: () => actions.pause(med.id),
                ),
              ),
              archiveTile(),
            ],
          ),
        if (display == DisplayStatus.paused ||
            display == DisplayStatus.archived)
          TileGroup(
            children: [
              InfoTile(
                title: s.t('resume'),
                leading: const Icon(Icons.play_circle_outline_rounded),
                onTap: () => _resume(context, ref),
              ),
              InfoTile(
                title: s.t('restart'),
                leading: const Icon(Icons.restart_alt_rounded),
                onTap: () => _restart(context, ref),
              ),
              if (display == DisplayStatus.paused) archiveTile(),
            ],
          ),
        if (display == DisplayStatus.completed)
          TileGroup(
            children: [
              InfoTile(
                title: s.t('restart'),
                leading: const Icon(Icons.restart_alt_rounded),
                onTap: () => _restart(context, ref),
              ),
              archiveTile(),
            ],
          ),
        const SizedBox(height: 20),
        OutlinedButton.icon(
          style: OutlinedButton.styleFrom(
            foregroundColor: scheme.error,
            side: BorderSide(color: scheme.error.withValues(alpha: 0.5)),
          ),
          icon: const Icon(Icons.delete_outline_rounded),
          label: Text(s.t('delete_med')),
          onPressed: () => _confirmAndRun(
            context,
            title: s.t('delete_med_title', {'name': med.name}),
            body: s.t('delete_med_body'),
            label: s.t('delete'),
            action: () => actions.delete(med.id),
            destructive: true,
            popAfter: true,
          ),
        ),
        const SizedBox(height: 16),
        Text(
          s.t('notice'),
          textAlign: TextAlign.center,
          style: theme.textTheme.bodySmall?.copyWith(
            color: scheme.onSurfaceVariant,
          ),
        ),
      ],
    );
  }
}
