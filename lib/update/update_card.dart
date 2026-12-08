import 'package:amn_ui/amn_ui.dart';
import 'package:fluentui_system_icons/fluentui_system_icons.dart';
import 'package:material_ui/material_ui.dart';

import 'updates.dart';

/// On Home, only while there's something to do: a new release to install, or a patch that
/// needs a restart.
class UpdateCard extends StatelessWidget {
  const UpdateCard({super.key});

  @override
  Widget build(BuildContext context) {
    final u = Updates.instance;
    return ListenableBuilder(
      listenable: u,
      builder: (context, _) {
        final card = _card(context, u);
        return AnimatedSize(
          duration: const Duration(milliseconds: 300),
          curve: Curves.easeOutCubic,
          child: card == null ? const SizedBox(width: double.infinity) : Padding(padding: const EdgeInsets.only(bottom: 12), child: card),
        );
      },
    );
  }

  Widget? _card(BuildContext context, Updates u) {
    final r = u.release;
    final (String title, String subtitle, Widget? action)? content = switch (u.phase) {
      UpdatePhase.downloading => (
          'Downloading AMN ${r?.version}',
          '${((u.progress ?? 0) * 100).round()}%',
          null,
        ),
      UpdatePhase.installing => ('Installing AMN ${r?.version}', 'AMN closes and reopens', null),
      UpdatePhase.confirming => ('Confirm the update', 'Tap Update on Android\'s screen', null),
      UpdatePhase.needsPermission => (
          'Allow AMN to install updates',
          'Turn on "Allow from this source", then come back',
          FilledButton(onPressed: u.install, child: const Text('Update')),
        ),
      UpdatePhase.failed when r != null => (
          'Update didn\'t install',
          u.error ?? 'Try again',
          FilledButton(onPressed: u.install, child: const Text('Retry')),
        ),
      _ when r != null => (
          'AMN ${r.version} is ready',
          u.silent ? 'Installs in the background' : 'Android asks you to confirm once',
          FilledButton(onPressed: u.install, child: const Text('Update')),
        ),
      _ when u.patchReady => (
          'Update downloaded',
          'Restart AMN to use it',
          FilledButton(onPressed: u.restart, child: const Text('Restart')),
        ),
      _ => null,
    };
    if (content == null) return null;
    final (title, subtitle, action) = content;
    final g = AmnGlass.of(context);
    return Glass(
      child: Column(
        children: [
          ListTile(
            contentPadding: const EdgeInsets.fromLTRB(16, 6, 12, 6),
            leading: Container(
              width: 40,
              height: 40,
              decoration: BoxDecoration(color: g.tint, shape: BoxShape.circle, border: Border.all(color: g.edge)),
              child: Icon(FluentIcons.arrow_download_24_regular, size: 22, color: g.ink),
            ),
            title: Text(title, style: const TextStyle(fontWeight: FontWeight.w700)),
            subtitle: Text(subtitle, maxLines: 2, overflow: TextOverflow.ellipsis),
            trailing: action,
          ),
          if (u.phase == UpdatePhase.downloading)
            Padding(
              padding: const EdgeInsets.fromLTRB(18, 0, 18, 14),
              child: LinearProgressIndicator(value: u.progress, borderRadius: BorderRadius.circular(4)),
            ),
        ],
      ),
    );
  }
}

/// "AMN 0.4.0 · patch 2", and a way to check now.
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
          UpdatePhase.upToDate => 'Up to date',
          UpdatePhase.failed when u.release == null => u.error ?? 'Couldn\'t check',
          _ => 'Check for updates',
        };
        return Center(
          child: TextButton(
            onPressed: u.phase == UpdatePhase.checking || u.busy ? null : () => u.check(force: true),
            style: TextButton.styleFrom(foregroundColor: g.sub, textStyle: const TextStyle(fontSize: 12.5)),
            child: Text([if (u.label.isNotEmpty) u.label, status].join('  ·  ')),
          ),
        );
      },
    );
  }
}
