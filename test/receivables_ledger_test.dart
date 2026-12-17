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
  Receivable loan({bool reducing = false}) => Receivable(id: '2', name: 'B',
    amount: 1000000, date: DateTime(2026, 1, 17), rateBps: 300, reducing: reducing);
  test('flat versus reducing and exact due day', () {
    final asOf = DateTime(2026, 3, 17);
    final principal = Receipt(date: DateTime(2026, 2, 20), amount: 200000);
    expect(loan().accruedInterest(DateTime(2026, 2, 16)), 0);
    expect(loan().receive(principal).accruedInterest(asOf), 60000);
    expect(loan(reducing: true).receive(principal).accruedInterest(asOf), 54000);
  });
  test('partial interest, no compounding, stops after full principal repayment', () {
    final partial = loan().receive(Receipt(date: DateTime(2026, 2, 17),
      amount: 10000, interest: true));
    expect(partial.outstanding, 1000000);
    expect(partial.interestOutstanding(DateTime(2026, 2, 17)), 20000);
    expect(partial.schedule(DateTime(2026, 2, 17)).single.outstanding, 20000);
    final closed = partial.receive(Receipt(date: DateTime(2026, 2, 20), amount: 1000000));
    expect(closed.interestOutstanding(DateTime(2026, 6, 17)), 20000);
    expect(closed.paidAt(DateTime(2026, 6, 17)), false);
    final paid = closed.receive(Receipt(date: DateTime(2026, 2, 21),
      amount: 20000, interest: true));
    expect(paid.paidAt(DateTime(2026, 6, 17)), true);
    expect(ReceivablesLedger.decode(ReceivablesLedger([paid]).encode()).interestReceived, 30000);
  });
  test('month-end schedule and yearly rate', () {
    final monthly = Receivable(id: '3', name: 'C', amount: 100000,
      date: DateTime(2026, 1, 31), rateBps: 300);
    expect(monthly.schedule(DateTime(2026, 3, 31)).map((p) => p.date.day), [28, 31]);
    final yearly = Receivable(id: '4', name: 'D', amount: 100000,
      date: DateTime(2025, 1, 1), rateBps: 1200, yearly: true);
    expect(yearly.accruedInterest(DateTime(2026, 1, 1)), 12000);
  });
  test('reject advance and excessive interest payments', () {
    expect(() => loan().receive(Receipt(date: DateTime(2026, 2, 16), amount: 1, interest: true)), throwsArgumentError);
    expect(() => loan().receive(Receipt(date: DateTime(2026, 2, 17), amount: 30001, interest: true)), throwsArgumentError);
  });
  test('edit and delete principal and interest independently', () {
    final initial = loan().receive(Receipt(date: DateTime(2026, 2, 17), amount: 10000, interest: true))
      .receive(Receipt(date: DateTime(2026, 2, 20), amount: 200000));
    final edited = initial.replaceReceipt(0, Receipt(date: DateTime(2026, 2, 17), amount: 15000, interest: true));
    expect(edited.outstanding, 800000);
    expect(edited.interestReceived, 15000);
    expect(edited.interestOutstanding(DateTime(2026, 2, 20)), 15000);
    final removed = edited.replaceReceipt(1, null);
    expect(removed.outstanding, 1000000);
    expect(removed.interestReceived, 15000);
    expect(removed.replaceReceipt(0, null).interestReceived, 0);
    expect(initial.receipts.length, 2);
  });
  test('edit type and date validates subsequent interest payments', () {
    final initial = loan(reducing: true)
      .receive(Receipt(date: DateTime(2026, 2, 17), amount: 30000, interest: true))
      .receive(Receipt(date: DateTime(2026, 3, 17), amount: 30000, interest: true));
    // A 500,000 principal repayment leaves exactly 30,000 interest
    // accrued over two periods, so the remaining receipt is valid.
    final valid = initial.replaceReceipt(0, Receipt(
      date: DateTime(2026, 1, 20), amount: 500000));
    expect(valid.accruedInterest(DateTime(2026, 3, 17)), 30000);
    expect(valid.interestOutstanding(DateTime(2026, 3, 17)), 0);
    // A 600,000 repayment leaves only 24,000 accrued; reject the
    // existing 30,000 interest receipt instead of corrupting balances.
    expect(() => initial.replaceReceipt(0, Receipt(
      date: DateTime(2026, 1, 20), amount: 600000)), throwsArgumentError);
    final changed = initial.replaceReceipt(1, Receipt(date: DateTime(2026, 3, 17), amount: 30000));
    expect(changed.received, 30000);
    expect(changed.interestReceived, 30000);
    expect(changed.replaceReceipt(0, null).interestReceived, 0);
  });
  test('revise original amount and date preserves payments and id', () {
    final initial = debt().receive(Receipt(date: DateTime(2026, 12, 5), amount: 20000));
    final edited = initial.revise(name: initial.name, amount: 150000,
      date: DateTime(2026, 12, 2), dueDate: initial.dueDate, note: 'corrected',
      firstInterestDue: null);
    expect(edited.id, initial.id);
    expect(edited.date, DateTime(2026, 12, 2));
    expect(edited.received, 20000);
    expect(edited.outstanding, 130000);
    expect(initial.amount, 100000);
    final restored = ReceivablesLedger.decode(ReceivablesLedger([edited]).encode()).entries.single;
    expect(restored.outstanding, 130000);
  });
  test('revise rejects invalid amount or start after payment', () {
    final initial = debt().receive(Receipt(date: DateTime(2026, 12, 5), amount: 20000));
    expect(() => initial.revise(name: initial.name, amount: 10000,
      date: initial.date, dueDate: initial.dueDate, note: '', firstInterestDue: null),
      throwsArgumentError);
    expect(() => initial.revise(name: initial.name, amount: initial.amount,
      date: DateTime(2026, 12, 6), dueDate: initial.dueDate, note: '', firstInterestDue: null),
      throwsArgumentError);
  });
  test('revise recalculates interest and rejects overpaid interest', () {
    final initial = loan().receive(Receipt(date: DateTime(2026, 2, 17),
      amount: 30000, interest: true));
    final edited = initial.revise(name: initial.name, amount: 2000000,
      date: initial.date, dueDate: null, note: '', firstInterestDue: initial.firstInterestDue);
    expect(edited.interestReceived, 30000);
    expect(edited.interestOutstanding(DateTime(2026, 2, 17)), 30000);
    expect(() => initial.revise(name: initial.name, amount: 500000,
      date: initial.date, dueDate: null, note: '', firstInterestDue: initial.firstInterestDue),
      throwsArgumentError);
    expect(() => initial.revise(name: initial.name, amount: initial.amount,
      date: DateTime(2026, 1, 18), dueDate: null, note: '',
      firstInterestDue: DateTime(2026, 2, 18)), throwsArgumentError);
  });
}
