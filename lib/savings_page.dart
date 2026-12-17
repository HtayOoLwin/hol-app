import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:intl/intl.dart';
import 'savings_ledger.dart';

class SavingsPage extends StatefulWidget {
  const SavingsPage({super.key});
  @override
  State<SavingsPage> createState() => _SavingsPageState();
}

class _SavingsPageState extends State<SavingsPage> {
  static const _channel = MethodChannel('hol/savings');
  static const _green = Color(0xFF16834A);
  static const _red = Color(0xFFDC2626);
  static const _purple = Color(0xFF6840CD);
  final _format = NumberFormat.decimalPattern('en_US');
  final _today = DateUtils.dateOnly(DateTime.now());
  late DateTime _month = DateTime(_today.year, _today.month);
  late DateTime _selected = _today;
  SavingsLedger _ledger = SavingsLedger([]);
  bool _ready = false, _busy = false;
  String? _error;

  String _money(int amount) => '${_format.format(amount)} Ks';
  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final raw = await _channel.invokeMethod<String>('load');
      if (raw == null) throw StateError('Missing storage response');
      final ledger = SavingsLedger.decode(raw);
      if (!mounted) return;
      setState(() { _ledger = ledger; _ready = true; _error = null; });
    } catch (_) {
      if (mounted) setState(() => _error = 'Unable to load savings. Please retry.');
    }
  }

  Future<bool> _save(List<SavingsEntry> entries) async {
    if (!_ready || _busy) return false;
    final next = SavingsLedger(entries);
    if (!next.valid) {
      _message('Insufficient balance for this transaction date.');
      return false;
    }
    setState(() => _busy = true);
    try {
      final saved = await _channel.invokeMethod<bool>('save', next.encode());
      if (saved != true) throw StateError('Save failed');
      if (mounted) setState(() => _ledger = next);
      return true;
    } catch (_) {
      if (mounted) _message('Unable to save. Your previous data is unchanged.');
      return false;
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  void _message(String text) => ScaffoldMessenger.of(context)
      .showSnackBar(SnackBar(content: Text(text)));

  void _move(int delta) {
    setState(() {
      _month = DateTime(_month.year, _month.month + delta);
      _selected = DateUtils.isSameMonth(_month, _today) ? _today : _month;
    });
  }

  Future<void> _pickMonth() async {
    var year = _month.year;
    final picked = await showDialog<DateTime>(
      context: context,
      builder: (dialogContext) => StatefulBuilder(
        builder: (context, setDialogState) => AlertDialog(
          title: const Text('Select Month & Year'),
          scrollable: true,
          content: SizedBox(
            width: 320,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Row(children: [
                  IconButton(
                    tooltip: 'Previous year',
                    onPressed: year > 1900
                        ? () => setDialogState(() => year--) : null,
                    icon: const Icon(Icons.chevron_left),
                  ),
                  Expanded(child: DropdownButton<int>(
                    isExpanded: true,
                    value: year,
                    items: [
                      for (var y = _today.year; y >= 1900; y--)
                        DropdownMenuItem(value: y, child: Text('$y')),
                    ],
                    onChanged: (value) {
                      if (value != null) setDialogState(() => year = value);
                    },
                  )),
                  IconButton(
                    tooltip: 'Next year',
                    onPressed: year < _today.year
                        ? () => setDialogState(() => year++) : null,
                    icon: const Icon(Icons.chevron_right),
                  ),
                ]),
                const SizedBox(height: 12),
                Wrap(
                  spacing: 8,
                  runSpacing: 6,
                  alignment: WrapAlignment.center,
                  children: [
                    for (var month = 1; month <= 12; month++)
                      ChoiceChip(
                        label: Text(DateFormat.MMM().format(DateTime(year, month))),
                        selected: year == _month.year && month == _month.month,
                        onSelected: DateTime(year, month).isAfter(DateTime(_today.year, _today.month))
                            ? null
                            : (_) => Navigator.pop(dialogContext, DateTime(year, month)),
                      ),
                  ],
                ),
              ],
            ),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(dialogContext), child: const Text('Cancel')),
            TextButton(onPressed: () => Navigator.pop(dialogContext, DateTime(_today.year, _today.month)), child: const Text('This month')),
          ],
        ),
      ),
    );
    if (!mounted || picked == null) return;
    setState(() {
      _month = picked;
      _selected = DateUtils.isSameMonth(picked, _today) ? _today : picked;
    });
  }

  Future<void> _entry(bool deposit, {SavingsEntry? existing}) async {
    if (_busy || !_ready || _selected.isAfter(_today)) return;
    String amount = existing == null ? '' : _format.format(existing.amount);
    String note = existing?.note ?? '';
    final formKey = GlobalKey<FormState>();
    final date = existing?.date ?? _selected;
    final result = await showModalBottomSheet<SavingsEntry>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      builder: (sheetContext) => Padding(
        padding: EdgeInsets.fromLTRB(20, 24, 20, MediaQuery.viewInsetsOf(sheetContext).bottom + 24),
        child: SingleChildScrollView(
          child: Form(key: formKey, child: Column(mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              Text(existing != null ? 'Edit Transaction' : deposit ? 'Add Deposit' : 'Add Withdrawal',
                style: Theme.of(sheetContext).textTheme.titleLarge?.copyWith(color: deposit ? _green : _red)),
              const SizedBox(height: 12),
              Text(DateFormat('dd MMMM yyyy').format(date)),
              const SizedBox(height: 16),
              TextFormField(initialValue: amount, onChanged: (v) => amount = v, autofocus: true,
                keyboardType: TextInputType.number,
                textAlign: TextAlign.right,
                inputFormatters: [_SavingsAmountFormatter()],
                decoration: const InputDecoration(labelText: 'Amount (MMK)'),
                validator: (v) => (int.tryParse((v ?? '').replaceAll(',', '')) ?? 0) <= 0 ? 'Enter a positive amount' : null),
              const SizedBox(height: 12),
              TextFormField(initialValue: note, onChanged: (v) => note = v, maxLength: 250, maxLines: 2,
                decoration: const InputDecoration(labelText: 'Remark (optional)')),
              const SizedBox(height: 12),
              FilledButton(onPressed: () {
                if (!formKey.currentState!.validate()) return;
                Navigator.pop(sheetContext, SavingsEntry(date: date,
                  amount: int.parse(amount.replaceAll(',', '')), deposit: deposit, note: note.trim()));
              }, child: const Text('Save Transaction')),
            ])),
          ),
        ),
    );
    if (result == null || !mounted) return;
    final entries = [..._ledger.entries];
    if (existing == null) {
      entries.add(result);
    } else {
      final index = entries.indexOf(existing);
      if (index < 0) return;
      entries[index] = result;
    }
    await _save(entries);
  }

  Future<void> _delete(SavingsEntry entry) async {
    final confirmed = await showDialog<bool>(context: context, builder: (ctx) => AlertDialog(
      title: const Text('Delete transaction?'),
      content: Text('Remove ${_money(entry.amount)} from your savings records?'),
      actions: [
        TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancel')),
        FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Delete')),
      ],
    ));
    if (confirmed == true && mounted) {
      await _save([..._ledger.entries]..remove(entry));
    }
  }

  Widget _day(int day) {
    final date = DateTime(_month.year, _month.month, day);
    final entries = _ledger.day(date);
    final deposit = entries.any((e) => e.deposit);
    final withdraw = entries.any((e) => !e.deposit);
    final selected = DateUtils.isSameDay(date, _selected);
    final future = date.isAfter(_today);
    final color = deposit ? _green : withdraw ? _red : const Color(0xFFF3F4F6);
    return Semantics(button: true, selected: selected,
      label: '${DateFormat.yMMMd().format(date)}, ${deposit && withdraw ? "Deposit and withdrawal" : deposit ? "Deposit" : withdraw ? "Withdrawal" : "No transactions"}',
      child: InkWell(
        borderRadius: BorderRadius.circular(30),
        onTap: () => setState(() => _selected = date),
        child: Container(
          margin: const EdgeInsets.all(2),
          padding: const EdgeInsets.all(2),
          decoration: BoxDecoration(shape: BoxShape.circle,
            border: Border.all(color: selected ? _purple : Colors.transparent, width: 2)),
          child: Container(
            alignment: Alignment.center,
            decoration: BoxDecoration(shape: BoxShape.circle,
              color: color,
              gradient: deposit && withdraw ? const LinearGradient(colors: [_green, _green, _red, _red], stops: [0, .5, .5, 1]) : null),
            child: Text('$day', style: TextStyle(fontWeight: FontWeight.w600,
              color: deposit || withdraw ? Colors.white : future ? Colors.black26 : Colors.black87)),
          ),
        ),
      ),
    );
  }

  Widget _summary(String label, int amount, Color color) => Expanded(
    child: Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(color: color.withValues(alpha: .08), borderRadius: BorderRadius.circular(12)),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text(label, style: TextStyle(color: color, fontSize: 12)),
        const SizedBox(height: 6),
        Align(alignment: Alignment.centerRight, child: FittedBox(fit: BoxFit.scaleDown, alignment: Alignment.centerRight,
          child: Text(_money(amount), style: TextStyle(color: color, fontWeight: FontWeight.bold, fontSize: 20)))),
      ]),
    ),
  );

  @override
  Widget build(BuildContext context) {
    final monthly = _ledger.month(_month);
    final daily = _ledger.day(_selected);
    final deposits = monthly.where((e) => e.deposit).fold<int>(0, (sum, e) => sum + e.amount);
    final withdrawals = monthly.where((e) => !e.deposit).fold<int>(0, (sum, e) => sum + e.amount);
    final first = DateTime(_month.year, _month.month);
    final leading = first.weekday % 7;
    final days = DateUtils.getDaysInMonth(_month.year, _month.month);
    final canAdd = _ready && !_busy && !_selected.isAfter(_today);
    return Scaffold(
      appBar: AppBar(title: const Text('My Savings')),
      bottomNavigationBar: SafeArea(child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
        child: Row(children: [
          Expanded(child: FilledButton.icon(
            style: FilledButton.styleFrom(backgroundColor: _green),
            onPressed: canAdd ? () => _entry(true) : null,
            icon: const Icon(Icons.add_circle_outline), label: const Text('Deposit'))),
          const SizedBox(width: 12),
          Expanded(child: FilledButton.icon(
            style: FilledButton.styleFrom(backgroundColor: _red),
            onPressed: canAdd ? () => _entry(false) : null,
            icon: const Icon(Icons.remove_circle_outline), label: const Text('Withdraw'))),
        ]),
      )),
      body: !_ready ? Center(child: _error == null ? const CircularProgressIndicator() :
        Column(mainAxisSize: MainAxisSize.min, children: [
          Text(_error!), TextButton(onPressed: _load, child: const Text('Retry')),
        ])) : SafeArea(child: ListView(padding: const EdgeInsets.all(16), children: [
        Container(
          padding: const EdgeInsets.all(22),
          decoration: BoxDecoration(color: _purple, borderRadius: BorderRadius.circular(22)),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            const Row(children: [
              Expanded(child: Text('Current Savings Balance', style: TextStyle(color: Colors.white70))),
              Icon(Icons.account_balance_wallet_outlined, color: Colors.white),
            ]),
            const SizedBox(height: 10),
            Align(alignment: Alignment.centerRight, child: FittedBox(fit: BoxFit.scaleDown, alignment: Alignment.centerRight,
              child: Text(_money(_ledger.balance), style: const TextStyle(color: Colors.white, fontSize: 30, fontWeight: FontWeight.bold)))),
          ]),
        ),
        const SizedBox(height: 14),
        Card(elevation: 0, color: Colors.white, child: Padding(
          padding: const EdgeInsets.all(12),
          child: Column(children: [
            Row(children: [
              IconButton(tooltip: 'Previous month', onPressed: _month.year == 1900 && _month.month == 1 ? null : () => _move(-1), icon: const Icon(Icons.chevron_left)),
              Expanded(child: TextButton(
                onPressed: _pickMonth,
                child: Row(mainAxisAlignment: MainAxisAlignment.center, children: [
                  Flexible(child: Text(DateFormat.yMMMM().format(_month), textAlign: TextAlign.center,
                    style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 16))),
                  const Icon(Icons.arrow_drop_down),
                ]),
              )),
              IconButton(tooltip: 'Next month', onPressed: DateUtils.isSameMonth(_month, _today) ? null : () => _move(1), icon: const Icon(Icons.chevron_right)),
            ]),
            Row(children: [
              const Expanded(child: Text('Opening Balance')),
              Text(_money(_ledger.opening(_month)), style: const TextStyle(fontWeight: FontWeight.bold)),
            ]),
            const SizedBox(height: 12),
            Row(children: [_summary('Monthly Deposit', deposits, _green), const SizedBox(width: 8), _summary('Monthly Withdraw', withdrawals, _red)]),
            const Divider(height: 28),
            Row(children: ['Su','Mo','Tu','We','Th','Fr','Sa'].map((w) =>
              Expanded(child: Text(w, textAlign: TextAlign.center, style: const TextStyle(color: Colors.black54)))).toList()),
            const SizedBox(height: 8),
            GridView.builder(
              shrinkWrap: true, physics: const NeverScrollableScrollPhysics(),
              gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(crossAxisCount: 7),
              itemCount: leading + days,
              itemBuilder: (_, i) => i < leading ? const SizedBox.shrink() : _day(i - leading + 1),
            ),
            const SizedBox(height: 12),
            const Wrap(spacing: 12, runSpacing: 6, alignment: WrapAlignment.center, children: [
              Text('● Deposit', style: TextStyle(color: _green, fontSize: 12)),
              Text('● Withdrawal', style: TextStyle(color: _red, fontSize: 12)),
              Text('◐ Both', style: TextStyle(fontSize: 12)),
            ]),
          ]),
        )),
        const SizedBox(height: 14),
        Row(children: [
          Expanded(child: Text(DateFormat('dd MMMM yyyy').format(_selected),
            style: Theme.of(context).textTheme.titleMedium?.copyWith(fontWeight: FontWeight.bold))),
          Text('${daily.length} Transactions', style: const TextStyle(color: Colors.black54, fontSize: 12)),
        ]),
        const SizedBox(height: 8),
        if (daily.isEmpty) const Padding(padding: EdgeInsets.all(24),
          child: Center(child: Text('No transactions for this date'))),
        for (final e in daily) Card(elevation: 0, color: Colors.white, child: ListTile(
          leading: CircleAvatar(backgroundColor: (e.deposit ? _green : _red).withValues(alpha: .12),
            child: Icon(e.deposit ? Icons.south_west : Icons.north_east, color: e.deposit ? _green : _red)),
          title: Text(e.deposit ? 'Deposit' : 'Withdrawal'),
          subtitle: e.note.isEmpty ? null : Text(e.note),
          trailing: Row(mainAxisSize: MainAxisSize.min, children: [
            Text('${e.deposit ? '+' : '−'}${_money(e.amount)}', style: TextStyle(color: e.deposit ? _green : _red, fontWeight: FontWeight.bold)),
            PopupMenuButton<String>(enabled: !_busy, onSelected: (choice) {
              if (choice == 'edit') { _entry(e.deposit, existing: e); }
              else { _delete(e); }
            }, itemBuilder: (_) => const [
              PopupMenuItem(value: 'edit', child: Text('Edit')),
              PopupMenuItem(value: 'delete', child: Text('Delete')),
            ]),
          ]),
        )),
        if (_busy) const LinearProgressIndicator(),
      ])),
    );
  }
}

