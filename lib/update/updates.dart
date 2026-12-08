import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:http/http.dart' as http;
import 'package:shorebird_code_push/shorebird_code_push.dart';

/// Keeps AMN up to date without the Play Store. At startup (update_flow.dart) AMN looks for:
///
/// - **a new APK** on GitHub Releases (native changes). The release workflow publishes
///   `amn-<version>.apk` on tag `v<version>`. This downloads it and hands it to `AppUpdater.kt`,
///   which installs it over AMN (a confirm tap the first time, usually none after) and opens
///   AMN again.
/// - **a Shorebird patch** (Dart-only changes). Shorebird's own background download is off
///   (`auto_update: false` in shorebird.yaml), so a patch is only applied when you agree.
class Updates extends ChangeNotifier {
  Updates._() {
    _channel.setMethodCallHandler(_onNative);
  }

  static final Updates instance = Updates._();

  static const _channel = MethodChannel('dev.amaan.amn/updater');
  static const _latest = 'https://api.github.com/repos/amaan-0331/amn/releases/latest';

  final _shorebird = ShorebirdUpdater();
  bool _checking = false;

  /// What's installed, e.g. `0.4.1`, and the Shorebird patch running on it.
  String? version;
  int? patch;

  /// The newer release on GitHub, if there is one.
  Release? release;

  /// A Shorebird patch for this version that isn't running yet.
  bool patchAvailable = false;
  bool _patchDownloaded = false;

  UpdatePhase phase = UpdatePhase.idle;
  double? progress;
  String? error;

  /// A check has finished, so "no update" means up to date.
  bool checked = false;

  /// AMN installed its last update itself, so Android usually won't ask to confirm the next.
  bool silent = false;

  bool get busy => const {UpdatePhase.downloading, UpdatePhase.installing, UpdatePhase.patching}.contains(phase);
  bool get hasUpdate => release != null || patchAvailable;

  String get label => [
        if (version != null) 'AMN $version',
        if (patch != null) 'patch $patch',
      ].join(' · ');

  /// Looks for a new release and a patch. Never throws: a failed check leaves [error].
  Future<void> check() async {
    if (_checking || busy) return;
    _checking = true;
    error = null;
    _set(UpdatePhase.checking);
    try {
      await _readInstalled();
      await _checkPatch();
      await _checkRelease();
      checked = true;
      _set(UpdatePhase.idle);
    } catch (e) {
      error = 'Couldn\'t check for updates: ${_short(e)}';
      _set(UpdatePhase.failed);
    } finally {
      _checking = false;
    }
  }

  /// Downloads the release APK and asks Android to install it.
  Future<void> install() async {
    final r = release;
    if (r == null || busy) return;
    error = null;
    try {
      final info = await _info();
      if (info['canInstall'] != true) {
        // Android's "Install unknown apps" switch for AMN; the flow offers Continue after it.
        await _channel.invokeMethod<void>('openInstallSettings');
        _set(UpdatePhase.needsPermission);
        return;
      }
      // For the "AMN updated" notice, should Android not let AMN reopen itself.
      await _channel.invokeMethod<void>('askNotifications');
      progress = 0;
      _set(UpdatePhase.downloading);
      final file = File('${info['downloadDir']}/${r.assetName}');
      await _download(r, file);
      progress = null;
      _set(UpdatePhase.installing);
      await _channel.invokeMethod<void>('install', {'path': file.path});
      // Android now replaces AMN and stops this process; installStatus reports anything else.
    } catch (e) {
      progress = null;
      error = _short(e);
      _set(UpdatePhase.failed);
    }
  }

  /// Downloads the patch if needed, then starts AMN again so it takes effect.
  Future<void> applyPatch() async {
    if (!patchAvailable || busy) return;
    error = null;
    _set(UpdatePhase.patching);
    try {
      if (!_patchDownloaded) await _shorebird.update();
      _patchDownloaded = true;
      await _channel.invokeMethod<void>('restart');
    } catch (e) {
      error = _short(e);
      _set(UpdatePhase.failed);
    }
  }

  Future<void> _readInstalled() async {
    final info = await _info();
    version = info['versionName'] as String?;
    silent = info['selfInstalled'] == true;
  }

  /// A failed patch check shouldn't stop the release check, so it only logs.
  Future<void> _checkPatch() async {
    if (!_shorebird.isAvailable) return;
    try {
      patch = (await _shorebird.readCurrentPatch())?.number;
      final status = await _shorebird.checkForUpdate();
      _patchDownloaded = status == UpdateStatus.restartRequired;
      patchAvailable = status == UpdateStatus.outdated || _patchDownloaded;
    } catch (e) {
      debugPrint('Shorebird: $e');
    }
  }

