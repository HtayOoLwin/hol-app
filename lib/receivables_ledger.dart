import 'dart:convert';

DateTime _day(DateTime value) => DateTime(value.year, value.month, value.day);

DateTime addInterestMonths(DateTime date, int months) {
  final target = DateTime(date.year, date.month + months);
  final last = DateTime(target.year, target.month + 1, 0).day;
  return DateTime(target.year, target.month, date.day > last ? last : date.day);
}

class Receipt {
  Receipt({required DateTime date, required this.amount, this.note = '',
    this.interest = false}) : date = _day(date) {
    if (amount <= 0) throw ArgumentError('Amount must be positive');
  }
  final DateTime date;
  final int amount;
  final String note;
  final bool interest;
  Map<String, dynamic> toJson() => {
    'date': date.toIso8601String(), 'amount': amount, 'note': note,
    'interest': interest,
  };
  factory Receipt.fromJson(Map<String, dynamic> json) => Receipt(
    date: DateTime.parse(json['date'] as String),
    amount: json['amount'] as int,
    note: json['note'] as String,
    interest: json['interest'] == true,
  );
}

class InterestPeriod {
  const InterestPeriod(this.date, this.amount, this.received);
  final DateTime date;
  final int amount, received;
  int get outstanding => amount - received;
}

class Receivable {
  Receivable({
    required this.id, required this.name, required this.amount,
    required DateTime date, DateTime? dueDate, this.note = '',
    List<Receipt> receipts = const [],
    this.rateBps = 0, this.yearly = false, this.reducing = false,
    DateTime? firstInterestDue,
  }) : date = _day(date),
       dueDate = dueDate == null ? null : _day(dueDate),
       firstInterestDue = rateBps == 0 ? null : _day(firstInterestDue ??
         addInterestMonths(date, yearly ? 12 : 1)),
       receipts = List.unmodifiable(receipts) {
    if (name.trim().isEmpty || amount <= 0 || outstanding < 0 ||
        rateBps < 0 || rateBps > 10000 ||
        (this.dueDate?.isBefore(this.date) ?? false) ||
        (this.firstInterestDue != null && !this.firstInterestDue!.isAfter(this.date)) ||
        this.receipts.any((r) => r.date.isBefore(this.date)) ||
        (rateBps == 0 && interestReceived > 0)) {
      throw ArgumentError('Invalid receivable');
    }
    if (hasInterest) {
      DateTime? previous;
      for (final r in this.receipts) {
        if (previous != null && r.date.isBefore(previous)) {
          throw ArgumentError('Payments must be in date order');
        }
        previous = r.date;
        if (interestReceivedBy(r.date) > accruedInterest(r.date)) {
          throw ArgumentError('Interest payment exceeds accrued interest');
        }
      }
    }
  }
  final String id, name, note;
  final int amount, rateBps;
  final bool yearly, reducing;
  final DateTime date;
  final DateTime? dueDate, firstInterestDue;
  final List<Receipt> receipts;
  bool get hasInterest => rateBps > 0;
  double get rate => rateBps / 100;
  int get received => receipts.where((r) => !r.interest).fold(0, (sum, r) => sum + r.amount);
  int get outstanding => amount - received;
  int get interestReceived => receipts.where((r) => r.interest).fold(0, (sum, r) => sum + r.amount);
  int interestReceivedBy(DateTime asOf) => receipts.where((r) => r.interest &&
      !r.date.isAfter(_day(asOf))).fold(0, (sum, r) => sum + r.amount);
  int interestFor(int principal) => (principal * rateBps + 5000) ~/ 10000;
  int get nextPeriodInterest => outstanding == 0 ? 0 : interestFor(reducing ? outstanding : amount);

