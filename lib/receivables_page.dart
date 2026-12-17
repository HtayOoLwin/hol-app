import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'grouped_number_formatter.dart';
import 'package:intl/intl.dart';
import 'receivables_ledger.dart';

class ReceivablesPage extends StatefulWidget {
  const ReceivablesPage({super.key});
  @override
  State<ReceivablesPage> createState() => _ReceivablesPageState();
}

class _ReceivablesPageState extends State<ReceivablesPage> {
  static const _channel = MethodChannel('hol/receivables');
  final _format = NumberFormat.decimalPattern('en_US');
  final _search = TextEditingController();
  ReceivablesLedger _ledger = ReceivablesLedger([]);
  bool _ready = false, _busy = false;
  String? _error;
  String _filter = 'Outstanding';
  static const _blue = Color(0xFF1D4ED8);
  static const _green = Color(0xFF16834A);
  DateTime get _today => DateUtils.dateOnly(DateTime.now());
  String _money(int value) => '${_format.format(value)} Ks';
  String _date(DateTime value) => DateFormat('dd MMM yyyy').format(value);
  int? _parse(String value) => int.tryParse(value.replaceAll(',', '').trim());

  @override
  void initState() { super.initState(); _load(); }
  @override
  void dispose() { _search.dispose(); super.dispose(); }

