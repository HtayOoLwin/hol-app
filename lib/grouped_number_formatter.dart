import 'package:flutter/services.dart';

String groupNumber(String raw) {
  final parts = raw.replaceAll(',', '').split('.');
  final whole = parts.first.replaceAllMapped(
    RegExp(r'\B(?=(\d{3})+(?!\d))'), (_) => ',',
  );
  return parts.length == 1 ? whole : whole + '.' + parts.sublist(1).join('.');
}

class GroupedNumberFormatter extends TextInputFormatter {
  const GroupedNumberFormatter({this.allowDecimal = false, this.maxDigits = 15});
  final bool allowDecimal;
  final int maxDigits;

  @override
  TextEditingValue formatEditUpdate(
    TextEditingValue oldValue, TextEditingValue newValue,
  ) {
    if (!newValue.composing.isCollapsed) return newValue;
    final raw = newValue.text.replaceAll(',', '');
    final pattern = allowDecimal ? RegExp(r'^\d*(\.\d*)?$') : RegExp(r'^\d*$');
    if (!pattern.hasMatch(raw) || raw.replaceAll('.', '').length > maxDigits) {
      return oldValue;
    }
    final formatted = groupNumber(raw);
    int mapOffset(int offset) {
      if (offset < 0 || offset > newValue.text.length) return formatted.length;
      final count = newValue.text.substring(0, offset).replaceAll(',', '').length;
      var cursor = 0;
      var seen = 0;
      while (cursor < formatted.length && seen < count) {
        if (formatted[cursor++] != ',') {
          seen++;
        }
      }
      return cursor;
    }
    return TextEditingValue(text: formatted, selection: TextSelection(
      baseOffset: mapOffset(newValue.selection.baseOffset),
      extentOffset: mapOffset(newValue.selection.extentOffset),
    ));
  }
}
