import 'package:dynamic_color/dynamic_color.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../core/providers.dart';
import '../core/updater.dart';
import '../l10n/s.dart';
import '../ui/theme.dart';
import 'shell.dart';

class DoseApp extends ConsumerStatefulWidget {
  const DoseApp({super.key});

  @override
  ConsumerState<DoseApp> createState() => _DoseAppState();
}

class _DoseAppState extends ConsumerState<DoseApp> with WidgetsBindingObserver {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    // Automatic update check (throttled natively-side by the last check time).
    WidgetsBinding.instance.addPostFrameCallback(
      (_) => ref.read(updateProvider.notifier).autoCheck(),
    );
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    // Doses can be logged from notifications and widgets, and the clock or time zone can
    // change while the app is in the background. Re-sync on return.
    if (state == AppLifecycleState.resumed) {
      ref.read(snapshotProvider.notifier).reconcileAndRefresh();
      ref.read(updateProvider.notifier).autoCheck();
    }
  }

  static ColorScheme _fallback(Brightness brightness) => ColorScheme.fromSeed(
    seedColor: seedColor,
    brightness: brightness,
    dynamicSchemeVariant: DynamicSchemeVariant.expressive,
  );

  @override
  Widget build(BuildContext context) {
    final settings = ref.watch(settingsProvider);
    final mode = switch (settings.theme) {
      'light' => ThemeMode.light,
      'dark' => ThemeMode.dark,
      _ => ThemeMode.system,
    };
    final locale = switch (settings.language) {
      'en' => const Locale('en'),
      'ar' => const Locale('ar'),
      _ => null,
    };

    return DynamicColorBuilder(
      builder: (lightDynamic, darkDynamic) => MaterialApp(
        debugShowCheckedModeBanner: false,
        onGenerateTitle: (context) => S.of(context).t('app_name'),
        locale: locale,
        supportedLocales: S.supportedLocales,
        localizationsDelegates: [
          S.delegate,
          ...GlobalMaterialLocalizations.delegates,
        ],
        themeMode: mode,
        theme: buildTheme(lightDynamic ?? _fallback(Brightness.light)),
        darkTheme: buildTheme(darkDynamic ?? _fallback(Brightness.dark)),
        home: const AppShell(),
      ),
    );
  }
}