  Future<void> _load() async {
    if (_busy) return;
    setState(() { _busy = true; _error = null; });
    try {
      final raw = await _channel.invokeMethod<String>('load');
      if (raw == null) throw StateError('Missing ledger');
      final ledger = ReceivablesLedger.decode(raw);
      if (mounted) setState(() { _ledger = ledger; _ready = true; });
    } catch (_) {
      if (mounted) setState(() => _error = 'Unable to load receivables.');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<bool> _save(List<Receivable> entries) async {
    if (!_ready || _busy) return false;
    setState(() => _busy = true);
    try {
      final next = ReceivablesLedger(entries);
      if (await _channel.invokeMethod<bool>('save', next.encode()) != true) {
        throw StateError('Save failed');
      }
      if (mounted) setState(() => _ledger = next);
      return true;
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Unable to save. Please try again.')));
      }
      return false;
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _entry({Receivable? debt, bool interestPayment = false}) async {
    if (!_ready || _busy) return;
    final form = GlobalKey<FormState>();
    String name = '', amount = '', note = '';
    var date = _today;
    DateTime? dueDate, firstInterestDue;
    bool hasInterest = false, yearly = false, reducing = false;
    String rate = '3';
    int? rateBps() {
      final value = double.tryParse(rate.trim());
      if (value == null || !value.isFinite || value <= 0 || value > 100) return null;
      final bps = (value * 100).round();
      return bps > 0 && (value * 100 - bps).abs() < 0.000001 ? bps : null;
    }
    DateTime firstDue() => firstInterestDue ?? addInterestMonths(date, yearly ? 12 : 1);
    final earliest = debt != null && debt.hasInterest && debt.receipts.isNotEmpty
      ? debt.receipts.last.date : debt?.date ?? DateTime(1900);
    int limit() => debt == null ? 0 : interestPayment ? debt.interestOutstanding(date) : debt.outstanding;
    final result = await showModalBottomSheet<Object>(
      context: context, isScrollControlled: true, useSafeArea: true,
      builder: (sheet) => StatefulBuilder(builder: (context, update) =>
        SingleChildScrollView(
          padding: EdgeInsets.fromLTRB(20, 20, 20,
            MediaQuery.viewInsetsOf(sheet).bottom + 24),
          child: Form(key: form, child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch, mainAxisSize: MainAxisSize.min,
            children: [
              Text(debt == null ? 'Add Receivable' : interestPayment ? 'Receive Interest' : 'Receive Principal',
                style: Theme.of(context).textTheme.titleLarge),
              const SizedBox(height: 16),
              if (debt == null) TextFormField(
                decoration: const InputDecoration(labelText: 'Person / Customer'),
                onChanged: (v) => name = v,
                validator: (v) => v == null || v.trim().isEmpty ? 'Enter a name' : null,
              ) else Text('${debt.name} · Outstanding: ${_money(limit())}'),
              const SizedBox(height: 12),
              TextFormField(
                decoration: const InputDecoration(labelText: 'Amount', suffixText: 'MMK'),
                keyboardType: TextInputType.number,
                textAlign: TextAlign.right,
                inputFormatters: const [GroupedNumberFormatter(maxDigits: 12)],
                onChanged: (v) => update(() => amount = v),
                validator: (v) {
                  final value = _parse(v ?? '');
                  if (value == null || value <= 0) return 'Enter a positive amount';
                  if (debt != null && value > limit()) return 'Exceeds outstanding';
                  return null;
                },
              ),
              const SizedBox(height: 8),
              ListTile(contentPadding: EdgeInsets.zero,
                leading: const Icon(Icons.calendar_today_outlined),
                title: const Text('Transaction date'), subtitle: Text(_date(date)),
                onTap: () async {
                  final picked = await showDatePicker(context: context,
                    initialDate: date, firstDate: earliest,
                    lastDate: _today);
                  if (picked != null && context.mounted) {
                    update(() {
                      date = picked;
                      if (dueDate?.isBefore(date) ?? false) {
                        dueDate = null;
                      }
                      if (firstInterestDue != null && !firstInterestDue!.isAfter(date)) {
                        firstInterestDue = null;
                      }
                    });
                  }
                }),
              if (debt == null) ListTile(contentPadding: EdgeInsets.zero,
                leading: const Icon(Icons.event_outlined),
                title: const Text('Due date (optional)'),
                subtitle: Text(dueDate == null ? 'Not set' : _date(dueDate!)),
                trailing: dueDate == null ? null : IconButton(
                  icon: const Icon(Icons.clear), onPressed: () => update(() => dueDate = null)),
                onTap: () async {
                  final picked = await showDatePicker(context: context,
                    initialDate: dueDate ?? _today, firstDate: date,
                    lastDate: DateTime(2100));
                  if (picked != null && context.mounted) update(() => dueDate = picked);
                }),
              if (debt == null) ...[
                const Divider(),
                SwitchListTile(contentPadding: EdgeInsets.zero,
                  title: const Text('Enable Interest'),
                  subtitle: const Text('အတိုးပါဝင်မည်'),
                  value: hasInterest, onChanged: (v) => update(() => hasInterest = v)),
                if (hasInterest) ...[
                  TextFormField(initialValue: rate,
                    decoration: const InputDecoration(labelText: 'Interest Rate (%)'),
                    keyboardType: const TextInputType.numberWithOptions(decimal: true),
                    textAlign: TextAlign.right,
                    onChanged: (v) => update(() => rate = v),
                    validator: (_) => rateBps() == null ? 'Enter 0.01–100 (up to 2 decimals)' : null),
                  const SizedBox(height: 8),
                  DropdownButtonFormField<bool>(
                    initialValue: yearly,
                    decoration: const InputDecoration(labelText: 'Interest Period'),
                    items: const [
                      DropdownMenuItem(value: false, child: Text('Monthly')),
                      DropdownMenuItem(value: true, child: Text('Yearly')),
                    ],
                    onChanged: (v) => update(() { yearly = v ?? false; firstInterestDue = null; })),
                  const SizedBox(height: 8),
                  DropdownButtonFormField<bool>(
                    initialValue: reducing,
                    decoration: const InputDecoration(labelText: 'Calculation Method'),
                    items: const [
                      DropdownMenuItem(value: false, child: Text('Flat Interest')),
                      DropdownMenuItem(value: true, child: Text('Reducing Balance')),
                    ],
                    onChanged: (v) => update(() => reducing = v ?? false)),
                  ListTile(contentPadding: EdgeInsets.zero,
                    title: const Text('First Interest Due'),
                    subtitle: Text(_date(firstDue())),
                    onTap: () async {
                      final picked = await showDatePicker(context: context,
                        initialDate: firstDue(), firstDate: DateTime(date.year, date.month, date.day + 1),
                        lastDate: DateTime(2100));
                      if (picked != null && context.mounted) update(() => firstInterestDue = picked);
                    }),
                  Card(color: const Color(0xFFE2F2EB), child: Padding(
                    padding: const EdgeInsets.all(12), child: Text(
                      '${yearly ? 'Yearly' : 'Monthly'} Interest: ${_money(((_parse(amount) ?? 0) * (rateBps() ?? 0) + 5000) ~/ 10000)}',
                      style: const TextStyle(fontWeight: FontWeight.bold)))),
                  const Text('Interest is charged on due dates only. No compounding or daily proration.',
                    style: TextStyle(fontSize: 12)),
                  const SizedBox(height: 8),
                ],
              ],
              TextFormField(decoration: const InputDecoration(labelText: 'Note (optional)'),
                maxLines: 2, onChanged: (v) => note = v),
              const SizedBox(height: 16),
              FilledButton(onPressed: () {
                if (!form.currentState!.validate()) return;
                final value = _parse(amount)!;
                Navigator.pop(sheet, debt == null
                  ? Receivable(id: DateTime.now().microsecondsSinceEpoch.toString(),
                      name: name.trim(), amount: value, date: date, dueDate: dueDate, note: note.trim(),
                      rateBps: hasInterest ? rateBps()! : 0, yearly: yearly, reducing: reducing,
                      firstInterestDue: hasInterest ? firstDue() : null)
                  : Receipt(date: date, amount: value, note: note.trim(), interest: interestPayment));
              }, child: const Text('Save')),
            ],
          )),
        ),
      ),
    );
    if (!mounted || result == null) return;
    if (result is Receivable) {
      await _save([..._ledger.entries, result]);
    } else if (result is Receipt && debt != null) {
      try {
        await _save(_ledger.entries.map((e) => e.id == debt.id ? e.receive(result) : e).toList());
      } on ArgumentError {
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(content: Text('Invalid payment amount or date.')));
        }
      }
    }
  }

