import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/format.dart';
import '../../core/models.dart';
import '../../core/providers.dart';
import '../../core/today.dart';
import '../../l10n/s.dart';
import '../../ui/profiles.dart';
import '../../ui/shapes.dart';
import '../../ui/widgets.dart';
import 'log_flow.dart';
import 'medication_details_screen.dart';

void openDetails(BuildContext context, int id) {
  Navigator.of(context).push(
    MaterialPageRoute<void>(
      builder: (_) => MedicationDetailsScreen(medicationId: id),
    ),
  );
}

String medSubtitle(Medication m, Fmt fmt) {
  final parts = <String>[
    if (m.dosage != null && m.dosage!.isNotEmpty) m.dosage!,
    fmt.every(m.intervalMinutes),
  ];
  return parts.join(' · ');
}

/// "2 of 5 doses taken today", with one bar per expected dose.
class TodayCard extends ConsumerWidget {
  const TodayCard({super.key, required this.summary});
  final TodaySummary summary;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final s = S.of(context);
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final fmt = Fmt(s, ref.read(clockProvider)());
    final bars = summary.total.clamp(0, 8);
    return Card(
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
        child: Row(
          children: [
            ShapeBadge(
              shape: MaterialShapes.sunny,
              color: scheme.primary,
              iconColor: scheme.onPrimary,
              icon: Icons.check_rounded,
              size: 48,
            ),
            const SizedBox(width: 14),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    s.t('summary_of', {
                      'done': fmt.number(summary.taken),
                      'total': fmt.number(summary.total),
                    }),
                    style: theme.textTheme.titleLarge,
                  ),
                  Text(
                    s.t('summary_label'),
                    style: theme.textTheme.bodyMedium?.copyWith(
                      color: scheme.onSurfaceVariant,
                    ),
                  ),
                ],
              ),
            ),
            Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                for (var i = 0; i < bars; i++)
                  Container(
                    width: 8,
                    height: 26,
                    margin: const EdgeInsetsDirectional.only(start: 5),
                    decoration: BoxDecoration(
                      color: i < summary.taken
                          ? scheme.primary
                          : scheme.outlineVariant,
                      borderRadius: BorderRadius.circular(4),
                    ),
                  ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

/// The next medication to take: a large container card with a morphing shape, the countdown
/// and one big button.
class HeroCard extends ConsumerWidget {
  const HeroCard({super.key, required this.med});
  final Medication med;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final s = S.of(context);
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final owner = ownerOf(ref, med);
    return NowBuilder(
      builder: (context, now) {
        final fmt = Fmt(s, now);
        final due = med.nextDueAt!;
        final overdue = due <= now;
        final snoozed = med.snoozeUntil != null && med.snoozeUntil! > now;
        return Card(
          color: scheme.primaryContainer,
          clipBehavior: Clip.antiAlias,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(32),
          ),
          child: InkWell(
            onTap: () => openDetails(context, med.id),
            child: Padding(
              padding: const EdgeInsets.fromLTRB(20, 16, 20, 20),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          s.t('next_dose'),
                          style: theme.textTheme.titleMedium?.copyWith(
                            color: scheme.onPrimaryContainer,
                          ),
                        ),
                      ),
                      if (overdue)
                        _Chip(
                          label: s.t('overdue_chip'),
                          background: scheme.errorContainer,
                          foreground: scheme.onErrorContainer,
                        )
                      else
                        Text(
                          fmt.whenShort(due),
                          style: theme.textTheme.titleSmall?.copyWith(
                            color: scheme.onPrimaryContainer,
                          ),
                        ),
                    ],
                  ),
                  const SizedBox(height: 14),
                  Row(
                    children: [
                      ShapeBadge(
                        shape: overdue
                            ? MaterialShapes.softBurst
                            : MaterialShapes.cookie9Sided,
                        color: scheme.primary,
                        iconColor: scheme.onPrimary,
                        icon: Icons.medication_rounded,
                        size: 92,
                      ),
                      const SizedBox(width: 16),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            CountdownText(
                              dueAt: due,
                              color: scheme.onPrimaryContainer,
                              style: theme.textTheme.displaySmall,
                            ),
                            const SizedBox(height: 6),
                            Text(
                              med.name,
                              style: theme.textTheme.titleLarge?.copyWith(
                                color: scheme.onPrimaryContainer,
                              ),
                            ),
                            if (owner != null)
                              Padding(
                                padding: const EdgeInsets.symmetric(
                                  vertical: 4,
                                ),
                                child: OwnerTag(profile: owner),
                              ),
                            Text(
                              medSubtitle(med, fmt),
                              style: theme.textTheme.bodyMedium?.copyWith(
                                color: scheme.onPrimaryContainer.withValues(
                                  alpha: 0.8,
                                ),
                              ),
                            ),
                            if (med.isPlanned)
                              Text(
                                s.t('planned_first'),
                                style: theme.textTheme.bodyMedium?.copyWith(
                                  color: scheme.onPrimaryContainer,
                                ),
                              ),
                            if (snoozed)
                              Text(
                                s.t('snoozed_until', {
                                  't': fmt.time(med.snoozeUntil!),
                                }),
                                style: theme.textTheme.bodyMedium?.copyWith(
                                  color: scheme.onPrimaryContainer,
                                ),
                              ),
                          ],
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 18),
                  FilledButton.icon(
                    onPressed: () => logDoseFlow(context, ref, med),
                    icon: const Icon(Icons.check_rounded),
                    label: Text(s.t('taken')),
                  ),
                ],
              ),
            ),
          ),
        );
      },
    );
  }
}

