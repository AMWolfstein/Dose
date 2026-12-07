import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'models.dart';
import 'providers.dart';

/// A published release that is available to install.
class UpdateInfo {
  const UpdateInfo({
    required this.tag,
    required this.name,
    required this.notes,
    required this.apkUrl,
    this.size,
  });

  final String tag;
  final String name;
  final String notes;
  final String? apkUrl;
  final int? size;

  /// "v1.2.0" -> "1.2.0".
  String get version => tag.startsWith(RegExp('[vV]')) ? tag.substring(1) : tag;
}

/// What the native side knows about this install.
class UpdaterInfo {
  const UpdaterInfo({
    required this.versionName,
    this.autoUpdate = true,
    this.canInstall = true,
    this.metered = false,
    this.lastCheckAt = 0,
    this.downloaded = false,
  });

  final String versionName;
  final bool autoUpdate;
  final bool canInstall;
  final bool metered;
  final int lastCheckAt;
  final bool downloaded;

  factory UpdaterInfo.fromMap(Map<Object?, Object?> m) => UpdaterInfo(
    versionName: m['versionName'] as String? ?? '0',
    autoUpdate: m['autoUpdate'] as bool? ?? true,
    canInstall: m['canInstall'] as bool? ?? true,
    metered: m['metered'] as bool? ?? false,
    lastCheckAt: (m['lastCheckAt'] as num?)?.toInt() ?? 0,
    downloaded: m['downloaded'] as bool? ?? false,
  );

  UpdaterInfo copyWith({bool? autoUpdate}) => UpdaterInfo(
    versionName: versionName,
    autoUpdate: autoUpdate ?? this.autoUpdate,
    canInstall: canInstall,
    metered: metered,
    lastCheckAt: lastCheckAt,
    downloaded: downloaded,
  );
}

/// Compares dotted versions numerically ("1.10.0" > "1.9.2"); a leading "v" and any suffix
/// after the numeric parts ("-beta") are ignored. Returns <0, 0 or >0.
int compareVersions(String a, String b) {
  List<int> parts(String v) {
    final core = v
        .trim()
        .replaceFirst(RegExp('^[vV]'), '')
        .split(RegExp('[-+ ]'))
        .first;
    return core.split('.').map((p) => int.tryParse(p) ?? 0).toList();
  }

  final x = parts(a);
  final y = parts(b);
  for (var i = 0; i < (x.length > y.length ? x.length : y.length); i++) {
    final d = (i < x.length ? x[i] : 0) - (i < y.length ? y[i] : 0);
    if (d != 0) return d;
  }
  return 0;
}

abstract class UpdateBackend {
  Future<UpdaterInfo> info();
  Future<void> setAutoUpdate(bool value);
  Future<void> openInstallPermission();
  Future<UpdateInfo?> fetchLatest();
  Future<void> download(String url);
  Future<void> install();
}

class NativeUpdateBackend implements UpdateBackend {
  NativeUpdateBackend([MethodChannel? channel])
    : _channel = channel ?? const MethodChannel(channelName);

  static const channelName = 'com.amwolfstein.dose/updater';
  final MethodChannel _channel;

  Future<T?> _call<T>(String method, [Map<String, Object?>? args]) async {
    try {
      return await _channel.invokeMethod<T>(method, args);
    } on PlatformException catch (e) {
      throw NativeException(e.code, e.message);
    }
  }

  @override
  Future<UpdaterInfo> info() async =>
      UpdaterInfo.fromMap((await _call<Map<Object?, Object?>>('info'))!);

  @override
  Future<void> setAutoUpdate(bool value) =>
      _call<void>('setAutoUpdate', {'value': value});

  @override
  Future<void> openInstallPermission() => _call<void>('openInstallPermission');

  @override
  Future<UpdateInfo?> fetchLatest() async {
    final m = await _call<Map<Object?, Object?>>('fetchLatest');
    if (m == null || m['tag'] == null) return null;
    return UpdateInfo(
      tag: m['tag'] as String,
      name: m['name'] as String? ?? '',
      notes: m['notes'] as String? ?? '',
      apkUrl: m['apkUrl'] as String?,
      size: (m['size'] as num?)?.toInt(),
    );
  }

  @override
  Future<void> download(String url) => _call<void>('download', {'url': url});

  @override
  Future<void> install() => _call<void>('install');
}

final updateBackendProvider = Provider<UpdateBackend>(
  (ref) => NativeUpdateBackend(),
);

enum UpdatePhase {
  idle,
  checking,
  upToDate,
  available,
  downloading,
  ready,
  error,
}

class UpdateState {
  const UpdateState({
    this.phase = UpdatePhase.idle,
    this.info,
    this.release,
    this.errorCode,
    this.announce = false,
  });

  final UpdatePhase phase;
  final UpdaterInfo? info;
  final UpdateInfo? release;
  final String? errorCode;

  /// True when an automatic run found something worth telling the user about (once per release).
  final bool announce;

