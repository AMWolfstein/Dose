import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/models.dart';
import '../../l10n/s.dart';
import '../../core/providers.dart';
import '../../ui/profiles.dart';
import '../../ui/widgets.dart';
import '../medications/medication_cards.dart';

/// Paused, archived and completed medications. Details offer resume, restart and delete.
class ArchiveTab extends ConsumerWidget {
  const ArchiveTab({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final s = S.of(context);

    return SnapshotGate(
      builder: (context, all) {
        final data = all.forProfile(ref.watch(viewProfileProvider));
        List<Medication> of(DisplayStatus status) => [
          for (final m in data.inactive)
            if (m.display == status) m,
        ];
        final sections = [
          (
            s.t('section_paused'),
            s.t('status_paused'),
            of(DisplayStatus.paused),
          ),
          (
            s.t('section_completed'),
            s.t('status_completed'),
            of(DisplayStatus.completed),
          ),
          (
            s.t('section_archived'),
            s.t('status_archived'),
            of(DisplayStatus.archived),
          ),
        ];

        return TabPage(
          title: s.t('tab_archive'),
          slivers: [
            SliverToBoxAdapter(
              child: ViewProfileSwitcher(profiles: all.profiles),
            ),
            if (data.inactive.isEmpty)
              SliverToBoxAdapter(
                child: EmptyState(
                  icon: Icons.inventory_2_rounded,
                  title: s.t('archive_empty_title'),
                  body: s.t('archive_empty_body'),
                ),
              ),
            for (final (header, label, meds) in sections)
              if (meds.isNotEmpty) ...[
                gutterBox(SectionLabel(header)),
                Gutter(
                  sliver: SliverToBoxAdapter(
                    child: TileGroup(
                      children: [
                        for (final m in meds)
                          InactiveMedicationRow(med: m, statusLabel: label),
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
