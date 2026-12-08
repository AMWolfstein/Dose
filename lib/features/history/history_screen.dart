import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/format.dart';
import '../../core/models.dart';
import '../../core/providers.dart';
import '../../l10n/s.dart';
import '../../ui/profiles.dart';
import '../../ui/shapes.dart';
import '../../ui/widgets.dart';
import 'dose_actions.dart';

/// Every recorded dose, newest first, grouped by day, with a medication filter.
class HistoryTab extends ConsumerStatefulWidget {
  const HistoryTab({super.key});

  @override
  ConsumerState<HistoryTab> createState() => _HistoryTabState();
}

class _HistoryTabState extends ConsumerState<HistoryTab> {
  int? _filter;

  @override
  Widget build(BuildContext context) {
    final s = S.of(context);
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;

    return SnapshotGate(
      builder: (context, all) {
        final data = all.forProfile(ref.watch(viewProfileProvider));
        final now = ref.watch(clockProvider)();
        final fmt = Fmt(s, now);
        final meds = [
          ...data.medications,
        ]..sort((a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()));
        final names = {for (final m in data.medications) m.id: m.name};
        // A filter can point at a medication that was deleted since.
        final filter = names.containsKey(_filter) ? _filter : null;
        final doses = [
          for (final d in data.doses)
            if (filter == null || d.medicationId == filter) d,
        ]..sort((a, b) => b.takenAt.compareTo(a.takenAt));

        final today = DateTime.fromMillisecondsSinceEpoch(now);
        final dayStart = DateTime(
          today.year,
          today.month,
          today.day,
        ).millisecondsSinceEpoch;
        final weekStart = DateTime(
          today.year,
          today.month,
          today.day - 6,
        ).millisecondsSinceEpoch;
        final todayCount = data.doses
            .where((d) => d.takenAt >= dayStart)
            .length;
        final weekCount = data.doses
            .where((d) => d.takenAt >= weekStart)
            .length;

        // Group by day: each group is one rounded list.
        final groups = <(String, List<DoseRecord>)>[];
        for (final d in doses) {
          final day = fmt.sectionDay(d.takenAt);
          if (groups.isEmpty || groups.last.$1 != day) {
            groups.add((day, <DoseRecord>[]));
          }
          groups.last.$2.add(d);
        }

        return TabPage(
          title: s.t('tab_history'),
          slivers: [
            SliverToBoxAdapter(
              child: ViewProfileSwitcher(profiles: all.profiles),
            ),
            if (data.doses.isNotEmpty)
              gutterBox(
                Row(
                  children: [
                    Expanded(
                      child: _Stat(
                        value: fmt.number(weekCount),
                        label: s.t('stat_week'),
                        background: scheme.secondaryContainer,
                        foreground: scheme.onSecondaryContainer,
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: _Stat(
                        value: fmt.number(todayCount),
                        label: s.t('stat_today'),
                        background: scheme.tertiaryContainer,
                        foreground: scheme.onTertiaryContainer,
                      ),
                    ),
                  ],
                ),
              ),
            if (meds.length > 1)
              gutterBox(
                Padding(
                  padding: const EdgeInsets.only(top: 12),
                  child: SingleChildScrollView(
                    scrollDirection: Axis.horizontal,
                    child: Row(
                      children: [
                        ChoiceChip(
                          label: Text(s.t('all')),
                          selected: filter == null,
                          onSelected: (_) => setState(() => _filter = null),
                        ),
                        for (final m in meds) ...[
                          const SizedBox(width: 8),
                          ChoiceChip(
                            label: Text(m.name),
                            selected: filter == m.id,
                            onSelected: (_) => setState(() => _filter = m.id),
                          ),
                        ],
                      ],
                    ),
                  ),
                ),
              ),
            if (groups.isEmpty)
              SliverToBoxAdapter(
                child: EmptyState(
                  icon: Icons.history_rounded,
                  title: s.t('history_empty_title'),
                  body: s.t('history_empty_body'),
                ),
              ),
            for (final (day, items) in groups) ...[
              gutterBox(SectionLabel(day)),
              Gutter(
                sliver: SliverToBoxAdapter(
                  child: TileGroup(
                    children: [
                      for (final dose in items)
                        _DoseTile(
                          dose: dose,
                          name: names[dose.medicationId] ?? s.t('unknown_med'),
                          time: fmt.time(dose.takenAt),
                          source: sourceLabel(s, dose),
                        ),
                    ],
                  ),
                ),
              ),
            ],
          ],
        );
      },
    );
  }
}

class _Stat extends StatelessWidget {
  const _Stat({
    required this.value,
    required this.label,
    required this.background,
    required this.foreground,
  });
  final String value;
  final String label;
  final Color background;
  final Color foreground;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return DecoratedBox(
      decoration: BoxDecoration(
        color: background,
        borderRadius: BorderRadius.circular(24),
      ),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              value,
              style: theme.textTheme.headlineMedium?.copyWith(
                color: foreground,
              ),
            ),
            Text(
              label,
              style: theme.textTheme.bodyMedium?.copyWith(color: foreground),
            ),
          ],
        ),
      ),
    );
  }
}

class _DoseTile extends ConsumerWidget {
  const _DoseTile({
    required this.dose,
    required this.name,
    required this.time,
    required this.source,
  });
  final DoseRecord dose;
  final String name;
  final String time;
  final String source;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final accent = accentFor(theme.colorScheme, dose.medicationId);
    return ListTile(
      minTileHeight: 64,
      contentPadding: const EdgeInsetsDirectional.only(start: 14, end: 16),
      leading: ShapeBadge(
        shape: accent.shape,
        color: accent.container,
        iconColor: accent.onContainer,
        icon: accent.icon,
        size: 40,
      ),
      title: Text(name, style: theme.textTheme.titleMedium),
      subtitle: Text(source),
      trailing: Text(
        time,
        style: theme.textTheme.titleSmall?.copyWith(
          color: theme.colorScheme.onSurfaceVariant,
        ),
      ),
      onTap: () => showDoseMenu(context, ref, dose),
    );
  }
}