class _Chip extends StatelessWidget {
  const _Chip({
    required this.label,
    required this.background,
    required this.foreground,
  });
  final String label;
  final Color background;
  final Color foreground;

  @override
  Widget build(BuildContext context) {
    return DecoratedBox(
      decoration: BoxDecoration(
        color: background,
        borderRadius: BorderRadius.circular(10),
      ),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(Icons.schedule_rounded, size: 16, color: foreground),
            const SizedBox(width: 4),
            Text(
              label,
              style: Theme.of(context).textTheme.labelMedium
                  ?.copyWith(color: foreground, fontWeight: FontWeight.w700),
            ),
          ],
        ),
      ),
    );
  }
}

/// A tile for the other running medications: shape, name, countdown and a check button.
class MedicationTile extends ConsumerWidget {
  const MedicationTile({super.key, required this.med});
  final Medication med;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final s = S.of(context);
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final accent = accentFor(scheme, med.id);
    final owner = ownerOf(ref, med);
    return NowBuilder(
      builder: (context, now) {
        final fmt = Fmt(s, now);
        final due = med.nextDueAt!;
        return Card(
          clipBehavior: Clip.antiAlias,
          child: InkWell(
            onTap: () => openDetails(context, med.id),
            child: Padding(
              padding: const EdgeInsets.fromLTRB(14, 14, 10, 14),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      ShapeBadge(
                        shape: accent.shape,
                        color: accent.container,
                        iconColor: accent.onContainer,
                        icon: accent.icon,
                        size: 44,
                      ),
                      const Spacer(),
                      IconButton.filledTonal(
                        tooltip: s.t('taken'),
                        onPressed: () => logDoseFlow(context, ref, med),
                        icon: const Icon(Icons.check_rounded),
                      ),
                    ],
                  ),
                  const SizedBox(height: 10),
                  Text(
                    med.name,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: theme.textTheme.titleMedium,
                  ),
                  if (owner != null)
                    Padding(
                      padding: const EdgeInsets.only(top: 2),
                      child: Align(
                        alignment: AlignmentDirectional.centerStart,
                        child: OwnerTag(profile: owner, dense: true),
                      ),
                    ),
                  const Spacer(),
                  CountdownText(
                    dueAt: due,
                    style: theme.textTheme.titleLarge?.copyWith(
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    med.isPlanned
                        ? s.t('planned_first')
                        : medSubtitle(med, fmt),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: scheme.onSurfaceVariant,
                    ),
                  ),
                ],
              ),
            ),
          ),
        );
      },
    );
  }
}

/// Row for paused, archived and completed medications.
class InactiveMedicationRow extends ConsumerWidget {
  const InactiveMedicationRow({
    super.key,
    required this.med,
    required this.statusLabel,
  });
  final Medication med;
  final String statusLabel;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final s = S.of(context);
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final fmt = Fmt(s, ref.read(clockProvider)());
    final accent = accentFor(scheme, med.id);
    return ListTile(
      minTileHeight: 72,
      contentPadding: const EdgeInsetsDirectional.only(start: 16, end: 16),
      leading: ShapeBadge(
        shape: accent.shape,
        color: accent.container,
        iconColor: accent.onContainer,
        icon: accent.icon,
        size: 44,
      ),
      title: Text(med.name, style: theme.textTheme.titleMedium),
      subtitle: Text(
        [
          medSubtitle(med, fmt),
          if (med.latestTakenAt != null)
            s.t('last_dose_at', {'t': fmt.dayTime(med.latestTakenAt!)}),
        ].join('\n'),
      ),
      isThreeLine: med.latestTakenAt != null,
      trailing: Text(
        statusLabel,
        style: theme.textTheme.labelLarge?.copyWith(
          color: scheme.onSurfaceVariant,
        ),
      ),
      onTap: () => openDetails(context, med.id),
    );
  }
}