class _SavingsAmountFormatter extends TextInputFormatter {
  final NumberFormat _format = NumberFormat.decimalPattern('en_US');

  @override
  TextEditingValue formatEditUpdate(
    TextEditingValue oldValue, TextEditingValue newValue,
  ) {
    if (!newValue.composing.isCollapsed) return newValue;
    final digits = newValue.text.replaceAll(RegExp(r'[^0-9]'), '');
    if (digits.length > 12) return oldValue;
    if (digits.isEmpty) return const TextEditingValue(selection: TextSelection.collapsed(offset: 0));
    final formatted = _format.format(int.parse(digits));
    final offset = newValue.selection.extentOffset;
    if (offset < 0) {
      return TextEditingValue(text: formatted,
        selection: TextSelection.collapsed(offset: formatted.length));
    }
    final suffixDigits = newValue.text.substring(offset)
        .replaceAll(RegExp(r'[^0-9]'), '').length;
    var cursor = formatted.length;
    var remaining = suffixDigits;
    while (cursor > 0 && remaining > 0) {
      cursor--;
      if (formatted[cursor] != ',') remaining--;
    }
    if (newValue.text.length < oldValue.text.length &&
        digits == oldValue.text.replaceAll(',', '') &&
        cursor > 0 && formatted[cursor - 1] == ',') {
      cursor--;
    }
    return TextEditingValue(text: formatted,
      selection: TextSelection.collapsed(offset: cursor));
  }
}
