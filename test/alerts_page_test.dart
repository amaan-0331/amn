import 'package:amn/prayer/alerts_page.dart';
import 'package:amn_ui/amn_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  const channel = MethodChannel('amn/widgets');
  late List<MethodCall> calls;

  Map<String, Object?> prayer() => {'atTime': true, 'early': 10, 'iqamah': null, 'sound': 'clip:birdsong', 'reminderSound': 'clip:knock'};

  Future<void> open(WidgetTester tester, {bool enabled = true}) async {
    tester.view.physicalSize = const Size(400, 1400);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    calls = [];
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(channel, (call) async {
      calls.add(call);
      return switch (call.method) {
        'alertsLoad' => {
            'settings': {
              'enabled': enabled,
              'loud': false,
              'jumuah': null,
              'jumuahSound': 'clip:knock',
              'prayers': {for (final p in ['fajr', 'dhuhr', 'asr', 'maghrib', 'isha']) p: prayer()},
            },
            'clips': [
              {'id': 'clip:birdsong', 'name': 'Birdsong'},
              {'id': 'clip:knock', 'name': 'Knock on wood'},
            ],
            'names': <String, String>{},
            'allowed': false,
            'background': true,
          },
        'alertsAskNotifications' => true,
        _ => null,
      };
    });
    addTearDown(() => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(channel, null));
    await tester.pumpWidget(DriftScope(
      child: Builder(builder: (context) {
        final drift = Drift.of(context);
        return MaterialApp(theme: AmnTheme.build(drift.theme, drift.accent), home: const AlertsPage());
      }),
    ));
    await settle(tester);
  }

  Map<Object?, Object?> saved() => calls.lastWhere((c) => c.method == 'alertsSave').arguments as Map;
  Map<Object?, Object?> savedFor(String p) => (saved()['prayers']! as Map)[p] as Map;

  testWidgets('turning alerts on saves and asks to post notifications', (tester) async {
    await open(tester, enabled: false);
    expect(find.text('Fajr'), findsNothing);
    await tester.tap(find.text('Prayer alerts').last);
    await settle(tester);
    expect(saved()['enabled'], true);
    expect(calls.map((c) => c.method), contains('alertsAskNotifications'));
    expect(find.text('10 min before · at adhan'), findsNWidgets(5));
  });

  testWidgets('a custom early alert, then the same for every prayer', (tester) async {
    await open(tester);
    await tester.tap(find.text('Isha'));
    await settle(tester);
    await tester.tap(find.text('Custom').first);
    await settle(tester);
    await tester.enterText(find.byType(TextField), '200');
    await tester.pump();
    expect(tester.widget<TextButton>(find.widgetWithText(TextButton, 'Set')).onPressed, isNull);
    await tester.enterText(find.byType(TextField), '42');
    await tester.pump();
    await tester.tap(find.text('Set'));
    await settle(tester);
    expect(savedFor('isha')['early'], 42);
    expect(savedFor('asr')['early'], 10);

    // Isha's iqamah wait is 20 min; Maghrib's is 6, so its reminder is cut to fit.
    await tester.tap(find.widgetWithText(ChoiceChip, '15 min').last);
    await settle(tester);
    await tester.tap(find.text('Use for every prayer'));
    await settle(tester);
    expect(savedFor('asr'), containsPair('early', 42));
    expect(savedFor('asr')['iqamah'], 15);
    expect(savedFor('maghrib')['iqamah'], 5);
  });

  testWidgets('picking a sound plays and saves it', (tester) async {
    await open(tester);
    await tester.tap(find.text('Asr'));
    await settle(tester);
    await tester.tap(find.text('Birdsong'));
    await settle(tester);
    await tester.tap(find.text('Knock on wood').last);
    await settle(tester);
    expect(calls.lastWhere((c) => c.method == 'alertsPlay').arguments, containsPair('sound', 'clip:knock'));
    expect(savedFor('asr')['sound'], 'clip:knock');
  });
}

/// The sky animates forever, so pumpAndSettle would never return.
Future<void> settle(WidgetTester tester) async {
  for (var i = 0; i < 12; i++) {
    await tester.pump(const Duration(milliseconds: 100));
  }
}
