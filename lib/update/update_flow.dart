import 'package:amn_ui/amn_ui.dart';
import 'package:fluentui_system_icons/fluentui_system_icons.dart';
import 'package:material_ui/material_ui.dart';
import 'package:self_updater/self_updater.dart';

import 'updater.dart';

bool _askedThisLaunch = false;

/// At startup (once per launch): if there's an update, open the update sheet. A new APK wins
/// over a patch: the patch would be for the version being replaced.
Future<void> offerUpdates(BuildContext context) async {
  if (_askedThisLaunch) return;
  _askedThisLaunch = true;
  final u = updater;
  await u.check();
  if (context.mounted && u.hasUpdate) await showUpdateSheet(context);
}

/// The update sheet: asks, then shows the download and install (or patch and restart) until
/// Android takes over. Only Later, Close or the update itself closes it.
Future<void> showUpdateSheet(BuildContext context) => showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      isDismissible: false,
      enableDrag: false,
      backgroundColor: Colors.transparent,
      barrierColor: Colors.black.withValues(alpha: .3),
      builder: (_) => const UpdateSheet(),
    );

/// Across from the AMN title on Home while an update is waiting; opens the update sheet.
class UpdateButton extends StatelessWidget {
  const UpdateButton({super.key});

  @override
  Widget build(BuildContext context) {
    final u = updater;
    return ListenableBuilder(
      listenable: u,
      builder: (context, _) => AnimatedSwitcher(
        duration: const Duration(milliseconds: 450),
        switchInCurve: Curves.easeOutBack,
        transitionBuilder: (child, a) => FadeTransition(opacity: a, child: ScaleTransition(scale: a, child: child)),
        child: u.hasUpdate ? const _UpdateButton() : const SizedBox.shrink(),
      ),
    );
  }
}

class _UpdateButton extends StatelessWidget {
  const _UpdateButton();

