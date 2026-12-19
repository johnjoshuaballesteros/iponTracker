import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:sqflite/sqflite.dart';
import 'data.dart';
import 'logic.dart';
import 'main.dart' show green;
import 'screens.dart';
import 'ui.dart';

/// Backup is plain JSON on the clipboard; restore replaces everything or nothing.
Future<void> backup(BuildContext context) async {
  final d = await Store.db;
  await Clipboard.setData(ClipboardData(text: jsonEncode({for (final t in ['goal', 'tx', 'expense', 'lim', 'bill', 'ledger', 'ledger_pay', 'history', 'xfer']) t: await d.query(t)})));
  if (context.mounted) toast(context, tr('Backup copied. Paste and save it somewhere safe.', 'Nakopya ang backup. I-paste at itago sa ligtas na lugar.'));
}

Future<void> restore(BuildContext context) async {
  var text = '';
  final yes = await showDialog<bool>(context: context, builder: (c) => AlertDialog(
      title: Text(tr('Restore backup', 'Ibalik ang backup')),
      content: TextField(maxLines: 5, onChanged: (v) => text = v,
          decoration: InputDecoration(labelText: tr('Paste here. Current data will be replaced.', 'I-paste dito. Mapapalitan ang data.'))),
      actions: [
        TextButton(onPressed: () => Navigator.pop(c, false), child: Text(tr('Cancel', 'Kanselahin'))),
        FilledButton(onPressed: () => Navigator.pop(c, true), child: Text(tr('Restore', 'Ibalik'))),
      ]));
  if (yes != true) return;
  try {
    final data = jsonDecode(text) as Map<String, dynamic>;
    if (data['goal'] is! List || data['tx'] is! List) throw const FormatException();
    await (await Store.db).transaction((x) async {
      for (final t in ['goal', 'tx', 'expense', 'lim', 'bill', 'ledger', 'ledger_pay', 'history', 'xfer']) {
        await x.delete(t);
        for (final row in (data[t] as List? ?? [])) {
          await x.insert(t, Map<String, Object?>.from(row as Map));
        }
      }
    });
  } catch (_) {
    if (context.mounted) toast(context, tr('Invalid backup. Nothing changed.', 'Mali ang backup. Walang binago.'));
  }
}

const _cats = ['Food', 'Transport', 'Bills', 'Load', 'Wants', 'Other'];
const _icons = {'Income': Icons.payments, 'Food': Icons.restaurant, 'Transport': Icons.directions_bus, 'Bills': Icons.receipt_long,
  'Load': Icons.phone_android, 'Wants': Icons.shopping_bag, 'Other': Icons.more_horiz};

class BudgetScreen extends StatefulWidget {
  const BudgetScreen({super.key});
  @override
  createState() => _Budget();
}

class _Budget extends State<BudgetScreen> {
  List<Map<String, Object?>> rows = [];
  Map<String, int> lims = {};
  int wallet = 0;
  Map<String, int> accounts = {};
  var month = DateTime(DateTime.now().year, DateTime.now().month);

  @override
  void initState() {
    super.initState();
    load();
  }

  Future<void> load() async {
    final next = DateTime(month.year, month.month + 1), d = await Store.db;
    final r = await d.query('expense', where: 'at>=? AND at<?', whereArgs: [month.millisecondsSinceEpoch, next.millisecondsSinceEpoch], orderBy: 'at DESC');
    final l = await d.query('lim'), w = await Store.balances();
    if (mounted) setState(() { rows = r; lims = {for (final x in l) x['category'] as String: x['amount'] as int}; accounts = w; wallet = w.values.fold(0, (a, b) => a + b); });
  }

  String name(String c) => tr(c, const {'Income': 'Kita', 'Food': 'Pagkain', 'Transport': 'Pamasahe', 'Bills': 'Bayarin', 'Load': 'Load', 'Wants': 'Luho', 'Other': 'Iba pa'}[c] ?? c);

