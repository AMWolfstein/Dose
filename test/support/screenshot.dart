import 'dart:io';
import 'dart:ui' as ui;

import 'package:dose/core/updater.dart';
import 'package:dose/app/app.dart';
import 'package:dose/core/providers.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:dose/core/models.dart';

import 'fake_backend.dart';

/// Screenshots are produced only when DOSE_SCREENSHOTS=1, so normal test runs stay fast and do
/// not depend on rendering details. They are host renders of the real widget tree with the
/// fallback colour scheme (no wallpaper colours), not captures from a phone.
bool get screenshotsEnabled => Platform.environment['DOSE_SCREENSHOTS'] == '1';

Future<void> loadFont(List<String> families, String path) async {
  final bytes = File(path).readAsBytesSync();
  for (final family in families) {
    final loader = FontLoader(family)
      ..addFont(Future.value(ByteData.sublistView(Uint8List.fromList(bytes))));
    await loader.load();
  }
}

/// Loads the bundled fonts and the Material icon font, which the test engine does not do for
/// package assets.
Future<void> loadAppFonts() async {
  for (final w in [400, 500, 600, 700]) {
    await loadFont(['Google Sans Flex'], 'assets/fonts/GoogleSansFlex-$w.ttf');
    await loadFont(['Noto Sans Arabic'], 'assets/fonts/NotoSansArabic-$w.ttf');
  }
  final flutterRoot =
      Platform.environment['FLUTTER_ROOT'] ?? '/root/tools/flutter';
  final font = File(
    '$flutterRoot/bin/cache/artifacts/material_fonts/MaterialIcons-Regular.otf',
  );
  if (font.existsSync()) {
    await loadFont(['MaterialIcons'], font.path);
  }
}

Future<void> shoot(
  WidgetTester tester,
  FakeBackend backend, {
  required String name,
  required int nowMs,
  Future<void> Function(WidgetTester tester)? before,
}) async {
  tester.view.physicalSize = const Size(1080, 2340);
  tester.view.devicePixelRatio = 3;
  addTearDown(tester.view.reset);
  backend.nowMs = nowMs;
  final key = GlobalKey();
  await tester.pumpWidget(
    RepaintBoundary(
      key: key,
      child: ProviderScope(
        overrides: [
          backendProvider.overrideWithValue(backend),
          updateBackendProvider.overrideWithValue(FakeUpdateBackend()),
          clockProvider.overrideWithValue(() => nowMs),
          tickProvider.overrideWith((ref) => Stream<int>.value(nowMs)),
        ],
        child: const DoseApp(),
      ),
    ),
  );
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 500));
  await tester.pump(const Duration(seconds: 2));
  if (before != null) await before(tester);
  await tester.pump(const Duration(seconds: 1));
  await tester.runAsync(() async {
    final boundary =
        key.currentContext!.findRenderObject()! as RenderRepaintBoundary;
    final image = await boundary.toImage(pixelRatio: 1);
    final data = await image.toByteData(format: ui.ImageByteFormat.png);
    final file = File('docs/screenshots/$name.png')
      ..createSync(recursive: true);
    file.writeAsBytesSync(data!.buffer.asUint8List());
  });
}

/// A realistic dataset: one medication due soon, one later, one paused.
FakeBackend sampleBackend(int now, {required settings}) {
  const hour = 3600000;
  const minute = 60000;
  return FakeBackend(
    settings: settings,
    medications: [
      testMed(
        id: 1,
        name: 'Amoxicillin',
        dosage: '500 mg',
        latestTakenAt: now - 6 * hour + 5 * minute,
        intervalMinutes: 480,
      ),
      testMed(
        id: 2,
        name: 'Vitamin D',
        dosage: '1000 IU',
        intervalMinutes: 1440,
        latestTakenAt: now - 14 * hour,
      ),
      testMed(
        id: 3,
        name: 'Metformin',
        dosage: '850 mg',
        intervalMinutes: 720,
        latestTakenAt: now - 12 * hour - 10 * minute,
      ),
      testMed(
        id: 4,
        name: 'Ibuprofen',
        dosage: '400 mg',
        intervalMinutes: 360,
        latestTakenAt: now - 20 * hour,
        status: MedStatus.paused,
      ),
    ],
    doses: [
      for (var i = 0; i < 6; i++)
        DoseRecord(
          id: i + 1,
          medicationId: 1 + i % 3,
          takenAt: now - (i + 1) * 5 * hour,
          source: i == 2 ? 'NOTIFICATION' : 'APP',
        ),
    ],
  );
}
