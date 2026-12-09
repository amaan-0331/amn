import 'package:self_updater/self_updater.dart';

/// Keeps AMN up to date without the Play Store (package:self_updater). At startup
/// (update_flow.dart) AMN looks for:
///
/// - **a new APK** on GitHub Releases (native changes). The release workflow publishes
///   `amn-<version>.apk` on tag `v<version>`; it's installed over AMN, which then opens again.
/// - **a Shorebird patch** (Dart-only changes). Shorebird's own background download is off
///   (`auto_update: false` in shorebird.yaml), so a patch is only applied when you agree.
///
/// Patch notes are the `## Patch <n>` sections the patch workflow adds to its version's GitHub
/// release (tool/release_notes.sh).
final updater = SelfUpdater(
  repo: 'amaan-0331/amn',
  apkAsset: 'amn-{version}.apk',
  appName: 'AMN',
  // "AMN updated to <version> · Tap to open", without a sound. A new channel: Android keeps the
  // sound of the "updates" channel 0.10.x made.
  updatedNotification: const UpdatedNotification(
    channelId: 'amn_updated',
    sound: false,
  ),
);
