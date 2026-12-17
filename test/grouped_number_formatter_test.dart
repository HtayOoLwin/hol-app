import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kg_kyattha_calculator/grouped_number_formatter.dart';

void main() {
  TextEditingValue input(String text, [int? cursor]) => TextEditingValue(
    text: text, selection: TextSelection.collapsed(offset: cursor ?? text.length));
  const integer = GroupedNumberFormatter();
  const decimal = GroupedNumberFormatter(allowDecimal: true);
  test('groups integer and preserves decimal zeros', () {
    expect(integer.formatEditUpdate(input(''), input('1000000')).text, '1,000,000');
    expect(decimal.formatEditUpdate(input(''), input('12345.060')).text, '12,345.060');
    expect(decimal.formatEditUpdate(input(''), input('1000.')).text, '1,000.');
  });
  test('handles paste and rejects invalid input', () {
    expect(integer.formatEditUpdate(input(''), input('1,000,000')).text, '1,000,000');
    expect(integer.formatEditUpdate(input('100'), input('100.5')).text, '100');
    expect(decimal.formatEditUpdate(input('1.2'), input('1.2.3')).text, '1.2');
  });
  test('preserves cursor when editing middle and deleting separator', () {
    final mid = integer.formatEditUpdate(input('1,234'), input('1,9234', 3));
    expect(mid.text, '19,234');
    expect(mid.selection.extentOffset, 2);
    final removed = integer.formatEditUpdate(input('1,234', 2), input('1234', 1));
    expect(removed.text, '1,234');
    expect(removed.selection.extentOffset, 1);
  });
}
