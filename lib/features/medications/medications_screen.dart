import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/providers.dart';
import '../../core/today.dart';
import '../../l10n/s.dart';
import '../../ui/profiles.dart';
import '../../ui/widgets.dart';
import 'medication_cards.dart';

/// Meds: today's progress, the next dose as a hero card, then the other running medications.
class MedicationsTab extends ConsumerWidget {
  const MedicationsTab({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final s = S.of(context);
    final theme = Theme.of(context);
    final scale = MediaQuery.textScalerOf(context).scale(1).clamp(1.0, 2.5);

    return SnapshotGate(
      builder: (context, all) {
        final filter = ref.watch(medsFilterProvider);
        // A filter can point at a profile that was deleted since.
        final shown = all.profile(filter ?? -1) == null ? null : filter;
        final data = all.forProfile(shown);
        final running = data.running;
        final summary = todaySummary(data, ref.read(clockProvider)());
        return TabPage(
          title: s.t('tab_meds'),
          slivers: [
            if (all.hasSeveralProfiles)
              SliverToBoxAdapter(
                child: Padding(
                  padding: const EdgeInsets.only(bottom: 12),
                  child: ProfileChips(
                    profiles: all.profiles,
                    selected: shown,
                    allowAll: true,
                    onSelected: ref.read(medsFilterProvider.notifier).select,
                  ),
                ),
              ),
            if (running.isEmpty)
              SliverToBoxAdapter(
                child: EmptyState(
                  icon: Icons.medication_rounded,
                  title: s.t('empty_meds_title'),
                  body: s.t('empty_meds_body'),
                ),
              )
            else ...[
              if (!summary.isEmpty)
                gutterBox(
                  Padding(
                    padding: const EdgeInsets.only(bottom: 8),
                    child: TodayCard(summary: summary),
                  ),
                ),
              gutterBox(HeroCard(med: running.first)),
              if (running.length > 1) ...[
                gutterBox(SectionLabel(s.t('also_running'))),
                Gutter(
                  sliver: SliverGrid(
                    gridDelegate: SliverGridDelegateWithMaxCrossAxisExtent(
                      maxCrossAxisExtent: 240,
                      mainAxisExtent:
                          176 +
                          (all.hasSeveralProfiles ? 26 : 0) +
                          (scale - 1) * 150,
                      mainAxisSpacing: 8,
                      crossAxisSpacing: 8,
                    ),
                    delegate: SliverChildBuilderDelegate(
                      (context, i) => MedicationTile(med: running[i + 1]),
                      childCount: running.length - 1,
                    ),
                  ),
                ),
              ],
            ],
            gutterBox(
              Padding(
                padding: const EdgeInsets.only(top: 24),
                child: Text(
                  s.t('notice'),
                  textAlign: TextAlign.center,
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: theme.colorScheme.onSurfaceVariant,
                  ),
                ),
              ),
            ),
          ],
        );
      },
    );
  }
}
