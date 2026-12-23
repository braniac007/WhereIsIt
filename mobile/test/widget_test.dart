import 'package:flutter_test/flutter_test.dart';

import 'package:whereisit/main.dart';

void main() {
  testWidgets('WhereIsIt home screen renders controls', (WidgetTester tester) async {
    await tester.pumpWidget(const WhereIsItApp());
    await tester.pump();

    expect(find.text('WhereIsIt'), findsOneWidget);
    expect(find.text('Save'), findsOneWidget);
    expect(find.text('Ask'), findsOneWidget);
    expect(find.text('Tap to record'), findsOneWidget);
  });
}
