import 'package:flutter/semantics.dart';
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

/// Activity-ring summary: a ring that fills as today's doses are taken, with the count inside.
class TodayCard extends ConsumerWidget {
  const TodayCard({super.key, required this.summary});
  final TodaySummary summary;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final s = S.of(context);
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final fmt = Fmt(s, ref.read(clockProvider)());
    final progress = summary.total == 0 ? 0.0 : summary.taken / summary.total;
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Row(
          children: [
            TweenAnimationBuilder<double>(
              tween: Tween(end: progress),
              duration: const Duration(milliseconds: 900),
              curve: Curves.easeOutCubic,
              builder: (context, value, _) => SizedBox.square(
                dimension: 76,
                child: CustomPaint(
                  painter: _RingPainter(
                    progress: value,
                    track: scheme.surfaceContainerHighest,
                    color: scheme.primary,
                  ),
                  child: Center(
                    child: summary.taken >= summary.total
                        ? Icon(
                            Icons.check_rounded,
                            color: scheme.primary,
                            size: 30,
                          )
                        : Text(
                            fmt.number(summary.taken),
                            style: theme.textTheme.titleLarge?.copyWith(
                              fontWeight: FontWeight.w700,
                              fontFeatures: const [
                                FontFeature.tabularFigures(),
                              ],
                            ),
                          ),
                  ),
                ),
              ),
            ),
            const SizedBox(width: 16),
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
          ],
        ),
      ),
    );
  }
}

class _RingPainter extends CustomPainter {
  const _RingPainter({
    required this.progress,
    required this.track,
    required this.color,
  });

  final double progress;
  final Color track;
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    const stroke = 9.0;
    final rect = (Offset.zero & size).deflate(stroke / 2);
    final base = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = stroke
      ..strokeCap = StrokeCap.round;
    canvas.drawArc(rect, 0, 6.2831853, false, base..color = track);
    if (progress > 0) {
      canvas.drawArc(
        rect,
        -1.5707963,
        6.2831853 * progress.clamp(0.0, 1.0),
        false,
        base..color = color,
      );
    }
  }

  @override
  bool shouldRepaint(_RingPainter old) =>
      old.progress != progress || old.track != track || old.color != color;
}

