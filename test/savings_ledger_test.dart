import 'package:flutter_test/flutter_test.dart';
import 'package:kg_kyattha_calculator/savings_ledger.dart';

void main() {
  test('month rollover, mixed day and storage round trip', () {
    final entries = [
      SavingsEntry(date: DateTime(2026, 11, 30), amount: 300000, deposit: true),
      SavingsEntry(date: DateTime(2026, 12, 3), amount: 50000, deposit: true),
      SavingsEntry(date: DateTime(2026, 12, 3), amount: 10000, deposit: false),
    ];
    final ledger = SavingsLedger.decode(SavingsLedger(entries).encode());
    expect(ledger.balance, 340000);
    expect(ledger.opening(DateTime(2026, 12)), 300000);
    expect(ledger.month(DateTime(2026, 12)).length, 2);
    expect(ledger.day(DateTime(2026, 12, 3)).length, 2);
    expect(ledger.valid, isTrue);
  });

  test('rejects negative historical running balance', () {
    expect(SavingsLedger([
      SavingsEntry(date: DateTime(2026, 11, 1), amount: 100, deposit: false),
      SavingsEntry(date: DateTime(2026, 12, 1), amount: 200, deposit: true),
    ]).valid, isFalse);
  });
}