  UpdateState copyWith({
    UpdatePhase? phase,
    UpdaterInfo? info,
    UpdateInfo? release,
    String? errorCode,
    bool? announce,
  }) => UpdateState(
    phase: phase ?? this.phase,
    info: info ?? this.info,
    release: release ?? this.release,
    errorCode: errorCode,
    announce: announce ?? false,
  );
}

class UpdateController extends Notifier<UpdateState> {
  /// Automatic checks run at most this often.
  static const autoInterval = Duration(hours: 6);

  UpdateBackend get _b => ref.read(updateBackendProvider);
  String? _announcedTag;
  bool _busy = false;

  @override
  UpdateState build() => const UpdateState();

  String _code(Object e) => e is NativeException ? e.code : 'failed';

  Future<void> refreshInfo() async {
    try {
      state = state.copyWith(
        info: await _b.info(),
        phase: state.phase,
        release: state.release,
        errorCode: state.errorCode,
      );
    } catch (_) {}
  }

  /// Called on start and on resume. Does nothing unless automatic updates are on and the last
  /// check is old enough. On a metered connection it only reports; it never downloads.
  Future<void> autoCheck() async {
    if (_busy) return;
    await refreshInfo();
    final info = state.info;
    if (info == null || !info.autoUpdate) return;
    final now = ref.read(clockProvider)();
    if (now - info.lastCheckAt < autoInterval.inMilliseconds) {
      if (info.downloaded && state.phase == UpdatePhase.idle) {
        // A previous run already fetched an update; offer it again.
        await _run(manual: false, downloadAllowed: !info.metered);
      }
      return;
    }
    await _run(manual: false, downloadAllowed: !info.metered);
  }

  Future<void> check() => _run(manual: true, downloadAllowed: false);

  Future<void> _run({
    required bool manual,
    required bool downloadAllowed,
  }) async {
    if (_busy) return;
    _busy = true;
    state = state.copyWith(phase: UpdatePhase.checking, release: state.release);
    try {
      final release = await _b.fetchLatest();
      final info = await _b.info();
      final current = info.versionName;
      if (release == null || compareVersions(release.version, current) <= 0) {
        state = UpdateState(phase: UpdatePhase.upToDate, info: info);
        return;
      }
      if (release.apkUrl == null) {
        state = UpdateState(phase: UpdatePhase.upToDate, info: info);
        return;
      }
      state = UpdateState(
        phase: UpdatePhase.available,
        info: info,
        release: release,
      );
      if (downloadAllowed) {
        await _download(announce: !manual);
      } else if (!manual) {
        _announce();
      }
    } catch (e) {
      state = UpdateState(
        phase: manual ? UpdatePhase.error : UpdatePhase.idle,
        info: state.info,
        errorCode: manual ? _code(e) : null,
      );
    } finally {
      _busy = false;
    }
  }

  void _announce() {
    final release = state.release;
    if (release == null || _announcedTag == release.tag) return;
    _announcedTag = release.tag;
    state = state.copyWith(
      phase: state.phase,
      release: release,
      errorCode: state.errorCode,
      announce: true,
    );
  }

  /// User tapped Download (or automatic mode on an unmetered network).
  Future<void> downloadNow() async {
    if (_busy) return;
    _busy = true;
    try {
      await _download(announce: false);
    } finally {
      _busy = false;
    }
  }

  Future<void> _download({required bool announce}) async {
    final release = state.release;
    if (release?.apkUrl == null) return;
    state = state.copyWith(phase: UpdatePhase.downloading, release: release);
    try {
      await _b.download(release!.apkUrl!);
      state = state.copyWith(phase: UpdatePhase.ready, release: release);
      if (announce) _announce();
    } catch (e) {
      state = UpdateState(
        phase: UpdatePhase.error,
        info: state.info,
        release: release,
        errorCode: _code(e),
      );
    }
  }

  /// Hands the downloaded APK to the system installer. Without the "install unknown apps"
  /// permission this opens that settings page instead.
  Future<void> install() async {
    final info = await _b.info();
    if (!info.canInstall) {
      state = state.copyWith(
        info: info,
        phase: state.phase,
        release: state.release,
      );
      await _b.openInstallPermission();
      return;
    }
    try {
      await _b.install();
    } catch (e) {
      state = UpdateState(
        phase: UpdatePhase.error,
        info: info,
        release: state.release,
        errorCode: _code(e),
      );
    }
  }

  Future<void> openInstallPermission() => _b.openInstallPermission();

  Future<void> setAuto(bool value) async {
    await _b.setAutoUpdate(value);
    final info = state.info;
    if (info != null) {
      state = state.copyWith(
        info: info.copyWith(autoUpdate: value),
        phase: state.phase,
        release: state.release,
        errorCode: state.errorCode,
      );
    }
    if (value) await autoCheck();
  }
}

final updateProvider = NotifierProvider<UpdateController, UpdateState>(
  UpdateController.new,
);