  Widget _amountRow(String label, int amount) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 3),
    child: Row(children: [
      Expanded(child: Text(label)),
      const SizedBox(width: 8),
      Flexible(child: Text(_money(amount), textAlign: TextAlign.right,
        style: const TextStyle(fontWeight: FontWeight.w600))),
    ]),
  );

  Future<void> _changePayment(Receivable debt, int index, {bool delete = false}) async {
    if (!_ready || _busy) return;
    final old = debt.receipts[index];
    Receivable? next;
    if (delete) {
      final confirmed = await showDialog<bool>(context: context, builder: (dialog) =>
        AlertDialog(
          title: const Text('Delete payment?'),
          content: Text('Remove ${old.interest ? 'interest' : 'principal'} payment of ${_money(old.amount)}? Balances will be recalculated.'),
          actions: [
            TextButton(onPressed: () => Navigator.pop(dialog, false), child: const Text('Cancel')),
            FilledButton(onPressed: () => Navigator.pop(dialog, true), child: const Text('Delete')),
          ],
        ));
      if (!mounted || confirmed != true) return;
      try {
        next = debt.replaceReceipt(index, null);
      } on ArgumentError {
        ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
          content: Text('Cannot delete: other payments would exceed the recalculated balance.')));
        return;
      }
    } else {
      final form = GlobalKey<FormState>();
      var amount = _format.format(old.amount);
      var date = old.date;
      var note = old.note;
      var interest = old.interest;
      String? validationError;
      next = await showModalBottomSheet<Receivable>(
        context: context, isScrollControlled: true, useSafeArea: true,
        builder: (sheet) => StatefulBuilder(builder: (context, update) =>
          SingleChildScrollView(
            padding: EdgeInsets.fromLTRB(20, 20, 20, MediaQuery.viewInsetsOf(sheet).bottom + 24),
            child: Form(key: form, child: Column(
              mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text('Edit Payment', style: Theme.of(context).textTheme.titleLarge),
                const SizedBox(height: 16),
                if (debt.hasInterest) SegmentedButton<bool>(
                  segments: const [
                    ButtonSegment(value: false, label: Text('Principal')),
                    ButtonSegment(value: true, label: Text('Interest')),
                  ],
                  selected: {interest}, onSelectionChanged: (v) => update(() {
                    interest = v.first; validationError = null;
                  })),
                const SizedBox(height: 12),
                TextFormField(initialValue: amount, textAlign: TextAlign.right,
                  keyboardType: TextInputType.number,
                  inputFormatters: const [GroupedNumberFormatter(maxDigits: 12)],
                  decoration: const InputDecoration(labelText: 'Amount', suffixText: 'MMK'),
                  onChanged: (v) => amount = v,
                  validator: (v) => (_parse(v ?? '') ?? 0) <= 0 ? 'Enter a positive amount' : null),
                ListTile(contentPadding: EdgeInsets.zero,
                  leading: const Icon(Icons.calendar_today_outlined),
                  title: const Text('Payment Date'), subtitle: Text(_date(date)),
                  onTap: () async {
                    final picked = await showDatePicker(context: context, initialDate: date,
                      firstDate: debt.date, lastDate: _today);
                    if (picked != null && context.mounted) {
                      update(() { date = picked; validationError = null; });
                    }
                  }),
                TextFormField(initialValue: note, maxLines: 2,
                  decoration: const InputDecoration(labelText: 'Note (optional)'),
                  onChanged: (v) => note = v),
                if (validationError != null) Padding(padding: const EdgeInsets.only(top: 10),
                  child: Text(validationError!, style: const TextStyle(color: Colors.red))),
                const SizedBox(height: 16),
                FilledButton(onPressed: () {
                  if (!form.currentState!.validate()) return;
                  try {
                    final edited = debt.replaceReceipt(index, Receipt(
                      date: date, amount: _parse(amount)!, note: note.trim(), interest: interest));
                    Navigator.pop(sheet, edited);
                  } on ArgumentError {
                    update(() => validationError = 'This change would make a principal or interest payment invalid. Check the amounts and dates.');
                  }
                }, child: const Text('Save Changes')),
              ],
            )),
          ),
        ),
      );
    }
    if (!mounted || next == null) return;
    final updated = next;
    await _save(_ledger.entries.map((e) => e.id == debt.id ? updated : e).toList());
  }

  Widget _balanceCard(Receivable debt) => Card(
    elevation: 0, color: const Color(0xFFEAF2FF),
    child: Padding(padding: const EdgeInsets.all(16), child: Column(
      crossAxisAlignment: CrossAxisAlignment.start, children: [
        const Text('Total Outstanding · ရရန်ကျန်ငွေ'),
        Align(alignment: Alignment.centerRight, child: Text(
          _money(debt.totalOutstanding(_today)),
          style: const TextStyle(fontSize: 26, fontWeight: FontWeight.bold, color: _blue))),
        const Divider(),
        _amountRow('Principal Balance', debt.outstanding),
        if (debt.hasInterest) _amountRow('Interest Due', debt.interestOutstanding(_today)),
      ],
    )),
  );


  Future<void> _editReceivable(Receivable debt) async {
    if (!_ready || _busy) return;
    final form = GlobalKey<FormState>();
    var name = debt.name;
    var amount = _format.format(debt.amount);
    var note = debt.note;
    var date = debt.date;
    var dueDate = debt.dueDate;
    var firstDue = debt.firstInterestDue;
    final step = debt.yearly ? 12 : 1;
    var autoFirstDue = debt.hasInterest &&
        firstDue == addInterestMonths(date, step);
    final lastStart = debt.receipts.fold<DateTime>(_today,
      (latest, receipt) => receipt.date.isBefore(latest) ? receipt.date : latest);
    String? error;
    final result = await showModalBottomSheet<Receivable>(
      context: context, isScrollControlled: true, useSafeArea: true,
      builder: (sheet) => StatefulBuilder(builder: (context, refresh) =>
        SingleChildScrollView(
          padding: EdgeInsets.fromLTRB(20, 20, 20, MediaQuery.viewInsetsOf(sheet).bottom + 24),
          child: Form(key: form, child: Column(
            mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text('Edit Receivable', style: Theme.of(context).textTheme.titleLarge),
              const SizedBox(height: 6),
              const Text('Correct the original entry. Existing payments are retained.'),
              const SizedBox(height: 16),
              TextFormField(initialValue: name,
                decoration: const InputDecoration(labelText: 'Person / Customer'),
                onChanged: (v) => name = v,
                validator: (v) => (v ?? '').trim().isEmpty ? 'Enter a name' : null),
              const SizedBox(height: 12),
              TextFormField(initialValue: amount,
                decoration: const InputDecoration(labelText: 'Original Principal', suffixText: 'MMK'),
                keyboardType: TextInputType.number,
                textAlign: TextAlign.right,
                inputFormatters: const [GroupedNumberFormatter(maxDigits: 12)],
                onChanged: (v) => refresh(() { amount = v; error = null; }),
                validator: (v) {
                  final value = _parse(v ?? '') ?? 0;
                  if (value <= 0) return 'Enter a positive amount';
                  if (value < debt.received) return 'Cannot be less than principal already received';
                  return null;
                }),
              ListTile(contentPadding: EdgeInsets.zero,
                leading: const Icon(Icons.calendar_today_outlined),
                title: const Text('Original Date'),
                subtitle: Text(_date(date)),
                onTap: () async {
                  final picked = await showDatePicker(context: context,
                    initialDate: date, firstDate: DateTime(1900), lastDate: lastStart);
                  if (picked != null && context.mounted) {
                    refresh(() {
                      date = picked;
                      if (autoFirstDue) {
                        firstDue = addInterestMonths(date, step);
                      }
                      error = null;
                    });
                  }
                }),
              ListTile(contentPadding: EdgeInsets.zero,
                leading: const Icon(Icons.event_outlined),
                title: const Text('Principal Due Date (optional)'),
                subtitle: Text(dueDate == null ? 'Not set' : _date(dueDate!)),
                trailing: dueDate == null ? null : IconButton(
                  tooltip: 'Clear due date', icon: const Icon(Icons.clear),
                  onPressed: () => refresh(() { dueDate = null; error = null; })),
                onTap: () async {
                  final initial = dueDate ?? date;
                  final picked = await showDatePicker(context: context,
                    initialDate: initial.isBefore(date) ? date : initial,
                    firstDate: date, lastDate: DateTime(2100));
                  if (picked != null && context.mounted) {
                    refresh(() { dueDate = picked; error = null; });
                  }
                }),
              if (debt.hasInterest) ...[
                ListTile(contentPadding: EdgeInsets.zero,
                  leading: const Icon(Icons.percent),
                  title: const Text('First Interest Due'),
                  subtitle: Text(_date(firstDue!)),
                  onTap: () async {
                    final earliest = DateTime(date.year, date.month, date.day + 1);
                    final initial = firstDue!;
                    final picked = await showDatePicker(context: context,
                      initialDate: initial.isBefore(earliest) ? earliest : initial,
                      firstDate: earliest, lastDate: DateTime(2100));
                    if (picked != null && context.mounted) {
                      refresh(() {
                        firstDue = picked;
                        autoFirstDue = picked == addInterestMonths(date, step);
                        error = null;
                      });
                    }
                  }),
                Text('Interest: ${debt.rate}% / ${debt.yearly ? 'Year' : 'Month'} · ${debt.reducing ? 'Reducing Balance' : 'Flat Interest'}'),
              ],
              const SizedBox(height: 12),
              TextFormField(initialValue: note, maxLines: 2,
                decoration: const InputDecoration(labelText: 'Note (optional)'),
                onChanged: (v) => note = v),
              const SizedBox(height: 12),
              Card(elevation: 0, color: const Color(0xFFEAF2FF),
                child: Padding(padding: const EdgeInsets.all(12), child: Column(children: [
                  _amountRow('Principal Received', debt.received),
                  _amountRow('New Principal Balance', (_parse(amount) ?? 0) - debt.received),
                ]))),
              if (error != null) Padding(padding: const EdgeInsets.only(top: 8),
                child: Text(error!, style: const TextStyle(color: Colors.red))),
              const SizedBox(height: 16),
              FilledButton(onPressed: () {
                if (!form.currentState!.validate()) return;
                try {
                  final edited = debt.revise(name: name.trim(), amount: _parse(amount)!,
                    date: date, dueDate: dueDate, note: note.trim(), firstInterestDue: firstDue);
                  Navigator.pop(sheet, edited);
                } on ArgumentError catch (e) {
                  refresh(() => error = 'Cannot save: ${e.message}. Check dates and existing payments.');
                }
              }, child: const Text('Save Changes')),
            ],
          )),
        ),
      ),
    );
    if (!mounted || result == null) return;
    await _save(_ledger.entries.map((e) => e.id == debt.id ? result : e).toList());
  }

  Future<void> _details(Receivable initial) async {
    if (!mounted) return;
    final id = initial.id;
    var changing = false;
    await Navigator.of(context).push<void>(MaterialPageRoute(builder: (_) =>
      StatefulBuilder(builder: (detail, refresh) {
        final debt = _ledger.entries.firstWhere((e) => e.id == id);
        Future<void> change(Future<void> Function() operation) async {
          if (changing || !mounted) return;
          refresh(() => changing = true);
          try {
            await operation();
          } finally {
            changing = false;
            if (detail.mounted) {
              refresh(() {});
            }
          }
        }
        return Scaffold(
          appBar: AppBar(title: Text(debt.name), actions: [
            IconButton(tooltip: 'Edit Receivable',
              icon: const Icon(Icons.edit_outlined),
              onPressed: changing ? null : () => change(() => _editReceivable(debt))),
          ]),
          body: SafeArea(child: ListView(padding: const EdgeInsets.all(16), children: [
            if (changing) const LinearProgressIndicator(),
            _balanceCard(debt),
            const SizedBox(height: 10),
            Card(elevation: 0, color: Colors.white, child: Padding(padding: const EdgeInsets.all(14),
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                const Text('Received · ပြန်ရပြီးငွေ', style: TextStyle(fontWeight: FontWeight.bold)),
                _amountRow('Principal Received', debt.received),
                if (debt.hasInterest) _amountRow('Interest Received', debt.interestReceived),
                const Divider(),
                _amountRow('Total Received', debt.received + debt.interestReceived),
              ]))),
            const SizedBox(height: 8),
            Wrap(spacing: 8, runSpacing: 8, children: [
              if (debt.outstanding > 0) FilledButton.icon(
                style: FilledButton.styleFrom(backgroundColor: _blue),
                onPressed: changing ? null : () => change(() => _entry(debt: debt)),
                icon: const Icon(Icons.account_balance_wallet_outlined), label: const Text('Receive Principal')),
              if (debt.interestOutstanding(_today) > 0) FilledButton.icon(
                style: FilledButton.styleFrom(backgroundColor: _green),
                onPressed: changing ? null : () => change(() => _entry(debt: debt, interestPayment: true)),
                icon: const Icon(Icons.percent), label: const Text('Receive Interest')),
            ]),
            const SizedBox(height: 16),
            const Text('Payment History', style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold)),
            if (debt.receipts.isEmpty) const ListTile(title: Text('No payments yet')),
            for (var i = debt.receipts.length - 1; i >= 0; i--)
              Card(elevation: 0, color: Colors.white, child: Padding(
                padding: const EdgeInsets.fromLTRB(12, 8, 4, 8),
                child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  CircleAvatar(
                    backgroundColor: (debt.receipts[i].interest ? _green : _blue).withValues(alpha: .10),
                    child: Icon(debt.receipts[i].interest ? Icons.percent : Icons.account_balance_wallet_outlined,
                      color: debt.receipts[i].interest ? _green : _blue)),
                  const SizedBox(width: 10),
                  Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Text(debt.receipts[i].interest ? 'Interest · အတိုး' : 'Principal · မူရင်း',
                      style: TextStyle(fontWeight: FontWeight.w600, color: debt.receipts[i].interest ? _green : _blue)),
                    Text(_date(debt.receipts[i].date), style: Theme.of(detail).textTheme.bodySmall),
                    if (debt.receipts[i].note.isNotEmpty) Text(debt.receipts[i].note),
                    Align(alignment: Alignment.centerRight, child: Text(_money(debt.receipts[i].amount),
                      textAlign: TextAlign.right, style: const TextStyle(fontWeight: FontWeight.bold))),
                  ])),
                  PopupMenuButton<String>(tooltip: 'Payment options',
                    enabled: !changing,
                    onSelected: (value) => change(() => _changePayment(debt, i, delete: value == 'delete')),
                    itemBuilder: (_) => const [
                      PopupMenuItem(value: 'edit', child: Text('Edit')),
                      PopupMenuItem(value: 'delete', child: Text('Delete')),
                    ]),
                ]),
              )),
            const SizedBox(height: 12),
            Card(elevation: 0, child: ExpansionTile(title: const Text('Loan Details'), children: [
              Padding(padding: const EdgeInsets.fromLTRB(16, 0, 16, 16), child: Column(
                crossAxisAlignment: CrossAxisAlignment.start, children: [
                  _amountRow('Original Principal', debt.amount),
                  Text('Start: ${_date(debt.date)}'),
                  if (debt.dueDate != null) Text('Principal Due: ${_date(debt.dueDate!)}'),
                  if (debt.hasInterest) ...[
                    Text('${debt.rate}% / ${debt.yearly ? 'Year' : 'Month'} · ${debt.reducing ? 'Reducing Balance' : 'Flat Interest'}'),
                    _amountRow('Next Period Interest', debt.nextPeriodInterest),
                    Text('First Interest Due: ${_date(debt.firstInterestDue!)}'),
                  ],
                  if (debt.note.isNotEmpty) Text(debt.note),
                ])),
            ])),
            if (debt.hasInterest) Card(elevation: 0, child: ExpansionTile(
              title: const Text('Interest Schedule'), children: [
                if (debt.schedule(_today).isEmpty) const ListTile(title: Text('No interest due yet')),
                for (final p in debt.schedule(_today).reversed) ListTile(
                  title: Text(_date(p.date)), subtitle: Text('Due: ${_money(p.amount)} · Paid: ${_money(p.received)}'),
                  trailing: Text(p.outstanding == 0 ? 'Paid' : _money(p.outstanding),
                    style: TextStyle(color: p.outstanding == 0 ? _green : Colors.red))),
              ])),
          ])),
        );
      }),
    ));
  }

  Future<void> _interestReport() async {
    var month = DateTime(_today.year, _today.month);
    await showDialog<void>(context: context, builder: (dialog) =>
      StatefulBuilder(builder: (context, update) => AlertDialog(
        title: const Text('Monthly Interest Report'), scrollable: true,
        content: Column(mainAxisSize: MainAxisSize.min, children: [
          Row(children: [
            IconButton(onPressed: () => update(() => month = DateTime(month.year, month.month - 1)),
              icon: const Icon(Icons.chevron_left)),
            Expanded(child: Center(child: Text(DateFormat('MMM yyyy').format(month)))),
            IconButton(onPressed: month.year == _today.year && month.month == _today.month ? null :
              () => update(() => month = DateTime(month.year, month.month + 1)),
              icon: const Icon(Icons.chevron_right)),
          ]),
          const Text('Interest Received'),
          Align(alignment: Alignment.centerRight, child: Text(_money(_ledger.interestReceivedInMonth(month)), style: Theme.of(context).textTheme.headlineSmall)),
          for (final e in _ledger.entries)
            for (final r in e.receipts.where((r) => r.interest && r.date.year == month.year && r.date.month == month.month))
              ListTile(contentPadding: EdgeInsets.zero, title: Text(e.name),
                subtitle: Text(_date(r.date)), trailing: Text(_money(r.amount))),
        ]),
        actions: [TextButton(onPressed: () => Navigator.pop(dialog), child: const Text('Close'))],
      )));
  }

  Widget _summary(String label, int value, Color color) => Expanded(child: Column(
    crossAxisAlignment: CrossAxisAlignment.start, children: [
      Text(label, style: const TextStyle(fontSize: 12)),
      const SizedBox(height: 4),
      Align(alignment: Alignment.centerRight, child: FittedBox(fit: BoxFit.scaleDown, alignment: Alignment.centerRight,
        child: Text(_money(value), style: TextStyle(fontWeight: FontWeight.bold, color: color)))),
    ],
  ));

  @override
  Widget build(BuildContext context) {
    final query = _search.text.trim().toLowerCase();
    final entries = _ledger.entries.where((e) =>
      (e.name.toLowerCase().contains(query) || e.note.toLowerCase().contains(query)) &&
      (_filter == 'All' || (_filter == 'Outstanding' && !e.paid) ||
       (_filter == 'Paid' && e.paid) || (_filter == 'Overdue' && e.overdue(_today))))
      .toList()..sort((a, b) => b.date.compareTo(a.date));
    return Scaffold(
      appBar: AppBar(title: const Text('My Receivables'), actions: [
        IconButton(tooltip: 'Monthly Interest Report', onPressed: _ready && !_busy ? _interestReport : null,
          icon: const Icon(Icons.bar_chart)),
      ]),
      floatingActionButton: _ready && !_busy ? FloatingActionButton.extended(
        onPressed: () => _entry(), icon: const Icon(Icons.add),
        label: const Text('Add Receivable')) : null,
      body: SafeArea(child: !_ready
        ? Center(child: _error == null ? const CircularProgressIndicator() : Column(
          mainAxisSize: MainAxisSize.min, children: [
            Text(_error!), TextButton(onPressed: _busy ? null : _load, child: const Text('Retry')),
          ]))
        : ListView(padding: const EdgeInsets.fromLTRB(16, 12, 16, 100), children: [
          Card(color: const Color(0xFFEAF2FF), elevation: 0,
            child: Padding(padding: const EdgeInsets.all(16), child: Column(
              crossAxisAlignment: CrossAxisAlignment.start, children: [
                const Text('Total Outstanding · ရရန်ကျန်ငွေ'),
                Align(alignment: Alignment.centerRight, child: FittedBox(fit: BoxFit.scaleDown,
                  child: Text(_money(_ledger.outstanding + _ledger.interestOutstanding(_today)),
                    style: const TextStyle(fontSize: 28, fontWeight: FontWeight.bold, color: _blue)))),
                const Divider(),
                _amountRow('Principal Balance', _ledger.outstanding),
                _amountRow('Interest Due', _ledger.interestOutstanding(_today)),
                const Divider(),
                Row(children: [
                  _summary('Principal Received', _ledger.received, _blue),
                  const SizedBox(width: 12),
                  _summary('Interest Received', _ledger.interestReceived, _green),
                ]),
              ]))),
          const SizedBox(height: 12),
          TextField(controller: _search, onChanged: (_) => setState(() {}),
            decoration: const InputDecoration(prefixIcon: Icon(Icons.search), hintText: 'Search by name')),
          const SizedBox(height: 10),
          Wrap(spacing: 6, children: [
            for (final f in ['Outstanding', 'All', 'Paid', 'Overdue'])
              ChoiceChip(label: Text(f), selected: _filter == f,
                onSelected: (_) => setState(() => _filter = f)),
          ]),
          if (_busy) const LinearProgressIndicator(),
          if (entries.isEmpty) const Padding(padding: EdgeInsets.all(24),
            child: Center(child: Text('No receivables found'))),
          for (final e in entries) Card(elevation: 0, color: Colors.white,
            child: ListTile(
              isThreeLine: e.hasInterest && e.dueDate != null,
              onTap: _busy ? null : () => _details(e),
              leading: CircleAvatar(child: Text(e.name.substring(0, 1))),
              title: Text(e.name, style: const TextStyle(fontWeight: FontWeight.bold)),
              subtitle: Text('${_date(e.date)} · ${e.paid ? 'Paid' : e.overdue(_today) ? 'Overdue' : 'Outstanding'}'
                '${e.hasInterest ? '\n${e.rate}% / ${e.yearly ? 'Year' : 'Month'}' : ''}'
                '${e.dueDate == null ? '' : '\nDue: ${_date(e.dueDate!)}'}'),
              trailing: Column(mainAxisAlignment: MainAxisAlignment.center,
                crossAxisAlignment: CrossAxisAlignment.end, children: [
                  Text(_money(e.totalOutstanding(_today)), style: TextStyle(fontWeight: FontWeight.bold,
                    color: e.overdue(_today) ? Colors.red : const Color(0xFF176B56))),
                  Text(e.hasInterest ? 'Interest: ${_money(e.interestOutstanding(_today))}' : 'of ${_money(e.amount)}', style: const TextStyle(fontSize: 11)),
                ]),
            )),
        ])),
    );
  }
}
