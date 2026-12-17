import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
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
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Unable to save. Please try again.')));
      return false;
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _entry({Receivable? debt}) async {
    if (!_ready || _busy) return;
    final form = GlobalKey<FormState>();
    String name = '', amount = '', note = '';
    var date = _today;
    DateTime? dueDate;
    final result = await showModalBottomSheet<Object>(
      context: context, isScrollControlled: true, useSafeArea: true,
      builder: (sheet) => StatefulBuilder(builder: (context, update) =>
        SingleChildScrollView(
          padding: EdgeInsets.fromLTRB(20, 20, 20,
            MediaQuery.viewInsetsOf(sheet).bottom + 24),
          child: Form(key: form, child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch, mainAxisSize: MainAxisSize.min,
            children: [
              Text(debt == null ? 'Add Receivable' : 'Receive Payment',
                style: Theme.of(context).textTheme.titleLarge),
              const SizedBox(height: 16),
              if (debt == null) TextFormField(
                decoration: const InputDecoration(labelText: 'Person / Customer'),
                onChanged: (v) => name = v,
                validator: (v) => v == null || v.trim().isEmpty ? 'Enter a name' : null,
              ) else Text('${debt.name} · Outstanding: ${_money(debt.outstanding)}'),
              const SizedBox(height: 12),
              TextFormField(
                decoration: const InputDecoration(labelText: 'Amount', suffixText: 'MMK'),
                keyboardType: TextInputType.number,
                inputFormatters: [FilteringTextInputFormatter.allow(RegExp(r'[0-9,]'))],
                onChanged: (v) => amount = v,
                validator: (v) {
                  final value = _parse(v ?? '');
                  if (value == null || value <= 0) return 'Enter a positive amount';
                  if (debt != null && value > debt.outstanding) return 'Exceeds outstanding';
                  return null;
                },
              ),
              const SizedBox(height: 8),
              ListTile(contentPadding: EdgeInsets.zero,
                leading: const Icon(Icons.calendar_today_outlined),
                title: const Text('Transaction date'), subtitle: Text(_date(date)),
                onTap: () async {
                  final picked = await showDatePicker(context: context,
                    initialDate: date, firstDate: debt?.date ?? DateTime(1900),
                    lastDate: _today);
                  if (picked != null && context.mounted) update(() {
                    date = picked;
                    if (dueDate?.isBefore(date) ?? false) dueDate = null;
                  });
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
              TextFormField(decoration: const InputDecoration(labelText: 'Note (optional)'),
                maxLines: 2, onChanged: (v) => note = v),
              const SizedBox(height: 16),
              FilledButton(onPressed: () {
                if (!form.currentState!.validate()) return;
                final value = _parse(amount)!;
                Navigator.pop(sheet, debt == null
                  ? Receivable(id: DateTime.now().microsecondsSinceEpoch.toString(),
                      name: name.trim(), amount: value, date: date, dueDate: dueDate, note: note.trim())
                  : Receipt(date: date, amount: value, note: note.trim()));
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
      await _save(_ledger.entries.map((e) => e.id == debt.id ? e.receive(result) : e).toList());
    }
  }

  Future<void> _details(Receivable debt) async {
    await showDialog<void>(context: context, builder: (context) => AlertDialog(
      title: Text(debt.name), scrollable: true,
      content: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min,
        children: [
          Text('Original: ${_money(debt.amount)}'),
          Text('Received: ${_money(debt.received)}'),
          Text('Outstanding: ${_money(debt.outstanding)}'),
          Text('Date: ${_date(debt.date)}'),
          if (debt.dueDate != null) Text('Due: ${_date(debt.dueDate!)}'),
          if (debt.note.isNotEmpty) Text(debt.note),
          const Divider(),
          const Text('Payment history', style: TextStyle(fontWeight: FontWeight.bold)),
          if (debt.receipts.isEmpty) const Text('No payments yet'),
          for (final r in debt.receipts) ListTile(contentPadding: EdgeInsets.zero,
            title: Text(_money(r.amount)),
            subtitle: Text('${_date(r.date)}${r.note.isEmpty ? '' : ' · ${r.note}'}')),
        ]),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context), child: const Text('Close')),
        if (!debt.paid) FilledButton(onPressed: () {
          Navigator.pop(context);
          _entry(debt: debt);
        }, child: const Text('Receive Payment')),
      ],
    ));
  }

  Widget _summary(String label, int value, Color color) => Expanded(child: Column(
    crossAxisAlignment: CrossAxisAlignment.start, children: [
      Text(label, style: const TextStyle(fontSize: 12)),
      const SizedBox(height: 4),
      FittedBox(fit: BoxFit.scaleDown, alignment: Alignment.centerLeft,
        child: Text(_money(value), style: TextStyle(fontWeight: FontWeight.bold, color: color))),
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
      appBar: AppBar(title: const Text('My Receivables')),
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
                const Text('Total Outstanding · ရရန်ကျန်ငွေ'),
                const SizedBox(height: 6),
                FittedBox(fit: BoxFit.scaleDown, child: Text(_money(_ledger.outstanding),
                  style: const TextStyle(fontSize: 30, fontWeight: FontWeight.bold, color: Color(0xFF176B56)))),
                const Divider(height: 24),
                Row(children: [
                  _summary('Total receivable', _ledger.total, Colors.black87),
                  const SizedBox(width: 12),
                  _summary('Received', _ledger.received, const Color(0xFF176B56)),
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
              onTap: _busy ? null : () => _details(e),
              leading: CircleAvatar(child: Text(e.name.substring(0, 1))),
              title: Text(e.name, style: const TextStyle(fontWeight: FontWeight.bold)),
              subtitle: Text('${_date(e.date)} · ${e.paid ? 'Paid' : e.overdue(_today) ? 'Overdue' : 'Outstanding'}'
                '${e.dueDate == null ? '' : '\nDue: ${_date(e.dueDate!)}'}'),
              trailing: Column(mainAxisAlignment: MainAxisAlignment.center,
                crossAxisAlignment: CrossAxisAlignment.end, children: [
                  Text(_money(e.outstanding), style: TextStyle(fontWeight: FontWeight.bold,
                    color: e.overdue(_today) ? Colors.red : const Color(0xFF176B56))),
                  Text('of ${_money(e.amount)}', style: const TextStyle(fontSize: 11)),
                ]),
            )),
        ])),
    );
  }
}
