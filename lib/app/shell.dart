import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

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

  @override
  Widget build(BuildContext context) {
    final s = S.of(context);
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