  List<InterestPeriod> schedule(DateTime asOf) {
    if (!hasInterest) return [];
    final end = _day(asOf);
    final periods = <InterestPeriod>[];
    var available = interestReceivedBy(end);
    for (var i = 0; ; i++) {
      final step = yearly ? 12 : 1;
      final standard = firstInterestDue == addInterestMonths(date, step);
      final due = standard ? addInterestMonths(date, (i + 1) * step) :
        addInterestMonths(firstInterestDue!, i * step);
      if (due.isAfter(end)) break;
      final paidBefore = receipts.where((r) => !r.interest && r.date.isBefore(due))
          .fold(0, (int sum, r) => sum + r.amount);
      final balance = amount - paidBefore;
      if (balance <= 0) break;
      final charge = interestFor(reducing ? balance : amount);
      final applied = available > charge ? charge : available;
      available -= applied;
      periods.add(InterestPeriod(due, charge, applied));
    }
    return periods;
  }
  int accruedInterest(DateTime asOf) => schedule(asOf).fold(0, (sum, p) => sum + p.amount);
  int interestOutstanding(DateTime asOf) => accruedInterest(asOf) - interestReceivedBy(asOf);
  int totalOutstanding(DateTime asOf) => outstanding + interestOutstanding(asOf);
  bool paidAt(DateTime asOf) => totalOutstanding(asOf) == 0;
  bool get paid => paidAt(DateTime.now());
  bool overdue(DateTime today) =>
      (outstanding > 0 && dueDate != null && dueDate!.isBefore(_day(today))) ||
      schedule(today).any((p) => p.outstanding > 0 && p.date.isBefore(_day(today)));

  /// Correct the original receivable without changing its identity or receipts.
  /// The constructor revalidates all historical payments against the new terms.
  Receivable revise({
    required String name,
    required int amount,
    required DateTime date,
    required DateTime? dueDate,
    required String note,
    required DateTime? firstInterestDue,
  }) => Receivable(
    id: id, name: name, amount: amount, date: date, dueDate: dueDate,
    note: note, receipts: receipts, rateBps: rateBps,
    yearly: yearly, reducing: reducing, firstInterestDue: firstInterestDue,
  );

  Receivable replaceReceipt(int index, Receipt? replacement) {
    final next = [...receipts];
    if (replacement == null) {
      next.removeAt(index);
    } else {
      next[index] = replacement;
    }
    // Keep same-day receipts in their original order.
    final indexed = next.asMap().entries.toList()..sort((a, b) {
      final byDate = a.value.date.compareTo(b.value.date);
      return byDate == 0 ? a.key.compareTo(b.key) : byDate;
    });
    return _withReceipts(indexed.map((e) => e.value).toList());
  }

  Receivable receive(Receipt receipt) => _withReceipts([...receipts, receipt]);

  Receivable _withReceipts(List<Receipt> next) => Receivable(
    id: id, name: name, amount: amount, date: date, dueDate: dueDate,
    note: note, receipts: next, rateBps: rateBps,
    yearly: yearly, reducing: reducing, firstInterestDue: firstInterestDue,
  );
  Map<String, dynamic> toJson() => {
    'id': id, 'name': name, 'amount': amount, 'date': date.toIso8601String(),
    'dueDate': dueDate?.toIso8601String(), 'note': note,
    'receipts': receipts.map((r) => r.toJson()).toList(),
    'rateBps': rateBps, 'yearly': yearly, 'reducing': reducing,
    'firstInterestDue': firstInterestDue?.toIso8601String(),
  };
  factory Receivable.fromJson(Map<String, dynamic> json) => Receivable(
    id: json['id'] as String, name: json['name'] as String,
    amount: json['amount'] as int, date: DateTime.parse(json['date'] as String),
    dueDate: json['dueDate'] == null ? null : DateTime.parse(json['dueDate'] as String),
    note: json['note'] as String,
    rateBps: json['rateBps'] as int? ?? 0, yearly: json['yearly'] == true,
    reducing: json['reducing'] == true,
    firstInterestDue: json['firstInterestDue'] == null ? null :
      DateTime.parse(json['firstInterestDue'] as String),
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
  int get interestReceived => entries.fold(0, (sum, e) => sum + e.interestReceived);
  int interestOutstanding(DateTime asOf) => entries.fold(0, (sum, e) => sum + e.interestOutstanding(asOf));
  int interestReceivedInMonth(DateTime month) => entries.fold(0, (sum, e) =>
    sum + e.receipts.where((r) => r.interest && r.date.year == month.year &&
      r.date.month == month.month).fold(0, (int total, r) => total + r.amount));
  String encode() => jsonEncode(entries.map((e) => e.toJson()).toList());
  factory ReceivablesLedger.decode(String raw) => ReceivablesLedger(
    (jsonDecode(raw) as List).map((e) =>
      Receivable.fromJson(Map<String, dynamic>.from(e as Map))).toList(),
  );
}
