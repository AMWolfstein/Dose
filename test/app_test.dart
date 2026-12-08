import 'package:dose/core/updater.dart';
import 'package:dose/app/app.dart';
import 'package:dose/app/shell.dart';
import 'package:dose/features/medications/medication_details_screen.dart';
import 'package:dose/core/models.dart';
import 'package:dose/core/providers.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';

import 'support/fake_backend.dart';

final nowMs = DateTime(2026, 3, 10, 12, 0).millisecondsSinceEpoch;
const hour = 3600000;
const minute = 60000;

Future<void> pumpApp(
  WidgetTester tester,
  FakeBackend backend, {
  int? at,
}) async {
  tester.view.physicalSize = const Size(1080, 2400);
  tester.view.devicePixelRatio = 3;
  addTearDown(tester.view.reset);
  final clock = at ?? nowMs;
  backend.nowMs = clock;
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        backendProvider.overrideWithValue(backend),
        updateBackendProvider.overrideWithValue(FakeUpdateBackend()),
        clockProvider.overrideWithValue(() => clock),
        tickProvider.overrideWith((ref) => Stream<int>.value(clock)),
      ],
      child: const DoseApp(),
    ),
  );
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 400));
}

/// Taps a text. With [last], taps the match lowest on screen, which is the tab bar label
/// (tab names also appear in the app bar title).
Future<void> tapText(
  WidgetTester tester,
  String text, {
  bool last = false,
}) async {
  final matches = find.text(text);
  var target = matches.first;
  if (last) {
    var bestY = -1.0;
    for (var i = 0; i < matches.evaluate().length; i++) {
      final candidate = matches.at(i);
      final y = tester.getCenter(candidate).dy;
      if (y > bestY) {
        bestY = y;
        target = candidate;
      }
    }
  }
  await tester.tap(target, warnIfMissed: false);
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 400));
}

