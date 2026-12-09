import 'package:amn/main.dart';
import 'package:amn_ui/amn_ui.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets('home shows prayer times and the widget lab', (tester) async {
    await tester.pumpWidget(const DriftScope(child: AmnApp()));
    await tester.pump(const Duration(milliseconds: 100));
    expect(find.text('AMN'), findsOneWidget);
    expect(find.text('Widget lab'), findsOneWidget);
    expect(find.text('Diary'), findsNothing);
  });
}
