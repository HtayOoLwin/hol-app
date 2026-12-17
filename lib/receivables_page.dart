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

  Future<void> _details(Receivable debt) async {
    final action = await Navigator.of(context).push<String>(MaterialPageRoute(builder: (context) =>
      Scaffold(
        appBar: AppBar(title: Text(debt.name)),
        body: SafeArea(child: ListView(padding: const EdgeInsets.all(16), children: [
          if (debt.hasInterest) Text('${debt.rate}% / ${debt.yearly ? 'Year' : 'Month'} · ${debt.reducing ? 'Reducing Balance' : 'Flat Interest'}'),
          Card(elevation: 0, child: Padding(padding: const EdgeInsets.all(16),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              _amountRow('Original Principal', debt.amount),
              _amountRow('Principal Received', debt.received),
              _amountRow('Outstanding Principal', debt.outstanding),
              if (debt.hasInterest) ...[
                _amountRow('Next Period Interest', debt.nextPeriodInterest),
                _amountRow('Outstanding Interest', debt.interestOutstanding(_today)),
                _amountRow('Interest Received', debt.interestReceived),
              ],
              const Divider(),
              const Text('Total Outstanding'),
              Align(alignment: Alignment.centerRight, child: Text(_money(debt.totalOutstanding(_today)), style: Theme.of(context).textTheme.headlineSmall)),
              Text('Start: ${_date(debt.date)}'),
              if (debt.dueDate != null) Text('Principal Due: ${_date(debt.dueDate!)}'),
              if (debt.firstInterestDue != null) Text('First Interest Due: ${_date(debt.firstInterestDue!)}'),
              if (debt.note.isNotEmpty) Text(debt.note),
            ]))),
          Wrap(spacing: 8, runSpacing: 8, children: [
            if (debt.outstanding > 0) FilledButton(onPressed: () => Navigator.pop(context, 'principal'),
              child: const Text('Receive Principal')),
            if (debt.interestOutstanding(_today) > 0) FilledButton(onPressed: () => Navigator.pop(context, 'interest'),
              child: const Text('Receive Interest')),
          ]),
          if (debt.hasInterest) ...[
            const SizedBox(height: 16),
            const Text('Interest Schedule', style: TextStyle(fontWeight: FontWeight.bold)),
            if (debt.schedule(_today).isEmpty) const ListTile(title: Text('No interest due yet')),
            for (final p in debt.schedule(_today).reversed) ListTile(
              title: Text(_date(p.date)), subtitle: Text('Due: ${_money(p.amount)} · Paid: ${_money(p.received)}'),
              trailing: Text(p.outstanding == 0 ? 'Paid' : 'Due: ${_money(p.outstanding)}',
                style: TextStyle(color: p.outstanding == 0 ? Colors.green : Colors.red))),
          ],
          const Divider(),
          const Text('Payment History', style: TextStyle(fontWeight: FontWeight.bold)),
          if (debt.receipts.isEmpty) const Text('No payments yet'),
          for (final r in debt.receipts.reversed) ListTile(
            leading: Icon(r.interest ? Icons.percent : Icons.account_balance_wallet_outlined),
            title: Text(r.interest ? 'Interest' : 'Principal'),
            trailing: Text(_money(r.amount), textAlign: TextAlign.right),
            subtitle: Text('${_date(r.date)}${r.note.isEmpty ? '' : ' · ${r.note}'}')),
        ])),
      )));
    if (!mounted || action == null) return;
    await _entry(debt: debt, interestPayment: action == 'interest');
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
          Card(color: const Color(0xFFE2F2EB), elevation: 0,
            child: Padding(padding: const EdgeInsets.all(18), child: Column(
              crossAxisAlignment: CrossAxisAlignment.start, children: [
                const Text('Outstanding Principal · မူရင်းကျန်ငွေ'),
                const SizedBox(height: 6),
                Align(alignment: Alignment.centerRight, child: FittedBox(fit: BoxFit.scaleDown, child: Text(_money(_ledger.outstanding),
                  style: const TextStyle(fontSize: 30, fontWeight: FontWeight.bold, color: Color(0xFF176B56))))),
                const Divider(height: 24),
                Row(children: [
                  _summary('Interest Due', _ledger.interestOutstanding(_today), Colors.orange.shade900),
                  const SizedBox(width: 12),
                  _summary('Interest Received', _ledger.interestReceived, const Color(0xFF176B56)),
                ]),
                const Divider(height: 24),
                const Text('Total Amount to Receive'),
                Align(alignment: Alignment.centerRight, child: Text(_money(_ledger.outstanding + _ledger.interestOutstanding(_today)),
                  style: Theme.of(context).textTheme.titleLarge)),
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
