import 'dart:convert';

class SavingsEntry {
  SavingsEntry({
    required DateTime date,
    required this.amount,
    required this.deposit,
    this.note = '',
  }) : date = DateTime(date.year, date.month, date.day) {
    if (amount <= 0) throw ArgumentError('Amount must be positive');
  }

  final DateTime date;
  final int amount;
  final bool deposit;
  final String note;
  int get signedAmount => deposit ? amount : -amount;

  Map<String, dynamic> toJson() => {
    'date': date.toIso8601String(),
    'amount': amount,
    'deposit': deposit,
    'note': note,
  };

  factory SavingsEntry.fromJson(Map<String, dynamic> json) => SavingsEntry(
    date: DateTime.parse(json['date'] as String),
    amount: json['amount'] as int,
    deposit: json['deposit'] as bool,
    note: json['note'] as String,
  );
}

class SavingsLedger {
  SavingsLedger(List<SavingsEntry> entries) : entries = List.unmodifiable(entries);
  final List<SavingsEntry> entries;
  static int net(Iterable<SavingsEntry> items) =>
      items.fold(0, (sum, e) => sum + e.signedAmount);
  int get balance => net(entries);
  int opening(DateTime date) => net(entries.where(
    (e) => e.date.isBefore(DateTime(date.year, date.month)),
  ));
  List<SavingsEntry> month(DateTime date) => entries.where(
    (e) => e.date.year == date.year && e.date.month == date.month,
  ).toList();
  List<SavingsEntry> day(DateTime date) => entries.where(
    (e) => e.date.year == date.year && e.date.month == date.month && e.date.day == date.day,
  ).toList();
  bool get valid {
    final totals = <DateTime, int>{};
    for (final entry in entries) {
      totals.update(entry.date, (value) => value + entry.signedAmount,
        ifAbsent: () => entry.signedAmount);
    }
    int running = 0;
    for (final date in totals.keys.toList()..sort()) {
      running += totals[date]!;
      if (running < 0) return false;
    }
    return true;
  }
  String encode() => jsonEncode(entries.map((e) => e.toJson()).toList());
  factory SavingsLedger.decode(String value) => SavingsLedger(
    (jsonDecode(value) as List).map((e) =>
      SavingsEntry.fromJson(Map<String, dynamic>.from(e as Map))).toList(),
  );
}