  Future<void> _checkRelease() async {
    final res = await http.get(Uri.parse(_latest), headers: {
      'Accept': 'application/vnd.github+json',
      'User-Agent': 'amn-updater',
    }).timeout(const Duration(seconds: 20));
    if (res.statusCode == 404) {
      release = null;
      return;
    }
    if (res.statusCode != 200) throw HttpException('GitHub answered ${res.statusCode}');
    final r = Release.fromJson(jsonDecode(res.body) as Map<String, Object?>);
    release = r != null && version != null && newer(r.version, version!) ? r : null;
  }

  Future<void> _download(Release r, File file) async {
    if (await file.exists() && await file.length() == r.size) return;
    await file.parent.create(recursive: true);
    // Old downloads are useless once a newer one is here.
    for (final old in file.parent.listSync()) {
      if (old is File && old.path != file.path) old.deleteSync();
    }
    final client = http.Client();
    try {
      final res = await client.send(http.Request('GET', Uri.parse(r.url))..headers['Accept'] = 'application/octet-stream');
      if (res.statusCode != 200) throw HttpException('Download failed (${res.statusCode})');
      final total = res.contentLength ?? r.size;
      final part = File('${file.path}.part');
      final sink = part.openWrite();
      var got = 0;
      var shown = 0.0;
      try {
        await for (final chunk in res.stream) {
          sink.add(chunk);
          got += chunk.length;
          final p = total > 0 ? got / total : null;
          if (p != null && p - shown >= 0.01) {
            shown = p;
            progress = p;
            notifyListeners();
          }
        }
      } finally {
        await sink.close();
      }
      if (r.size > 0 && got != r.size) throw const HttpException('Download was cut short');
      await part.rename(file.path);
    } finally {
      client.close();
    }
  }

  Future<Map<Object?, Object?>> _info() async => (await _channel.invokeMethod<Map<Object?, Object?>>('info'))!;

  Future<void> _onNative(MethodCall call) async {
    if (call.method != 'installStatus') return;
    final args = (call.arguments as Map).cast<String, Object?>();
    final message = args['message'] as String?;
    switch (args['status']) {
      case 'confirm':
        _set(UpdatePhase.confirming);
      case 'installed':
        _set(UpdatePhase.idle);
      case 'cancelled':
        error = 'The update was cancelled';
        _set(UpdatePhase.failed);
      default:
        error = message ?? 'Android couldn\'t install the update';
        _set(UpdatePhase.failed);
    }
  }

  void _set(UpdatePhase p) {
    phase = p;
    notifyListeners();
  }

  static String _short(Object e) => switch (e) {
        PlatformException(:final message) => message ?? e.code,
        TimeoutException() => 'no answer from GitHub',
        SocketException() => 'no connection',
        HttpException(:final message) => message,
        _ => e.toString(),
      };

  /// Whether version [a] (`0.4.1`) is newer than [b] (`0.4.0`).
  @visibleForTesting
  static bool newer(String a, String b) {
    List<int> parts(String v) => v.split('+').first.split('.').map((p) => int.tryParse(p) ?? 0).toList();
    final x = parts(a), y = parts(b);
    for (var i = 0; i < 3; i++) {
      final d = (i < x.length ? x[i] : 0) - (i < y.length ? y[i] : 0);
      if (d != 0) return d > 0;
    }
    return false;
  }
}

enum UpdatePhase { idle, checking, needsPermission, downloading, installing, confirming, patching, failed }

/// A GitHub release with an `amn-<version>.apk` asset.
class Release {
  const Release({required this.version, required this.url, required this.assetName, required this.size, required this.notes});

  static Release? fromJson(Map<String, Object?> json) {
    final tag = json['tag_name'] as String? ?? '';
    final version = tag.startsWith('v') ? tag.substring(1) : tag;
    for (final a in (json['assets'] as List? ?? const []).cast<Map<String, Object?>>()) {
      final name = a['name'] as String? ?? '';
      if (name == 'amn-$version.apk') {
        return Release(
          version: version,
          url: a['browser_download_url']! as String,
          assetName: name,
          size: (a['size'] as num?)?.toInt() ?? 0,
          notes: json['body'] as String? ?? '',
        );
      }
    }
    return null;
  }

  final String version;
  final String url;
  final String assetName;
  final int size;
  final String notes;

  /// The release notes as plain lines for the update dialog: no Install section, no markdown.
  List<String> get summary {
    final out = <String>[];
    for (final raw in notes.split('\n')) {
      final line = raw.trim();
      if (line.startsWith('## Install')) break;
      if (line.isEmpty || line.startsWith('#')) continue;
      out.add(line.replaceFirst(RegExp(r'^[-*]\s+'), '• ').replaceAll('**', ''));
    }
    return out;
  }
}