  Future<void> sheet({Map<String, Object?>? edit}) async {
    var cat = edit?['category'] as String? ?? 'Food', acct = edit?['acct'] as String? ?? 'cash', amount = edit == null ? '' : plain(edit['amount'] as int), note = edit?['note'] as String? ?? '';
    String? error;
    final ok = await showModalBottomSheet<bool>(context: context, isScrollControlled: true, showDragHandle: true, builder: (c) => StatefulBuilder(
        builder: (c, set) => Padding(
            padding: EdgeInsets.fromLTRB(16, 0, 16, 16 + MediaQuery.of(c).viewInsets.bottom),
            child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(cat == 'Income' ? tr('Received in', 'Natanggap sa') : tr('Pay from', 'Kunin mula sa')),
              Wrap(spacing: 8, children: [for (final a in accts) ChoiceChip(label: Text(acctName(a)), selected: acct == a, onSelected: (_) => set(() => acct = a))]),
              const SizedBox(height: 12),
              TextFormField(initialValue: amount, autofocus: true, keyboardType: number, onChanged: (v) => amount = v,
                  decoration: InputDecoration(labelText: tr('Amount', 'Halaga'), prefixText: '₱ ', errorText: error)),
              if (cat != 'Income') ...[
                const SizedBox(height: 12),
                Wrap(spacing: 8, children: [
                  for (final k in _cats)
                    ChoiceChip(avatar: Icon(_icons[k], size: 18), label: Text(name(k)), selected: cat == k, onSelected: (_) => set(() => cat = k)),
                ]),
              ],
              const SizedBox(height: 12),
              TextFormField(initialValue: note, maxLength: 80, onChanged: (v) => note = v, decoration: InputDecoration(labelText: tr('Note (optional)', 'Note (opsyonal)'))),
              const SizedBox(height: 16),
              SizedBox(width: double.infinity, child: FilledButton(child: Text(tr('Save', 'I-save')), onPressed: () {
                final v = parseMoney(amount);
                if (v == null || v <= 0) return set(() => error = tr('Enter an amount above 0', 'Maglagay ng halagang higit sa 0'));
                Navigator.pop(c, true);
              })),
            ]))));
    if (ok != true) return;
    final row = {'category': cat, 'amount': parseMoney(amount)!, 'note': note.trim(), 'acct': acct};
    if (!mounted || !await sure(context, edit == null ? tr('Add this entry?', 'Idagdag ito?') : tr('Save changes?', 'I-save ang pagbabago?'), '${name(cat)}: ${money('₱', row['amount'] as int)} · ${acctName(acct)}')) return;
    try {
      await Store.guarded((t) async {
        if (edit == null) {
          await t.insert('expense', {...row, 'at': DateTime.now().millisecondsSinceEpoch});
        } else {
          await t.update('expense', row, where: 'id=?', whereArgs: [edit['id']]);
        }
      });
    } catch (err) {
      if (mounted) toast(context, err);
      return;
    }
    if (edit == null) month = DateTime(DateTime.now().year, DateTime.now().month);
    await load();
    final over = rows.where((x) => x['category'] == cat).fold(0, (a, x) => a + (x['amount'] as int)) > (lims[cat] ?? 1 << 40);
    if (over && mounted) toast(context, '${tr('Over budget', 'Lampas sa badyet')}: ${name(cat)}');
  }

  Future<void> remove(Map<String, Object?> x) async {
    setState(() => rows = rows.where((r) => r['id'] != x['id']).toList());
    try {
      await Store.guarded((t) async { await t.delete('expense', where: 'id=?', whereArgs: [x['id']]); });
    } catch (err) {
      await load();
      if (mounted) toast(context, err);
      return;
    }
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(tr('Entry deleted', 'Nabura ang tala')),
        action: SnackBarAction(label: tr('Undo', 'Ibalik'), onPressed: () async {
          try {
            await Store.guarded((t) async { await t.insert('expense', x); });
          } catch (err) {
            if (mounted) toast(context, err);
          }
          await load();
        })));
  }

  Future<void> split() async {
    final r = await ask(context, tr('Salary to divide', 'Sweldong hahatiin'));
    if (r == null || !mounted) return;
    String p(int n) => money('₱', r.$1 * n ~/ 100);
    await showDialog(context: context, builder: (c) => AlertDialog(title: Text(tr('Suggested split', 'Mungkahing hati')),
        content: Text('${tr('Needs (food, transport, bills)', 'Kailangan (pagkain, pamasahe, bayarin)')} 50%: ${p(50)}\n'
            '${tr('Wants', 'Luho')} 30%: ${p(30)}\n${tr('Savings', 'Ipon')} 20%: ${p(20)}')));
  }

  @override
  Widget build(BuildContext context) {
    final err = Theme.of(context).colorScheme.error;
    final totals = <String, int>{};
    for (final x in rows) {
      totals.update(x['category'] as String, (v) => v + (x['amount'] as int), ifAbsent: () => x['amount'] as int);
    }
    final income = totals.remove('Income') ?? 0, spent = totals.values.fold(0, (a, b) => a + b);
    final sorted = totals.entries.toList()..sort((a, b) => b.value - a.value);
    void move(int n) {
      month = DateTime(month.year, month.month + n);
      load();
    }

    final entries = <Widget>[];
    String? last;
    for (final x in rows) {
      final d = key(DateTime.fromMillisecondsSinceEpoch(x['at'] as int)), cat = x['category'] as String, inc = cat == 'Income', note = x['note'] as String? ?? '';
      if (d != last) {
        entries.add(Padding(padding: const EdgeInsets.fromLTRB(4, 16, 4, 4), child: Text(d, style: Theme.of(context).textTheme.labelLarge)));
        last = d;
      }
      entries.add(Dismissible(
          key: ValueKey(x['id']), direction: DismissDirection.endToStart, onDismissed: (_) => remove(x),
          confirmDismiss: (_) => sure(context, tr('Delete this entry?', 'Burahin ito?'), '${name(cat)}: ${money('₱', x['amount'] as int)}', true),
          background: Container(color: err, alignment: Alignment.centerRight, padding: const EdgeInsets.only(right: 16), child: const Icon(Icons.delete, color: Colors.white)),
          child: Card(child: ListTile(
              leading: CircleAvatar(child: Icon(_icons[cat])), title: Text(name(cat)), subtitle: Text('${acctName(x['acct'] as String? ?? 'cash')}${note.isEmpty ? '' : ' · $note'}'),
              trailing: Text('${inc ? '+' : '-'}${money('₱', x['amount'] as int)}', style: TextStyle(color: inc ? green : err, fontWeight: FontWeight.bold)),
              onTap: () => sheet(edit: x)))));
    }

    return Scaffold(
      floatingActionButton: FloatingActionButton.extended(onPressed: sheet, icon: const Icon(Icons.add), label: Text(tr('Add', 'Magdagdag'))),
      body: ListView(padding: const EdgeInsets.fromLTRB(16, 8, 16, 96), children: [
        Row(mainAxisAlignment: MainAxisAlignment.center, children: [
          IconButton(onPressed: () => move(-1), icon: const Icon(Icons.chevron_left)),
          Text(key(month).substring(0, 7), style: Theme.of(context).textTheme.titleMedium),
          IconButton(onPressed: () => move(1), icon: const Icon(Icons.chevron_right)),
          IconButton(tooltip: tr('Salary split', 'Hati ng sahod'), icon: const Icon(Icons.call_split), onPressed: split),
        ]),
        Card(child: Padding(padding: const EdgeInsets.all(16), child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(tr('Available to spend (My money)', 'Magagamit (Pera ko)')),
          Text(money('₱', wallet), style: Theme.of(context).textTheme.headlineMedium?.copyWith(color: green)),
          Text([for (final a in accts) '${acctName(a)} ${money('₱', accounts[a] ?? 0)}'].join('  ·  '), style: const TextStyle(fontSize: 12)),
          const SizedBox(height: 8),
          if (income > 0) LinearProgressIndicator(value: (spent / income).clamp(0, 1).toDouble(), minHeight: 10, color: spent > income ? err : green),
          const SizedBox(height: 8),
          Text('${tr('Income this month', 'Kita ngayong buwan')}: ${money('₱', income)}   ${tr('Spent', 'Gastos')}: ${money('₱', spent)}'),
          if (income == 0) Text(tr('No income recorded this month. Spending comes from your account balances.', 'Walang kita na naitala ngayong buwan. Sa laman ng mga account kinukuha ang gastos.'), style: const TextStyle(fontSize: 12)),
        ]))),
        if (sorted.isNotEmpty) Padding(padding: const EdgeInsets.only(top: 12), child: Text(tr('Where it went (tap to set a monthly limit)', 'Saan napunta (pindutin para maglagay ng buwanang limit)'), style: Theme.of(context).textTheme.titleSmall)),
        for (final e in sorted)
          ListTile(
              leading: Icon(_icons[e.key]),
              title: Text('${name(e.key)}: ${money('₱', e.value)}${lims[e.key] == null ? '' : ' / ${money('₱', lims[e.key]!)}'}',
                  style: TextStyle(color: e.value > (lims[e.key] ?? 1 << 40) ? err : null)),
              subtitle: LinearProgressIndicator(value: (e.value / (lims[e.key] ?? spent)).clamp(0, 1).toDouble(), minHeight: 8,
                  color: e.value > (lims[e.key] ?? 1 << 40) ? err : null),
              onTap: () async {
                final r = await ask(context, '${tr('Limit for', 'Limit sa')} ${name(e.key)}', amount: lims[e.key]);
                if (r == null) return;
                if (!mounted || !await sure(context, tr('Set limit?', 'Ilagay ang limit?'), '${name(e.key)}: ${money('₱', r.$1)}')) return;
                await (await Store.db).insert('lim', {'category': e.key, 'amount': r.$1}, conflictAlgorithm: ConflictAlgorithm.replace);
                await load();
              }),
        if (rows.isEmpty) Padding(padding: const EdgeInsets.only(top: 48), child: Text(tr('No entries yet. Tap Add.', 'Wala pang tala. Pindutin ang Magdagdag.'), textAlign: TextAlign.center)),
        ...entries,
      ]),
    );
  }
}

