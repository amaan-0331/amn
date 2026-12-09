// Renders the update sheet with notes from several versions and patches. With SHOTS=<dir> set,
// it also saves each state as a PNG there:
//   SHOTS=/tmp/shots flutter test test/update/update_sheet_test.dart
import 'dart:io';
import 'dart:ui' as ui;

import 'package:amn/update/update_flow.dart';
import 'package:amn/update/updater.dart';
import 'package:amn_ui/amn_ui.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:self_updater/self_updater.dart';
// The same notes logic the updater uses, to build what the sheet shows.
// ignore: implementation_imports
import 'package:self_updater/src/release.dart' show changesSince;

Future<void> _fonts() async {
  Future<void> load(String family, List<String> files) async {
    final l = FontLoader(family);
    for (final f in files) {
      l.addFont(rootBundle.load(f));
    }
    await l.load();
  }

  // Android's own Roboto, from the Flutter SDK (flutter test sets FLUTTER_ROOT).
  final roboto = '${Platform.environment['FLUTTER_ROOT']}/bin/cache/artifacts/material_fonts';
  final l = FontLoader('Roboto');
  for (final w in ['Regular', 'Medium', 'Bold']) {
    final f = File('$roboto/Roboto-$w.ttf');
    if (f.existsSync()) l.addFont(Future.value(ByteData.sublistView(f.readAsBytesSync())));
  }
  await l.load();
  await load('packages/amn_ui/BarlowCondensed', ['packages/amn_ui/assets/fonts/BarlowCondensed-Bold.ttf']);
  await load('packages/fluentui_system_icons/FluentSystemIcons-Regular', [
    'packages/fluentui_system_icons/fonts/FluentSystemIcons-Regular.ttf',
  ]);
}

final _shots = Platform.environment['SHOTS'];
final _key = GlobalKey();

Future<void> _shot(WidgetTester t, String name) async {
  if (_shots == null) return;
  await t.runAsync(() async {
    final b = _key.currentContext!.findRenderObject()! as RenderRepaintBoundary;
    final img = await b.toImage(pixelRatio: 2);
    final png = await img.toByteData(format: ui.ImageByteFormat.png);
    Directory(_shots!).createSync(recursive: true);
    File('$_shots/$name.png').writeAsBytesSync(png!.buffer.asUint8List());
  });
}

Release _release(String version, String notes) => Release(
      version: version,
      tag: 'v$version',
      notes: notes,
      apk: ApkAsset(name: 'amn-$version.apk', url: '', size: 0),
    );

final _releases = [
  _release(
    '0.6.0',
    '## New\n\n- **Let an AI assistant fill in your Lines.** Copy the instructions, paste them into a chat, and paste its reply back.\n- **Family links that follow.** A sibling becomes your parents\' child too.\n\n## Patch 1\n\n- Fixed something after 0.6.0.\n\n## Install\n\nDownload it below.',
  ),
  _release(
    '0.5.0',
    '## New\n\n- **Google Drive backup**, the way WhatsApp does it.\n\n## Patch 2\n\n- People search finds nicknames.\n\n## Patch 1\n\n- Fixed dates before 1970.\n\n## Install\n\nDownload it below.',
  ),
  _release('0.4.0', '- Updates on start.\n\n## Install\n\nDownload it below.'),
];

void main() {
  setUpAll(_fonts);

  Future<void> sheet(WidgetTester t, {required String version, required int patch, Release? release}) async {
    t.view.physicalSize = const Size(390 * 3, 844 * 3);
    t.view.devicePixelRatio = 3;
    addTearDown(t.view.reset);
    updater
      ..installed = Installed(
        version: version,
        buildNumber: 1,
        patch: patch == 0 ? null : patch, // Shorebird reports no patch, not patch 0
        installer: 'dev.amaan.amn',
        selfInstalled: true,
      )
      ..release = release
      ..patchAvailable = release == null
      ..changes = changesSince(_releases, version: version, patch: patch, upTo: release?.version);
    // Android draws AMN's text in its system font; tests have none, so Roboto stands in.
    final theme = AmnTheme.build(Brightness.dark, const Color(0xFF7C9CFF));
    await t.pumpWidget(
      RepaintBoundary(
        key: _key,
        child: MaterialApp(
          debugShowCheckedModeBanner: false,
          theme: theme.copyWith(textTheme: theme.textTheme.apply(fontFamily: 'Roboto')),
          home: const Scaffold(
            backgroundColor: Color(0xFF151A2E),
            body: Align(alignment: Alignment.bottomCenter, child: UpdateSheet()),
          ),
        ),
      ),
    );
    await t.pump(const Duration(milliseconds: 500));
  }

  testWidgets('a new version lists every version and patch since the installed one', (t) async {
    await sheet(t, version: '0.5.0', patch: 1, release: _releases.first);
    expect(find.text('AMN 0.6.0'), findsNWidgets(2)); // the title and the first heading
    expect(find.text('AMN 0.5.0 · PATCH 2'), findsOneWidget);
    expect(find.text('AMN 0.5.0 · PATCH 1'), findsNothing); // already running
    expect(find.text('AMN 0.6.0 · PATCH 1'), findsNothing); // offered once 0.6.0 runs
    expect(find.text('People search finds nicknames.'), findsOneWidget);
    expect(t.takeException(), isNull);
    await _shot(t, 'update-version');
  });

  testWidgets('a patch lists the patches this install is missing', (t) async {
    await sheet(t, version: '0.5.0', patch: 0);
    expect(find.text('A quick fix'), findsOneWidget);
    expect(find.text('AMN 0.5.0 · PATCH 2'), findsOneWidget);
    expect(find.text('AMN 0.5.0 · PATCH 1'), findsOneWidget);
    expect(t.takeException(), isNull);
    await _shot(t, 'update-patches');
  });

  testWidgets('one patch needs no heading', (t) async {
    await sheet(t, version: '0.5.0', patch: 1);
    expect(find.textContaining('PATCH'), findsNothing);
    expect(find.text('People search finds nicknames.'), findsOneWidget);
    await _shot(t, 'update-one-patch');
  });

  testWidgets('a patch without notes falls back to a plain line', (t) async {
    await sheet(t, version: '0.4.0', patch: 0);
    expect(find.text('A small fix for this version of AMN.'), findsOneWidget);
    await _shot(t, 'update-no-notes');
  });
}
