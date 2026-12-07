import 'package:dose/core/providers.dart';
import 'package:dose/core/updater.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support/fake_backend.dart';

UpdateInfo release(String tag) => UpdateInfo(
  tag: tag,
  name: tag,
  notes: '',
  apkUrl: 'https://github.com/AMWolfstein/Dose/releases/download/$tag/dose.apk',
);

ProviderContainer containerFor(FakeUpdateBackend backend) {
  final c = ProviderContainer(
    overrides: [
      updateBackendProvider.overrideWithValue(backend),
      clockProvider.overrideWithValue(
        () => DateTime.now().millisecondsSinceEpoch,
      ),
    ],
  );
  addTearDown(c.dispose);
  return c;
}

void main() {
  group('compareVersions', () {
    test('compares numerically, not as text', () {
      expect(compareVersions('1.10.0', '1.9.2'), greaterThan(0));
      expect(compareVersions('v2.0', '1.9.9'), greaterThan(0));
      expect(compareVersions('1.0.0', '1.0.0'), 0);
      expect(compareVersions('1.0', '1.0.0'), 0);
      expect(compareVersions('1.0.1', '1.1.0'), lessThan(0));
    });

    test('ignores a leading v and suffixes', () {
      expect(compareVersions('v1.2.0-beta', '1.2.0'), 0);
      expect(compareVersions('V1.2.1', 'v1.2.0'), greaterThan(0));
    });
  });

  group('UpdateController', () {
    test(
      'automatic run downloads a newer release and announces it once',
      () async {
        final backend = FakeUpdateBackend(latest: release('v1.1.0'));
        final c = containerFor(backend);
        final seen = <UpdateState>[];
        c.listen(updateProvider, (_, next) => seen.add(next));

        await c.read(updateProvider.notifier).autoCheck();

        final state = c.read(updateProvider);
        expect(state.phase, UpdatePhase.ready);
        expect(backend.calls, ['fetch', 'download']);
        expect(seen.where((s) => s.announce), hasLength(1));
      },
    );

    test('is throttled after a recent check', () async {
      final backend = FakeUpdateBackend(latest: release('v1.1.0'))
        ..lastCheckAt = DateTime.now().millisecondsSinceEpoch;
      final c = containerFor(backend);
      await c.read(updateProvider.notifier).autoCheck();
      expect(backend.calls, isEmpty);
      expect(c.read(updateProvider).phase, UpdatePhase.idle);
    });

    test('does nothing when automatic updates are off', () async {
      final backend = FakeUpdateBackend(
        latest: release('v1.1.0'),
        autoUpdate: false,
      );
      final c = containerFor(backend);
      await c.read(updateProvider.notifier).autoCheck();
      expect(backend.calls, isEmpty);
    });

    test('on a metered network it reports but does not download', () async {
      final backend = FakeUpdateBackend(
        latest: release('v1.1.0'),
        metered: true,
      );
      final c = containerFor(backend);
      await c.read(updateProvider.notifier).autoCheck();
      expect(c.read(updateProvider).phase, UpdatePhase.available);
      expect(backend.calls, ['fetch']);
      await c.read(updateProvider.notifier).downloadNow();
      expect(c.read(updateProvider).phase, UpdatePhase.ready);
    });

    test('same or older release is up to date', () async {
      final backend = FakeUpdateBackend(latest: release('v1.0.0'));
      final c = containerFor(backend);
      await c.read(updateProvider.notifier).check();
      expect(c.read(updateProvider).phase, UpdatePhase.upToDate);
      expect(backend.calls, ['fetch']);
    });

    test('no release published is up to date', () async {
      final c = containerFor(FakeUpdateBackend());
      await c.read(updateProvider.notifier).check();
      expect(c.read(updateProvider).phase, UpdatePhase.upToDate);
    });

    test('manual check surfaces errors, automatic check stays quiet', () async {
      final c = containerFor(FakeUpdateBackend(failWith: 'network'));
      await c.read(updateProvider.notifier).autoCheck();
      expect(c.read(updateProvider).phase, UpdatePhase.idle);
      await c.read(updateProvider.notifier).check();
      expect(c.read(updateProvider).phase, UpdatePhase.error);
      expect(c.read(updateProvider).errorCode, 'network');
    });

    test(
      'install without the permission opens the settings page instead',
      () async {
        final backend = FakeUpdateBackend(
          latest: release('v1.1.0'),
          canInstall: false,
        );
        final c = containerFor(backend);
        await c.read(updateProvider.notifier).autoCheck();
        await c.read(updateProvider.notifier).install();
        expect(backend.calls, containsAll(['permission']));
        expect(backend.calls, isNot(contains('install')));
      },
    );

    test('install with the permission calls the installer', () async {
      final backend = FakeUpdateBackend(latest: release('v1.1.0'));
      final c = containerFor(backend);
      await c.read(updateProvider.notifier).autoCheck();
      await c.read(updateProvider.notifier).install();
      expect(backend.calls.last, 'install');
    });
  });
}
