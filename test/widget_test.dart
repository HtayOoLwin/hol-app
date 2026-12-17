import 'package:flutter_test/flutter_test.dart';
import 'package:kg_kyattha_calculator/main.dart';

void main() {
  testWidgets('Dashboard lists all four tools', (tester) async {
    await tester.pumpWidget(const KyatthaApp());
    expect(find.text('KG to Kyattha'), findsOneWidget);
    expect(find.text('Mile to Kilometer'), findsOneWidget);
    expect(find.text('My Savings'), findsOneWidget);
    await tester.scrollUntilVisible(find.text('My Receivables'), 150);
    expect(find.text('My Receivables'), findsOneWidget);
  });
}