/// The next medication to take: small caps label, a large light countdown, the name and one
/// clear Taken button. Overdue is shown by a red dot and red numerals, not a badge.
class HeroCard extends ConsumerWidget {
  const HeroCard({super.key, required this.med});
  final Medication med;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final s = S.of(context);
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final owner = ownerOf(ref, med);
    final accent = accentFor(scheme, med.id);
    return NowBuilder(
      builder: (context, now) {
        final fmt = Fmt(s, now);
        final due = med.nextDueAt!;
        final overdue = due <= now;
        final snoozed = med.snoozeUntil != null && med.snoozeUntil! > now;
        final latin = Localizations.localeOf(context).languageCode != 'ar';
        return Card(
          clipBehavior: Clip.antiAlias,
          child: InkWell(
            onTap: () => openDetails(context, med.id),
            child: Padding(
              padding: const EdgeInsets.fromLTRB(20, 18, 20, 20),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          latin
                              ? s.t('next_dose').toUpperCase()
                              : s.t('next_dose'),
                          style: theme.textTheme.labelLarge?.copyWith(
                            color: scheme.onSurfaceVariant,
                            letterSpacing: latin ? 0.6 : null,
                          ),
                        ),
                      ),
                      if (!overdue)
                        Text(
                          fmt.whenShort(due),
                          style: theme.textTheme.titleSmall?.copyWith(
                            color: scheme.onSurfaceVariant,
                          ),
                        ),
                    ],
                  ),
                  const SizedBox(height: 4),
                  CountdownText(
                    dueAt: due,
                    color: scheme.onSurface,
                    style: theme.textTheme.displayMedium?.copyWith(
                      fontWeight: FontWeight.w300,
                      letterSpacing: -1,
                    ),
                  ),
                  const SizedBox(height: 14),
                  Row(
                    children: [
                      ShapeBadge(
                        shape: overdue
                            ? MaterialShapes.softBurst
                            : MaterialShapes.cookie9Sided,
                        color: accent.container,
                        iconColor: accent.onContainer,
                        icon: accent.icon,
                        size: 48,
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(med.name, style: theme.textTheme.titleLarge),
                            Text(
                              medSubtitle(med, fmt),
                              style: theme.textTheme.bodyMedium?.copyWith(
                                color: scheme.onSurfaceVariant,
                              ),
                            ),
                            if (owner != null)
                              Padding(
                                padding: const EdgeInsets.only(top: 4),
                                child: OwnerTag(profile: owner),
                              ),
                            if (med.isPlanned)
                              Text(
                                s.t('planned_first'),
                                style: theme.textTheme.bodyMedium,
                              ),
                            if (snoozed)
                              Text(
                                s.t('snoozed_until', {
                                  't': fmt.time(med.snoozeUntil!),
                                }),
                                style: theme.textTheme.bodyMedium,
                              ),
                          ],
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 16),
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

/// A running medication as a list row. Swiping it toward the end logs a dose (the Taken action
/// is also offered to accessibility services, since a swipe is not discoverable there).
class MedicationRow extends ConsumerWidget {
  const MedicationRow({super.key, required this.med});
  final Medication med;

  static const _green = Color(0xFF34C759);

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final s = S.of(context);
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final accent = accentFor(scheme, med.id);
    final owner = ownerOf(ref, med);
    return Semantics(
      customSemanticsActions: {
        CustomSemanticsAction(label: s.t('taken')): () =>
            logDoseFlow(context, ref, med),
      },
      child: Dismissible(
        key: ValueKey('med-${med.id}'),
        direction: DismissDirection.startToEnd,
        confirmDismiss: (_) async {
          await logDoseFlow(context, ref, med);
          return false; // The row stays; its countdown restarts from the new dose.
        },
        background: Container(
          color: _green,
          alignment: AlignmentDirectional.centerStart,
          padding: const EdgeInsetsDirectional.only(start: 24),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Icon(Icons.check_rounded, color: Colors.white),
              const SizedBox(width: 8),
              Text(
                s.t('taken'),
                style: theme.textTheme.titleMedium?.copyWith(
                  color: Colors.white,
                ),
              ),
            ],
          ),
        ),
        child: NowBuilder(
          builder: (context, now) {
            final fmt = Fmt(s, now);
            final due = med.nextDueAt!;
            final overdue = due <= now;
            return Material(
              color: scheme.surfaceContainerLow,
              child: InkWell(
                onTap: () => openDetails(context, med.id),
                child: Padding(
                  padding: const EdgeInsetsDirectional.fromSTEB(16, 12, 12, 12),
                  child: Row(
                    children: [
                      ShapeBadge(
                        shape: accent.shape,
                        color: accent.container,
                        iconColor: accent.onContainer,
                        icon: accent.icon,
                        size: 44,
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              med.name,
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                              style: theme.textTheme.titleMedium,
                            ),
                            Text(
                              med.isPlanned
                                  ? s.t('planned_first')
                                  : medSubtitle(med, fmt),
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                              style: theme.textTheme.bodySmall?.copyWith(
                                color: scheme.onSurfaceVariant,
                              ),
                            ),
                            if (owner != null)
                              Padding(
                                padding: const EdgeInsets.only(top: 4),
                                child: OwnerTag(profile: owner, dense: true),
                              ),
                          ],
                        ),
                      ),
                      const SizedBox(width: 8),
                      ConstrainedBox(
                        constraints: const BoxConstraints(maxWidth: 130),
                        child: FittedBox(
                          fit: BoxFit.scaleDown,
                          child: Text(
                            fmt.countdown(due - now),
                            style: theme.textTheme.titleMedium?.copyWith(
                              color: overdue
                                  ? scheme.error
                                  : scheme.onSurfaceVariant,
                              fontFeatures: const [
                                FontFeature.tabularFigures(),
                              ],
                            ),
                          ),
                        ),
                      ),
                      Icon(
                        Directionality.of(context) == TextDirection.rtl
                            ? Icons.chevron_left_rounded
                            : Icons.chevron_right_rounded,
                        color: scheme.outline,
                      ),
                    ],
                  ),
                ),
              ),
            );
          },
        ),
      ),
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
