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
              onPressed: () => Navigator.of(context).push(
                MaterialPageRoute<void>(
                  fullscreenDialog: true,
                  builder: (_) => const MedicationFormScreen(),
                ),
              ),
              child: const Icon(Icons.add_rounded, size: 28),
            )
          : null,
      bottomNavigationBar: NavigationBar(
        selectedIndex: _tab,
        onDestinationSelected: (i) => setState(() => _tab = i),
        destinations: [
          NavigationDestination(
            icon: const Icon(Icons.medication_outlined),
            selectedIcon: const Icon(Icons.medication_rounded),
            label: s.t('tab_meds'),
          ),
          NavigationDestination(
            icon: const Icon(Icons.history_rounded),
            selectedIcon: const Icon(Icons.history_rounded),
            label: s.t('tab_history'),
          ),
          NavigationDestination(
            icon: const Icon(Icons.inventory_2_outlined),
            selectedIcon: const Icon(Icons.inventory_2_rounded),
            label: s.t('tab_archive'),
          ),
          NavigationDestination(
            icon: const Icon(Icons.settings_outlined),
            selectedIcon: const Icon(Icons.settings_rounded),
            label: s.t('tab_settings'),
          ),
        ],
      ),
    );
  }
}
