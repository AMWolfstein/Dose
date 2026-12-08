import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../core/format.dart';
import '../core/providers.dart';
import '../core/updater.dart';
import '../features/archive/archive_screen.dart';
import '../features/history/history_screen.dart';
import '../features/medications/medication_form_screen.dart';
import '../features/medications/medications_screen.dart';
import '../features/settings/settings_screen.dart';
import '../l10n/s.dart';

/// Root: four destinations in a Material 3 navigation bar and a "+" button on the first one.
class AppShell extends ConsumerStatefulWidget {
  const AppShell({super.key});

  @override
  ConsumerState<AppShell> createState() => _AppShellState();
}

class _AppShellState extends ConsumerState<AppShell> {
  int _tab = 0;

  // Only the visible tab is built, so hidden tabs never rebuild on the per-second countdown.
  // Each tab keeps its scroll position through its PageStorageKey.
  static const _tabs = <Widget>[
    MedicationsTab(),
    HistoryTab(),
    ArchiveTab(),
    SettingsTab(),
  ];

  Future<void> _announce(UpdateState state) async {
    final release = state.release;
    if (release == null || !mounted) return;
    final s = S.of(context);
    final ready = state.phase == UpdatePhase.ready;
    final v = Fmt(s, ref.read(clockProvider)()).digits(release.version);
    final controller = ref.read(updateProvider.notifier);
    final go = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        icon: const Icon(Icons.system_update_rounded),
        title: Text(s.t('upd_dialog_title')),
        content: Text(s.t(ready ? 'upd_ready' : 'upd_available', {'v': v})),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: Text(s.t('upd_later')),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: Text(s.t(ready ? 'upd_install' : 'upd_download')),
          ),
        ],
      ),
    );
    if (go != true) return;
    if (ready) {
      await controller.install();
    } else {
      await controller.downloadNow();
    }
  }

  @override
  Widget build(BuildContext context) {
    final s = S.of(context);
    ref.listen<UpdateState>(updateProvider, (prev, next) {
      if (next.announce && !(prev?.announce ?? false)) _announce(next);
    });
    return Scaffold(
      body: KeyedSubtree(key: ValueKey(_tab), child: _tabs[_tab]),
      floatingActionButton: _tab == 0
          ? FloatingActionButton(
              tooltip: s.t('add_medication'),
              onPressed: () => showMedicationForm(context),
              child: const Icon(Icons.add_rounded, size: 28),
            )
          : null,
      bottomNavigationBar: _TabBar(
        selected: _tab,
        onSelected: (i) => setState(() => _tab = i),
        items: [
          (
            Icons.medication_outlined,
            Icons.medication_rounded,
            s.t('tab_meds'),
          ),
          (Icons.history_rounded, Icons.history_rounded, s.t('tab_history')),
          (
            Icons.inventory_2_outlined,
            Icons.inventory_2_rounded,
            s.t('tab_archive'),
          ),
          (
            Icons.settings_outlined,
            Icons.settings_rounded,
            s.t('tab_settings'),
          ),
        ],
      ),
    );
  }
}

/// iOS-style tab bar: a hairline on top, an icon above a small label, and the selected tab
/// simply tinted (outlined icon when idle, filled when selected). No indicator pill.
class _TabBar extends StatelessWidget {
  const _TabBar({
    required this.selected,
    required this.onSelected,
    required this.items,
  });

  final int selected;
  final ValueChanged<int> onSelected;
  final List<(IconData, IconData, String)> items;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    return DecoratedBox(
      decoration: BoxDecoration(
        color: scheme.surface.withValues(alpha: 0.97),
        border: Border(
          top: BorderSide(color: scheme.outlineVariant, width: 0.5),
        ),
      ),
      child: SafeArea(
        top: false,
        // Like iOS, tab labels grow only a little with the text size so the bar stays compact.
        child: MediaQuery.withClampedTextScaling(
          maxScaleFactor: 1.3,
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: 56),
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 4),
              child: Row(
                children: [
                  for (var i = 0; i < items.length; i++)
                    Expanded(
                      child: Semantics(
                        button: true,
                        selected: i == selected,
                        child: InkResponse(
                          onTap: () => onSelected(i),
                          radius: 36,
                          child: Column(
                            mainAxisSize: MainAxisSize.min,
                            mainAxisAlignment: MainAxisAlignment.center,
                            children: [
                              Icon(
                                i == selected ? items[i].$2 : items[i].$1,
                                size: 26,
                                color: i == selected
                                    ? scheme.primary
                                    : scheme.onSurfaceVariant,
                              ),
                              const SizedBox(height: 2),
                              Text(
                                items[i].$3,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: theme.textTheme.labelSmall?.copyWith(
                                  fontWeight: i == selected
                                      ? FontWeight.w700
                                      : FontWeight.w500,
                                  color: i == selected
                                      ? scheme.primary
                                      : scheme.onSurfaceVariant,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