  @override
  Widget build(BuildContext context) {
    final accent = Theme.of(context).colorScheme.primary;
    return Tooltip(
      message: 'Update AMN',
      child: SizedBox(
        width: 40,
        height: 40,
        child: Stack(
          clipBehavior: Clip.none,
          children: [
            Glass(
              radius: 20,
              child: InkWell(
                onTap: () => showUpdateSheet(context),
                child: Center(child: Icon(FluentIcons.arrow_clockwise_24_regular, size: 21, color: accent)),
              ),
            ),
            Positioned(
              top: 1,
              right: 1,
              child: Container(
                width: 9,
                height: 9,
                decoration: BoxDecoration(
                  color: accent,
                  shape: BoxShape.circle,
                  border: Border.all(color: AmnGlass.of(context).edge, width: 1.5),
                  boxShadow: [BoxShadow(color: accent.withValues(alpha: .6), blurRadius: 8)],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class UpdateSheet extends StatelessWidget {
  const UpdateSheet({super.key});

  @override
  Widget build(BuildContext context) {
    final u = updater;
    return ListenableBuilder(
      listenable: u,
      builder: (context, _) {
        final g = AmnGlass.of(context);
        final r = u.release;
        final changes = u.changes;
        final fallback = r != null ? 'Improvements and fixes.' : 'A small fix for this version of AMN.';
        return PopScope(
          canPop: !u.busy && u.phase != UpdatePhase.confirming,
          child: SafeArea(
            top: false,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(12, 0, 12, 12),
              child: Glass(
                blur: true,
                radius: 30,
                padding: const EdgeInsets.fromLTRB(22, 22, 22, 20),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Row(
                      children: [
                        _Orb(spinning: u.busy || u.phase == UpdatePhase.confirming),
                        const SizedBox(width: 16),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                r != null ? 'NEW VERSION' : 'UPDATE READY',
                                style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w700, letterSpacing: 1.2, color: g.sub),
                              ),
                              const SizedBox(height: 2),
                              FittedBox(
                                fit: BoxFit.scaleDown,
                                alignment: Alignment.centerLeft,
                                child: Text(
                                  r != null ? 'AMN ${r.version}' : 'A quick fix',
                                  style: AmnType.display(40, color: g.ink, height: 1),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 18),
                    if (changes.isNotEmpty)
                      ConstrainedBox(
                        constraints: const BoxConstraints(maxHeight: 280),
                        child: SingleChildScrollView(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              for (final (i, c) in changes.indexed) ...[
                                // One change is what the title already names; more get their own.
                                if (changes.length > 1) _ChangeTitle('AMN ${c.title}', first: i == 0),
                                if (c.lines.isEmpty) _Note(fallback) else for (final l in c.lines) _Note(l),
                              ],
                            ],
                          ),
                        ),
                      )
                    else
                      _Note(fallback),
                    const SizedBox(height: 6),
                    Text(
                      [
                        if (u.version != null) 'You have ${u.label}',
                        if (r == null)
                          'AMN restarts to finish'
                        else if (u.silent)
                          'AMN closes, updates and opens again'
                        else
                          'Android asks you to confirm, then AMN opens again',
                      ].join(' · '),
                      style: TextStyle(fontSize: 12.5, color: g.sub, height: 1.35),
                    ),
                    const SizedBox(height: 20),
                    AnimatedSize(
                      duration: const Duration(milliseconds: 280),
                      curve: Curves.easeOutCubic,
                      alignment: Alignment.topCenter,
                      child: AnimatedSwitcher(
                        duration: const Duration(milliseconds: 220),
                        child: _Footer(key: ValueKey(_footerKind(u.phase)), u: u),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        );
      },
    );
  }

  static int _footerKind(UpdatePhase p) => switch (p) {
        UpdatePhase.idle || UpdatePhase.checking => 0,
        UpdatePhase.needsPermission => 1,
        UpdatePhase.failed => 2,
        _ => 3,
      };
}

/// Buttons while asking, a progress bar while it runs, and a way out when it stops.
class _Footer extends StatelessWidget {
  const _Footer({super.key, required this.u});

  final SelfUpdater u;

  @override
  Widget build(BuildContext context) {
    final g = AmnGlass.of(context);
    final scheme = Theme.of(context).colorScheme;
    void close() => Navigator.of(context).pop();
    void go() => u.release != null ? u.install() : u.applyPatch();

    Widget buttons(String no, String yes, IconData icon) => Row(
          children: [
            Expanded(
              child: SizedBox(
                height: 50,
                child: TextButton(
                  onPressed: close,
                  style: TextButton.styleFrom(foregroundColor: g.ink, shape: const StadiumBorder()),
                  child: Text(no, style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w600)),
                ),
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              flex: 2,
              child: SizedBox(
                height: 50,
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(25),
                    boxShadow: [BoxShadow(color: scheme.primary.withValues(alpha: .45), blurRadius: 22, offset: const Offset(0, 6))],
                  ),
                  child: FilledButton.icon(
                    onPressed: go,
                    style: FilledButton.styleFrom(shape: const StadiumBorder()),
                    icon: Icon(icon, size: 20),
                    label: Text(yes, style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w700)),
                  ),
                ),
              ),
            ),
          ],
        );

    Widget message(String text, {Color? color}) => Padding(
          padding: const EdgeInsets.only(bottom: 14),
          child: Text(text, style: TextStyle(fontSize: 14, height: 1.35, color: color ?? g.ink)),
        );

    return switch (u.phase) {
      UpdatePhase.idle || UpdatePhase.checking => buttons('Later', 'Update', FluentIcons.arrow_download_24_regular),
      UpdatePhase.needsPermission => Column(children: [
          message('Turn on "Allow from this source" for AMN, come back, then tap Continue.'),
          buttons('Close', 'Continue', FluentIcons.arrow_right_24_regular),
        ]),
      UpdatePhase.failed => Column(children: [
          message(u.error ?? 'Something went wrong.', color: scheme.error),
          buttons('Close', 'Try again', FluentIcons.arrow_clockwise_24_regular),
        ]),
      _ => _Progress(u: u),
    };
  }
}

class _Progress extends StatelessWidget {
  const _Progress({required this.u});

  final SelfUpdater u;

  @override
  Widget build(BuildContext context) {
    final g = AmnGlass.of(context);
    final accent = Theme.of(context).colorScheme.primary;
    final downloading = u.phase == UpdatePhase.downloading;
    final label = switch (u.phase) {
      UpdatePhase.downloading => 'Downloading',
      UpdatePhase.installing => 'Installing · AMN closes and opens again',
      UpdatePhase.confirming => 'Tap Update on Android\'s screen',
      UpdatePhase.patching => 'Updating · AMN restarts in a moment',
      _ => 'Working',
    };
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          crossAxisAlignment: CrossAxisAlignment.baseline,
          textBaseline: TextBaseline.alphabetic,
          children: [
            Expanded(child: Text(label, style: TextStyle(fontSize: 14, fontWeight: FontWeight.w600, color: g.ink))),
            if (downloading)
              Text('${((u.progress ?? 0) * 100).round()}%', style: AmnType.display(26, color: g.ink, height: 1)),
          ],
        ),
        const SizedBox(height: 12),
        DecoratedBox(
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(6),
            boxShadow: [BoxShadow(color: accent.withValues(alpha: .35), blurRadius: 14)],
          ),
          child: LinearProgressIndicator(
            value: downloading ? u.progress : null,
            minHeight: 10,
            color: accent,
            backgroundColor: g.divider,
            borderRadius: BorderRadius.circular(6),
          ),
        ),
        const SizedBox(height: 8),
      ],
    );
  }
}

/// Names a version or patch in the update sheet's notes when there's more than one.
class _ChangeTitle extends StatelessWidget {
  const _ChangeTitle(this.text, {required this.first});

  final String text;
  final bool first;

  @override
  Widget build(BuildContext context) => Padding(
        padding: EdgeInsets.only(top: first ? 0 : 8, bottom: 8),
        child: Text(
          text.toUpperCase(),
          style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w700, letterSpacing: 1.2, color: AmnGlass.of(context).sub),
        ),
      );
}

class _Note extends StatelessWidget {
  const _Note(this.text);

  final String text;

  @override
  Widget build(BuildContext context) {
    final g = AmnGlass.of(context);
    final accent = Theme.of(context).colorScheme.primary;
    final body = text.startsWith('• ') ? text.substring(2) : text;
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            margin: const EdgeInsets.only(top: 7, right: 12),
            width: 6,
            height: 6,
            decoration: BoxDecoration(
              color: accent,
              shape: BoxShape.circle,
              boxShadow: [BoxShadow(color: accent.withValues(alpha: .6), blurRadius: 6)],
            ),
          ),
          Expanded(child: Text(body, style: TextStyle(fontSize: 14.5, height: 1.4, color: g.ink))),
        ],
      ),
    );
  }
}