void main() {
  setUpAll(() async {
    await initializeDateFormatting('en');
    await initializeDateFormatting('ar');
  });

  testWidgets('empty state explains what to do', (tester) async {
    await pumpApp(tester, FakeBackend());
    expect(find.text('No medications yet'), findsOneWidget);
    expect(
      find.textContaining('Follow the instructions given by your doctor'),
      findsOneWidget,
    );
    for (final tab in ['Meds', 'History', 'Archive', 'Settings']) {
      expect(find.text(tab), findsWidgets, reason: tab);
    }
  });

  testWidgets('hero card shows the live countdown to the next dose', (
    tester,
  ) async {
    final due = nowMs + 2 * hour + 5 * minute + 9000;
    final backend = FakeBackend(
      medications: [testMed(latestTakenAt: due - 8 * hour, nextDueAt: due)],
    );
    await pumpApp(tester, backend);
    expect(find.text('Amoxicillin'), findsOneWidget);
    expect(find.text('Due in'), findsWidgets);
    expect(find.text('02:05:09'), findsOneWidget);
    expect(find.text('Taken'), findsOneWidget);
    expect(find.text('NEXT DOSE'), findsWidgets);
  });

  testWidgets('an overdue dose is labelled and is not auto-advanced', (
    tester,
  ) async {
    final due = nowMs - 5 * minute;
    final backend = FakeBackend(
      medications: [testMed(latestTakenAt: due - 8 * hour, nextDueAt: due)],
    );
    await pumpApp(tester, backend);
    expect(find.text('Overdue by'), findsWidgets);
    expect(find.text('00:05:00'), findsOneWidget);
  });

  testWidgets('a planned first dose is labelled as planned', (tester) async {
    final backend = FakeBackend(
      medications: [testMed(planDueAt: nowMs + 3 * hour)],
    );
    await pumpApp(tester, backend);
    expect(find.textContaining('Planned first dose'), findsOneWidget);
    expect(find.text('03:00:00'), findsOneWidget);
  });

  testWidgets(
    'other running medications are listed after the hero, soonest first',
    (tester) async {
      final backend = FakeBackend(
        medications: [
          testMed(
            id: 1,
            name: 'Later',
            nextDueAt: nowMs + 5 * hour,
            latestTakenAt: nowMs - 3 * hour,
          ),
          testMed(
            id: 2,
            name: 'Sooner',
            nextDueAt: nowMs + hour,
            latestTakenAt: nowMs - 7 * hour,
          ),
        ],
      );
      await pumpApp(tester, backend);
      final sooner = tester.getTopLeft(find.text('Sooner')).dy;
      final later = tester.getTopLeft(find.text('Later')).dy;
      expect(sooner, lessThan(later));
      expect(find.text('OTHER MEDICATIONS'), findsOneWidget);
    },
  );

  testWidgets('tapping Taken records the dose and restarts the interval', (
    tester,
  ) async {
    final due = nowMs - minute;
    final backend = FakeBackend(
      medications: [testMed(latestTakenAt: due - 8 * hour, nextDueAt: due)],
    );
    await pumpApp(tester, backend);
    await tapText(tester, 'Taken');
    expect(backend.calls, contains('log:plain'));
    expect(find.text('08:00:00'), findsOneWidget);
    expect(find.text('Dose recorded'), findsOneWidget);
    await tester.pump(const Duration(seconds: 3));
  });

  testWidgets('an unusually early dose asks for confirmation first', (
    tester,
  ) async {
    final backend = FakeBackend(
      medications: [
        testMed(latestTakenAt: nowMs - hour, nextDueAt: nowMs + 7 * hour),
      ],
    )..requireEarlyConfirmation = true;
    await pumpApp(tester, backend);
    await tapText(tester, 'Taken');
    expect(find.text('Taking this dose early?'), findsOneWidget);
    expect(backend.calls.where((c) => c.startsWith('log')), isEmpty);
    await tapText(tester, 'Record dose');
    expect(backend.calls, contains('log:confirmed'));
    await tester.pump(const Duration(seconds: 3));
  });

  testWidgets('cancelling the early-dose confirmation records nothing', (
    tester,
  ) async {
    final backend = FakeBackend(
      medications: [
        testMed(latestTakenAt: nowMs - hour, nextDueAt: nowMs + 7 * hour),
      ],
    )..requireEarlyConfirmation = true;
    await pumpApp(tester, backend);
    await tapText(tester, 'Taken');
    await tapText(tester, 'Cancel');
    expect(backend.doses, isEmpty);
  });

  testWidgets('navigation bar switches between the four tabs', (tester) async {
    await pumpApp(tester, FakeBackend());
    await tapText(tester, 'History', last: true);
    expect(find.text('No doses recorded'), findsOneWidget);
    await tapText(tester, 'Archive', last: true);
    expect(find.text('Nothing archived'), findsOneWidget);
    await tapText(tester, 'Settings', last: true);
    expect(find.text('APPEARANCE'), findsOneWidget);
    await tapText(tester, 'Meds', last: true);
    expect(find.text('No medications yet'), findsOneWidget);
  });

  testWidgets('history lists doses newest first with the medication name', (
    tester,
  ) async {
    final backend = FakeBackend(
      medications: [testMed(latestTakenAt: nowMs - hour)],
      doses: [
        DoseRecord(
          id: 1,
          medicationId: 1,
          takenAt: nowMs - 9 * hour,
          source: 'APP',
        ),
        DoseRecord(
          id: 2,
          medicationId: 1,
          takenAt: nowMs - hour,
          source: 'NOTIFICATION',
        ),
      ],
    );
    await pumpApp(tester, backend);
    await tapText(tester, 'History', last: true);
    expect(find.text('TODAY'), findsOneWidget);
    expect(find.text('From a notification'), findsOneWidget);
    final recent = tester.getTopLeft(find.text('From a notification')).dy;
    final older = tester.getTopLeft(find.text('In the app')).dy;
    expect(recent, lessThan(older));
  });

  testWidgets('archive groups paused and completed medications', (
    tester,
  ) async {
    final backend = FakeBackend(
      medications: [
        testMed(
          id: 1,
          name: 'PausedMed',
          status: MedStatus.paused,
          nextDueAt: nowMs + hour,
          latestTakenAt: nowMs - hour,
        ),
        testMed(
          id: 2,
          name: 'DoneMed',
          completed: true,
          endAt: nowMs - hour,
          nextDueAt: nowMs + hour,
          latestTakenAt: nowMs - hour,
        ),
      ],
    );
    await pumpApp(tester, backend);
    await tapText(tester, 'Archive', last: true);
    expect(find.text('PausedMed'), findsOneWidget);
    expect(find.text('DoneMed'), findsOneWidget);
    expect(find.text('Completed'), findsWidgets);
  });

  for (final theme in ['light', 'dark']) {
    testWidgets('every screen renders in the $theme theme without errors', (
      tester,
    ) async {
      final due = nowMs + 2 * hour;
      final backend = FakeBackend(
        settings: AppSettings(theme: theme),
        medications: [testMed(latestTakenAt: due - 8 * hour, nextDueAt: due)],
      );
      await pumpApp(tester, backend);
      for (final tab in ['History', 'Archive', 'Settings', 'Meds']) {
        await tapText(tester, tab, last: true);
        expect(tester.takeException(), isNull, reason: tab);
      }
      await tapText(tester, 'Amoxicillin');
      expect(tester.takeException(), isNull, reason: 'details');
    });
  }

  testWidgets('the add button is a plain plus', (tester) async {
    await pumpApp(tester, FakeBackend());
    final fab = find.byType(FloatingActionButton);
    expect(fab, findsOneWidget);
    expect(find.descendant(of: fab, matching: find.byType(Text)), findsNothing);
  });

  testWidgets('dark theme setting applies immediately', (tester) async {
    final backend = FakeBackend(settings: const AppSettings(theme: 'dark'));
    await pumpApp(tester, backend);
    expect(
      Theme.of(tester.element(find.byType(AppShell))).brightness,
      Brightness.dark,
    );
  });

  testWidgets('Arabic setting switches to RTL with Arabic text and digits', (
    tester,
  ) async {
    final due = nowMs + 2 * hour + 5 * minute + 9000;
    final backend = FakeBackend(
      settings: const AppSettings(language: 'ar'),
      medications: [testMed(latestTakenAt: due - 8 * hour, nextDueAt: due)],
    );
    await pumpApp(tester, backend);
    expect(
      Directionality.of(tester.element(find.byType(AppShell))),
      TextDirection.rtl,
    );
    expect(find.text('الأدوية'), findsWidgets);
    expect(find.text('٠٢:٠٥:٠٩'), findsOneWidget);
    expect(find.text('تم تناولها'), findsOneWidget);
  });

  testWidgets('large text scale does not overflow the hero card', (
    tester,
  ) async {
    tester.platformDispatcher.textScaleFactorTestValue = 2.0;
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    final due = nowMs + 2 * hour;
    final backend = FakeBackend(
      medications: [testMed(latestTakenAt: due - 8 * hour, nextDueAt: due)],
    );
    await pumpApp(tester, backend);
    expect(tester.takeException(), isNull);
  });

  testWidgets('large text scale does not overflow any screen', (tester) async {
    tester.platformDispatcher.textScaleFactorTestValue = 2.0;
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    final due = nowMs + 2 * hour;
    final backend = FakeBackend(
      medications: [
        testMed(latestTakenAt: due - 8 * hour, nextDueAt: due),
        testMed(
          id: 2,
          name: 'Second medication with a long name',
          nextDueAt: due + hour,
          latestTakenAt: due - 7 * hour,
        ),
      ],
      doses: [
        DoseRecord(
          id: 1,
          medicationId: 1,
          takenAt: nowMs - hour,
          source: 'WIDGET',
        ),
      ],
    );
    await pumpApp(tester, backend);
    for (final tab in ['History', 'Archive', 'Settings']) {
      await tapText(tester, tab, last: true);
      expect(tester.takeException(), isNull, reason: tab);
    }
    await tapText(tester, 'Meds', last: true);
    await tester.ensureVisible(find.text('Amoxicillin').first);
    await tester.pump();
    await tapText(tester, 'Amoxicillin');
    expect(find.byType(MedicationDetailsScreen), findsOneWidget);
    expect(tester.takeException(), isNull, reason: 'details');
    Navigator.of(tester.element(find.byType(AppShell))).pop();
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    await tester.tap(find.byType(FloatingActionButton), warnIfMissed: false);
    await tester.pump(const Duration(milliseconds: 600));
    expect(tester.takeException(), isNull, reason: 'form');
  });

  testWidgets('saving an empty form shows a field error and creates nothing', (
    tester,
  ) async {
    final backend = FakeBackend();
    await pumpApp(tester, backend);
    await tester.tap(find.byType(FloatingActionButton), warnIfMissed: false);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));
    expect(find.text('New medication'), findsOneWidget);
    await tester.tap(find.text('Save').last);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.text('Enter a name.'), findsOneWidget);
    expect(backend.calls, isNot(contains('create')));
  });

  testWidgets('details screen pauses a medication after confirmation', (
    tester,
  ) async {
    final backend = FakeBackend(
      medications: [
        testMed(latestTakenAt: nowMs - hour, nextDueAt: nowMs + 7 * hour),
      ],
    );
    await pumpApp(tester, backend);
    await tapText(tester, 'Amoxicillin');
    expect(
      find.text('Medication'),
      findsNothing,
    ); // title is the medication name
    await tester.scrollUntilVisible(
      find.text('Pause'),
      300,
      scrollable: find.byType(Scrollable).first,
    );
    expect(find.text('Pause'), findsOneWidget);
    await tapText(tester, 'Pause');
    expect(find.textContaining('Pause Amoxicillin?'), findsOneWidget);
    await tester.tap(
      find.descendant(
        of: find.byType(AlertDialog),
        matching: find.text('Pause'),
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    expect(backend.calls, contains('pause'));
  });

  group('profiles', () {
    const sara = Profile(id: 2, name: 'Sara', color: 3);
    const me = Profile(id: 1, name: '', color: 0);

    FakeBackend twoPeople() => FakeBackend(
      profiles: const [me, sara],
      medications: [
        testMed(
          id: 1,
          name: 'Metformin',
          nextDueAt: nowMs + hour,
          latestTakenAt: nowMs - 7 * hour,
        ),
        testMed(
          id: 2,
          name: 'Syrup',
          profileId: 2,
          nextDueAt: nowMs + 3 * hour,
          latestTakenAt: nowMs - 5 * hour,
        ),
      ],
      doses: [
        DoseRecord(
          id: 1,
          medicationId: 1,
          takenAt: nowMs - 7 * hour,
          source: 'APP',
        ),
        DoseRecord(
          id: 2,
          medicationId: 2,
          takenAt: nowMs - 5 * hour,
          source: 'NOTIFICATION',
        ),
      ],
    );

    testWidgets('a single profile shows no owner names or filters', (
      tester,
    ) async {
      final backend = FakeBackend(
        medications: [testMed(nextDueAt: nowMs + hour)],
      );
      await pumpApp(tester, backend);
      expect(find.text('Me'), findsNothing);
      expect(find.byType(ChoiceChip), findsNothing);
    });

    testWidgets('Meds lists everyone with owner names and can filter', (
      tester,
    ) async {
      await pumpApp(tester, twoPeople());
      expect(find.text('Metformin'), findsWidgets);
      expect(find.text('Syrup'), findsWidgets);
      expect(find.text('Sara'), findsWidgets);
      expect(find.text('Me'), findsWidgets);

      await tester.tap(find.widgetWithText(ChoiceChip, 'Sara'));
      await tester.pump(const Duration(milliseconds: 400));
      expect(find.text('Syrup'), findsWidgets);
      expect(find.text('Metformin'), findsNothing);
    });

    testWidgets('History shows one profile at a time, never combined', (
      tester,
    ) async {
      await pumpApp(tester, twoPeople());
      await tapText(tester, 'History', last: true);
      // First profile by default: only its dose (from the app) is listed.
      expect(find.text('In the app'), findsOneWidget);
      expect(find.text('From a notification'), findsNothing);

      await tester.tap(find.widgetWithText(ChoiceChip, 'Sara'));
      await tester.pump(const Duration(milliseconds: 400));
      expect(find.text('From a notification'), findsOneWidget);
      expect(find.text('In the app'), findsNothing);
    });

    testWidgets('Archive is per profile too', (tester) async {
      final backend = FakeBackend(
        profiles: const [me, sara],
        medications: [
          testMed(id: 1, name: 'Mine', status: MedStatus.paused),
          testMed(id: 2, name: 'Hers', status: MedStatus.paused, profileId: 2),
        ],
      );
      await pumpApp(tester, backend);
      await tapText(tester, 'Archive', last: true);
      expect(find.text('Mine'), findsOneWidget);
      expect(find.text('Hers'), findsNothing);
      await tester.tap(find.widgetWithText(ChoiceChip, 'Sara'));
      await tester.pump(const Duration(milliseconds: 400));
      expect(find.text('Hers'), findsOneWidget);
    });

    testWidgets('a new medication is saved for the chosen profile', (
      tester,
    ) async {
      final backend = twoPeople();
      await pumpApp(tester, backend);
      await tester.tap(find.byType(FloatingActionButton), warnIfMissed: false);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));
      await tester.tap(find.widgetWithText(ChoiceChip, 'Sara').last);
      await tester.pump();
      await tester.enterText(find.byType(TextField).first, 'Vitamin');
      await tester.pump();
      await tester.tap(find.text('Save').last);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));
      expect(backend.calls, contains('create'));
      expect(backend.medications.last.profileId, 2);
    });

    testWidgets('Settings adds a profile', (tester) async {
      final backend = FakeBackend();
      await pumpApp(tester, backend);
      await tapText(tester, 'Settings', last: true);
      await tester.scrollUntilVisible(
        find.text('Add profile'),
        200,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.tap(find.text('Add profile'));
      await tester.pump();
      await tester.pump(const Duration(seconds: 1));
      await tester.enterText(find.byType(TextField).last, 'Layla');
      await tester.pump();
      await tester.tap(find.text('Save').last);
      await tester.pump(const Duration(milliseconds: 500));
      expect(backend.calls, contains('createProfile'));
      expect(backend.profiles.map((p) => p.name), contains('Layla'));
    });
  });

  testWidgets('swiping a medication row toward the end logs a dose', (
    tester,
  ) async {
    final backend = FakeBackend(
      medications: [
        testMed(
          id: 1,
          name: 'Soon',
          nextDueAt: nowMs + hour,
          latestTakenAt: nowMs - 7 * hour,
        ),
        testMed(
          id: 2,
          name: 'Later',
          nextDueAt: nowMs + 4 * hour,
          latestTakenAt: nowMs - 4 * hour,
        ),
      ],
    );
    await pumpApp(tester, backend);
    await tester.fling(find.text('Later'), const Offset(300, 0), 1500);
    await tester.pumpAndSettle();
    expect(backend.calls.where((c) => c.startsWith('log:')), hasLength(1));
    // The row is still there; its countdown simply restarts.
    expect(find.text('Later'), findsOneWidget);
  });

  group('alarm tones', () {
    testWidgets('Settings picks the app-wide alarm tone', (tester) async {
      final backend = FakeBackend()
        ..nextTone = const ToneChoice('content://media/42', 'Bell');
      await pumpApp(tester, backend);
      await tapText(tester, 'Settings', last: true);
      await tester.scrollUntilVisible(
        find.text('Alarm tone'),
        200,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.ensureVisible(find.text('Alarm tone'));
      await tester.pump();
      expect(find.text('System default'), findsOneWidget);
      await tester.tap(find.text('Alarm tone'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
      expect(backend.calls, contains('pickTone'));
      expect(
        (await backend.snapshot()).settings.alarmTone,
        'content://media/42',
      );
    });

    testWidgets('a cancelled picker changes nothing', (tester) async {
      final backend = FakeBackend();
      await pumpApp(tester, backend);
      await tapText(tester, 'Settings', last: true);
      await tester.scrollUntilVisible(
        find.text('Alarm tone'),
        200,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.ensureVisible(find.text('Alarm tone'));
      await tester.pump();
      await tester.tap(find.text('Alarm tone'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
      expect(backend.calls, contains('pickTone'));
      expect((await backend.snapshot()).settings.alarmTone, 'default');
    });

    testWidgets('a profile can have its own tone and go back to the app tone', (
      tester,
    ) async {
      final backend = FakeBackend(
        profiles: const [
          Profile(id: 1, name: '', color: 0),
          Profile(id: 2, name: 'Sara', color: 3),
        ],
      )..nextTone = const ToneChoice('content://media/7', 'Chime');
      await pumpApp(tester, backend);
      await tapText(tester, 'Settings', last: true);
      await tester.tap(find.text('Sara'));
      await tester.pump();
      await tester.pump(const Duration(seconds: 1));
      expect(find.text('Same as the app tone'), findsOneWidget);
      await tester.tap(find.text('Same as the app tone'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
      expect(find.text('Chime'), findsOneWidget);
      await tester.tap(find.text('Save').last);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));
      expect(backend.profiles.last.tone, 'content://media/7');

      await tester.tap(find.text('Sara'));
      await tester.pump();
      await tester.pump(const Duration(seconds: 1));
      await tester.tap(find.text('Use the app tone'));
      await tester.pump();
      await tester.tap(find.text('Save').last);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));
      expect(backend.profiles.last.tone, isNull);
    });
  });
}
