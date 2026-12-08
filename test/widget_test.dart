import 'dart:io';

import 'package:amn/diary/store.dart';
import 'package:amn/main.dart';
import 'package:amn_ui/amn_ui.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets('home offers the diary', (tester) async {
    final store = DiaryStore(Directory.systemTemp.createTempSync('diary'));
    await tester.runAsync(store.load);
    await tester.pumpWidget(DriftScope(child: DiaryScope(store: store, child: const AmnApp())));
    await tester.pump(const Duration(milliseconds: 100));
    expect(find.text('Diary'), findsOneWidget);
  });
}