/// A glowing accent orb with the update arrows; they turn while the update runs.
class _Orb extends StatefulWidget {
  const _Orb({required this.spinning});

  final bool spinning;

  @override
  State<_Orb> createState() => _OrbState();
}

class _OrbState extends State<_Orb> with SingleTickerProviderStateMixin {
  late final _spin = AnimationController(vsync: this, duration: const Duration(milliseconds: 1400));

  @override
  void initState() {
    super.initState();
    if (widget.spinning) _spin.repeat();
  }

  @override
  void didUpdateWidget(_Orb old) {
    super.didUpdateWidget(old);
    if (widget.spinning && !_spin.isAnimating) _spin.repeat();
    if (!widget.spinning && _spin.isAnimating) _spin.animateTo(1, duration: const Duration(milliseconds: 400)).then((_) => _spin.reset());
  }

  @override
  void dispose() {
    _spin.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final accent = scheme.primary;
    return Container(
      width: 56,
      height: 56,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        gradient: RadialGradient(
          center: const Alignment(-.35, -.4),
          colors: [Color.lerp(accent, Colors.white, .35)!, accent, Color.lerp(accent, Colors.black, .25)!],
          stops: const [0, .55, 1],
        ),
        border: Border.all(color: AmnGlass.of(context).edge),
        boxShadow: [BoxShadow(color: accent.withValues(alpha: .55), blurRadius: 26, spreadRadius: 1)],
      ),
      child: RotationTransition(
        turns: _spin,
        child: Icon(FluentIcons.arrow_clockwise_24_regular, size: 28, color: scheme.onPrimary),
      ),
    );
  }
}
