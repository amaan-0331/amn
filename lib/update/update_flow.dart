import 'package:amn_ui/amn_ui.dart';
import 'package:material_ui/material_ui.dart';

import 'updates.dart';

bool _askedThisLaunch = false;

/// At startup (once per launch), and from the version line: if there's an update, ask, then
/// apply it. A new APK wins over a patch: the patch would be for the version being replaced.
///
/// - New APK: download with progress, install over AMN, and AMN opens again.
/// - Patch: download, then restart AMN so it runs.
Future<void> offerUpdates(BuildContext context, {bool manual = false}) async {
  if (!manual) {
    if (_askedThisLaunch) return;
    _askedThisLaunch = true;
  }
  final u = Updates.instance;
  await u.check();
  if (!context.mounted || !u.hasUpdate) return;

  final r = u.release;
  final yes = await showDialog<bool>(
    context: context,
    builder: (context) => r != null
        ? _AskDialog(
            title: 'AMN ${r.version} is ready',
            lines: r.summary,
            note: u.silent ? 'AMN closes, updates and opens again.' : 'Android asks you to confirm, then AMN opens again.',
          )
        : const _AskDialog(
            title: 'An update is ready',
            lines: [],
            note: 'AMN restarts to finish updating.',
          ),
  );
  if (yes != true || !context.mounted) return;

  if (r != null) {
    u.install();
  } else {
    u.applyPatch();
  }
  await showDialog<void>(
    context: context,
    barrierDismissible: false,
    builder: (_) => const _ProgressDialog(),
  );
}

class _AskDialog extends StatelessWidget {
  const _AskDialog({required this.title, required this.lines, required this.note});

  final String title;
  final List<String> lines;
  final String note;

  @override
  Widget build(BuildContext context) {
    final g = AmnGlass.of(context);
    return AlertDialog(
      title: Text(title),
      content: ConstrainedBox(
        constraints: const BoxConstraints(maxHeight: 320),
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              for (final line in lines)
                Padding(padding: const EdgeInsets.only(bottom: 8), child: Text(line)),
              if (lines.isNotEmpty) const SizedBox(height: 4),
              Text(note, style: TextStyle(color: g.sub)),
            ],
          ),
        ),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('Later')),
        FilledButton(onPressed: () => Navigator.pop(context, true), child: const Text('Update')),
      ],
    );
  }
}

/// Follows the update until Android takes over (AMN is stopped) or it fails.
class _ProgressDialog extends StatelessWidget {
  const _ProgressDialog();

  @override
  Widget build(BuildContext context) {
    final u = Updates.instance;
    return ListenableBuilder(
      listenable: u,
      builder: (context, _) {
        final patching = u.release == null;
        final (String title, String text, double? value) = switch (u.phase) {
          UpdatePhase.downloading => ('Downloading AMN ${u.release?.version}', '${((u.progress ?? 0) * 100).round()}%', u.progress),
          UpdatePhase.installing => ('Installing', 'AMN closes and opens again', null),
          UpdatePhase.confirming => ('Confirm the update', 'Tap Update on Android\'s screen', null),
          UpdatePhase.patching => ('Updating', 'AMN restarts in a moment', null),
          UpdatePhase.needsPermission => ('Allow AMN to install updates', 'Turn on "Allow from this source", come back, then tap Continue', null),
          UpdatePhase.failed => ('Update didn\'t finish', u.error ?? 'Something went wrong', null),
          _ => (patching ? 'Updating' : 'Installing', '', null),
        };
        final done = u.phase == UpdatePhase.failed || u.phase == UpdatePhase.needsPermission;
        return PopScope(
          canPop: done,
          child: AlertDialog(
            title: Text(title),
            content: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (text.isNotEmpty) Text(text),
                if (!done) ...[
                  const SizedBox(height: 16),
                  LinearProgressIndicator(value: value, borderRadius: BorderRadius.circular(4)),
                ],
              ],
            ),
            actions: done
                ? [
                    TextButton(onPressed: () => Navigator.pop(context), child: const Text('Close')),
                    FilledButton(
                      onPressed: patching ? u.applyPatch : u.install,
                      child: Text(u.phase == UpdatePhase.needsPermission ? 'Continue' : 'Retry'),
                    ),
                  ]
                : null,
          ),
        );
      },
    );
  }
}

/// "AMN 0.4.1 · patch 2", and a way to check now.
class VersionLine extends StatelessWidget {
  const VersionLine({super.key});

  @override
  Widget build(BuildContext context) {
    final u = Updates.instance;
    final g = AmnGlass.of(context);
    return ListenableBuilder(
      listenable: u,
      builder: (context, _) {
        final status = switch (u.phase) {
          UpdatePhase.checking => 'Checking…',
          UpdatePhase.failed when !u.hasUpdate => u.error ?? 'Couldn\'t check',
          _ when u.hasUpdate => 'Update available',
          _ when u.checked => 'Up to date ✓',
          _ => 'Check for updates',
        };
        return Center(
          child: TextButton(
            onPressed: u.phase == UpdatePhase.checking || u.busy ? null : () => offerUpdates(context, manual: true),
            style: TextButton.styleFrom(foregroundColor: g.sub, textStyle: const TextStyle(fontSize: 12.5)),
            child: Text([if (u.label.isNotEmpty) u.label, status].join('  ·  ')),
          ),
        );
      },
    );
  }
}
