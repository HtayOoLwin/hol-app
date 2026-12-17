import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kg_kyattha_calculator/mile_converter_page.dart';

void main() {
  testWidgets('Mile converter groups input and output and preserves decimals', (tester) async {
    await tester.pumpWidget(const MaterialApp(home: MileConverterPage()));
    await tester.enterText(find.byType(TextField), '1000.5');
    await tester.pump();
    final field = tester.widget<TextField>(find.byType(TextField));
    expect(field.controller!.text, '1,000.5');
    expect(field.textAlign, TextAlign.right);
    expect(find.text('1,610.1487 km'), findsOneWidget);
    await tester.tap(find.byTooltip('Swap units'));
    await tester.pump();
    expect(field.controller!.text, '1,610.1487');
    expect(find.text('1,000.5 mi'), findsOneWidget);
  });
}
