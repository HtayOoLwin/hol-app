import 'package:flutter_test/flutter_test.dart';
import 'package:kg_kyattha_calculator/receivables_ledger.dart';

void main() {
  final date = DateTime(2026, 12, 1);
  Receivable debt() => Receivable(id: '1', name: 'A', amount: 100000,
    date: date, dueDate: DateTime(2026, 12, 15));
  test('partial and full payment', () {
    final partial = debt().receive(Receipt(date: date, amount: 40000));
    expect(partial.outstanding, 60000);
    expect(partial.paid, false);
    expect(partial.receive(Receipt(date: date, amount: 60000)).paid, true);
  });
  test('reject overpayment and backdated payment', () {
    expect(() => debt().receive(Receipt(date: date, amount: 100001)), throwsArgumentError);
    expect(() => debt().receive(Receipt(date: DateTime(2026, 11, 30), amount: 1)), throwsArgumentError);
  });
  test('overdue and persistence round trip', () {
    final partial = debt().receive(Receipt(date: date, amount: 20000));
    expect(partial.overdue(DateTime(2026, 12, 15)), false);
    expect(partial.overdue(DateTime(2026, 12, 16)), true);
    final restored = ReceivablesLedger.decode(ReceivablesLedger([partial]).encode());
    expect(restored.total, 100000);
    expect(restored.received, 20000);
    expect(restored.outstanding, 80000);
  });
}