class ReportScreen extends StatefulWidget {
  const ReportScreen({super.key});
  @override
  createState() => _Report();
}

class _Report extends State<ReportScreen> {
  var year = DateTime.now().year;
  var spent = List.filled(12, 0), saved = List.filled(12, 0);

  @override
  void initState() {
    super.initState();
    load();
  }

  Future<void> load() async {
    final d = await Store.db, a = DateTime(year).millisecondsSinceEpoch, b = DateTime(year + 1).millisecondsSinceEpoch;
    final s = List.filled(12, 0), v = List.filled(12, 0);
    for (final x in await d.query('expense', where: "at>=? AND at<? AND category!='Income'", whereArgs: [a, b])) {
      s[DateTime.fromMillisecondsSinceEpoch(x['at'] as int).month - 1] += x['amount'] as int;
    }
    for (final x in await d.query('tx', where: "type='in' AND COALESCE(note,'') NOT LIKE '↔%' AND at>=? AND at<?", whereArgs: [a, b])) {
      v[DateTime.fromMillisecondsSinceEpoch(x['at'] as int).month - 1] += x['amount'] as int;
    }
    if (mounted) setState(() { spent = s; saved = v; });
  }

  @override
  Widget build(BuildContext context) {
    final top = [...spent, ...saved, 1].reduce((a, b) => a > b ? a : b);
    final red = Theme.of(context).colorScheme.error;
    Widget bar(int v, Color c) => Container(width: 8, height: v / top * 150, color: c);
    return Scaffold(
      appBar: AppBar(title: Text(tr('Report', 'Ulat'))),
      body: ListView(padding: const EdgeInsets.all(16), children: [
        Row(mainAxisAlignment: MainAxisAlignment.center, children: [
          IconButton(onPressed: () { year--; load(); }, icon: const Icon(Icons.chevron_left)),
          Text('$year'),
          IconButton(onPressed: () { year++; load(); }, icon: const Icon(Icons.chevron_right)),
        ]),
        SizedBox(height: 180, child: Row(crossAxisAlignment: CrossAxisAlignment.end, children: [
          for (var m = 0; m < 12; m++)
            Expanded(child: Column(mainAxisAlignment: MainAxisAlignment.end, children: [
              Row(crossAxisAlignment: CrossAxisAlignment.end, mainAxisAlignment: MainAxisAlignment.center, children: [bar(saved[m], green), bar(spent[m], red)]),
              Text('${m + 1}', style: const TextStyle(fontSize: 11)),
            ])),
        ])),
        const SizedBox(height: 16),
        Text('${tr('Saved', 'Naipon')}: ${money('₱', saved.fold(0, (a, b) => a + b))}', style: const TextStyle(color: green)),
        Text('${tr('Spent', 'Nagastos')}: ${money('₱', spent.fold(0, (a, b) => a + b))}', style: TextStyle(color: red)),
      ]),
    );
  }
}
