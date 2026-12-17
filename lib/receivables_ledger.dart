import 'dart:convert';

DateTime _day(DateTime value) => DateTime(value.year, value.month, value.day);

class Receipt {
  Receipt({required DateTime date, required this.amount, this.note = ''})
      : date = _day(date) {
    if (amount <= 0) throw ArgumentError('Amount must be positive');
  }
  final DateTime date;
  final int amount;
  final String note;
  Map<String, dynamic> toJson() => {
    'date': date.toIso8601String(), 'amount': amount, 'note': note,
  };
  factory Receipt.fromJson(Map<String, dynamic> json) => Receipt(
    date: DateTime.parse(json['date'] as String),
    amount: json['amount'] as int,
    note: json['note'] as String,
  );
}

class Receivable {
  Receivable({
    required this.id, required this.name, required this.amount,
    required DateTime date, DateTime? dueDate, this.note = '',
    List<Receipt> receipts = const [],
  }) : date = _day(date),
       dueDate = dueDate == null ? null : _day(dueDate),
       receipts = List.unmodifiable(receipts) {
    if (name.trim().isEmpty || amount <= 0 || outstanding < 0 ||
        (this.dueDate?.isBefore(this.date) ?? false) ||
        this.receipts.any((r) => r.date.isBefore(this.date))) {
      throw ArgumentError('Invalid receivable');
    }
  }
  final String id, name, note;
  final int amount;
  final DateTime date;
  final DateTime? dueDate;
  final List<Receipt> receipts;
  int get received => receipts.fold(0, (sum, r) => sum + r.amount);
  int get outstanding => amount - received;
  bool get paid => outstanding == 0;
  bool overdue(DateTime today) =>
      !paid && dueDate != null && dueDate!.isBefore(_day(today));
  Receivable receive(Receipt receipt) => Receivable(
    id: id, name: name, amount: amount, date: date, dueDate: dueDate,
    note: note, receipts: [...receipts, receipt],
  );
  Map<String, dynamic> toJson() => {
    'id': id, 'name': name, 'amount': amount, 'date': date.toIso8601String(),
    'dueDate': dueDate?.toIso8601String(), 'note': note,
    'receipts': receipts.map((r) => r.toJson()).toList(),
  };
  factory Receivable.fromJson(Map<String, dynamic> json) => Receivable(
    id: json['id'] as String, name: json['name'] as String,
    amount: json['amount'] as int, date: DateTime.parse(json['date'] as String),
    dueDate: json['dueDate'] == null ? null : DateTime.parse(json['dueDate'] as String),
    note: json['note'] as String,
    receipts: (json['receipts'] as List).map((r) =>
      Receipt.fromJson(Map<String, dynamic>.from(r as Map))).toList(),
  );
}

class ReceivablesLedger {
  ReceivablesLedger(List<Receivable> entries) : entries = List.unmodifiable(entries);
  final List<Receivable> entries;
  int get total => entries.fold(0, (sum, e) => sum + e.amount);
  int get received => entries.fold(0, (sum, e) => sum + e.received);
  int get outstanding => total - received;
  String encode() => jsonEncode(entries.map((e) => e.toJson()).toList());
  factory ReceivablesLedger.decode(String raw) => ReceivablesLedger(
    (jsonDecode(raw) as List).map((e) =>
      Receivable.fromJson(Map<String, dynamic>.from(e as Map))).toList(),
  );
}
