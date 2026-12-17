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
  await Clipboard.setData(ClipboardData(text: jsonEncode({for (final t in ['goal', 'tx', 'expense', 'lim']) t: await d.query(t)})));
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
    await (await Store.db).transaction((x) async {
      for (final t in ['goal', 'tx', 'expense', 'lim']) {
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

class BudgetScreen extends StatefulWidget {
  const BudgetScreen({super.key});
  @override
  createState() => _Budget();
}

class _Budget extends State<BudgetScreen> {
  List<Map<String, Object?>> rows = [];
  Map<String, int> lims = {};
  var month = DateTime(DateTime.now().year, DateTime.now().month);

  @override
  void initState() {
    super.initState();
    load();
  }

  Future<void> load() async {
    final next = DateTime(month.year, month.month + 1);
    final r = await (await Store.db).query('expense', where: 'at>=? AND at<?',
        whereArgs: [month.millisecondsSinceEpoch, next.millisecondsSinceEpoch], orderBy: 'at DESC');
    final l = await (await Store.db).query('lim');
    if (mounted) setState(() { rows = r; lims = {for (final x in l) x['category'] as String: x['amount'] as int}; });
  }

  String name(String c) => tr(c, const {'Income': 'Kita', 'Food': 'Pagkain', 'Transport': 'Pamasahe', 'Bills': 'Bayarin', 'Load': 'Load', 'Wants': 'Luho', 'Other': 'Iba pa'}[c] ?? c);

  Future<void> add() async {
    final c = await showDialog<String>(context: context, builder: (d) => SimpleDialog(title: Text(tr('Category', 'Kategorya')), children: [
          for (final c in ['Income', 'Food', 'Transport', 'Bills', 'Load', 'Wants', 'Other'])
            SimpleDialogOption(onPressed: () => Navigator.pop(d, c), child: Text(name(c))),
        ]));
    if (c == null || !mounted) return;
    final r = await ask(context, name(c), reason: c == 'Other');
    if (r == null) return;
    await (await Store.db).insert('expense', {'category': c, 'amount': r.$1, 'note': r.$2, 'at': DateTime.now().millisecondsSinceEpoch});
    month = DateTime(DateTime.now().year, DateTime.now().month);
    await load();
    final over = rows.where((x) => x['category'] == c).fold(0, (a, x) => a + (x['amount'] as int)) > (lims[c] ?? 1 << 40);
    if (over && mounted) toast(context, '${tr('Over budget', 'Lampas sa badyet')}: ${name(c)}');
  }

  Future<void> split() async {
    final r = await ask(context, tr('Salary to divide', 'Sweldong hahatiin'));
    if (r == null || !mounted) return;
    String p(int n) => money('₱', r.$1 * n ~/ 100);
    await showDialog(context: context, builder: (c) => AlertDialog(title: Text(tr('Suggested split', 'Mungkahing hati')),
        content: Text('${tr('Needs (food, transport, bills)', 'Kailangan (pagkain, pamasahe, bayarin)')} 50%: ${p(50)}\n'
            '${tr('Wants', 'Luho')} 30%: ${p(30)}\n${tr('Savings', 'Ipon')} 20%: ${p(20)}')));
  }

  Future<void> remove(int id) async {
    final yes = await showDialog<bool>(context: context, builder: (c) => AlertDialog(title: Text(tr('Delete this entry?', 'Burahin ito?')), actions: [
          TextButton(onPressed: () => Navigator.pop(c, false), child: Text(tr('Cancel', 'Kanselahin'))),
          FilledButton(onPressed: () => Navigator.pop(c, true), child: Text(tr('Delete', 'Burahin'))),
        ]));
    if (yes != true) return;
    await (await Store.db).delete('expense', where: 'id=?', whereArgs: [id]);
    await load();
  }

  @override
  Widget build(BuildContext context) {
    final totals = <String, int>{};
    for (final x in rows) {
      totals.update(x['category'] as String, (v) => v + (x['amount'] as int), ifAbsent: () => x['amount'] as int);
    }
    final income = totals.remove('Income') ?? 0;
    final spent = totals.values.fold(0, (a, b) => a + b);
    final sorted = totals.entries.toList()..sort((a, b) => b.value - a.value);
    void move(int n) {
      month = DateTime(month.year, month.month + n);
      load();
    }

    return Scaffold(
      appBar: AppBar(title: Text(tr('Budget', 'Badyet')), actions: [
        IconButton(tooltip: tr('Salary split', 'Hati ng sahod'), icon: const Icon(Icons.call_split), onPressed: split),
        IconButton(tooltip: tr('Report', 'Ulat'), icon: const Icon(Icons.bar_chart),
            onPressed: () => Navigator.push(context, MaterialPageRoute(builder: (_) => const ReportScreen()))),
      ]),
      floatingActionButton: FloatingActionButton(onPressed: add, child: const Icon(Icons.add)),
      body: ListView(padding: const EdgeInsets.fromLTRB(16, 16, 16, 96), children: [
        Row(mainAxisAlignment: MainAxisAlignment.center, children: [
          IconButton(onPressed: () => move(-1), icon: const Icon(Icons.chevron_left)),
          Text(key(month).substring(0, 7)),
          IconButton(onPressed: () => move(1), icon: const Icon(Icons.chevron_right)),
        ]),
        Card(child: ListTile(title: Text('${tr('Spent', 'Nagastos')}: ${money('₱', spent)}'),
            subtitle: Text('${tr('Income', 'Kita')}: ${money('₱', income)}\n${tr('Left', 'Natira')}: ${money('₱', income - spent)}'))),
        for (final e in sorted)
          ListTile(
              title: Text('${name(e.key)}: ${money('₱', e.value)}${lims[e.key] == null ? '' : ' / ${money('₱', lims[e.key]!)}'}',
                  style: TextStyle(color: e.value > (lims[e.key] ?? 1 << 40) ? Theme.of(context).colorScheme.error : null)),
              subtitle: LinearProgressIndicator(value: (e.value / (lims[e.key] ?? spent)).clamp(0, 1).toDouble(), minHeight: 10),
              onTap: () async {
                final r = await ask(context, '${tr('Limit for', 'Limit sa')} ${name(e.key)}', amount: lims[e.key]);
                if (r == null) return;
                await (await Store.db).insert('lim', {'category': e.key, 'amount': r.$1}, conflictAlgorithm: ConflictAlgorithm.replace);
                await load();
              }),
        const Divider(),
        for (final x in rows)
          ListTile(title: Text('${name(x['category'] as String)}: ${money('₱', x['amount'] as int)}'),
              subtitle: Text('${key(DateTime.fromMillisecondsSinceEpoch(x['at'] as int))} ${x['note']}'),
              trailing: IconButton(icon: const Icon(Icons.delete_outline), onPressed: () => remove(x['id'] as int))),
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
    for (final x in await d.query('tx', where: "type='in' AND at>=? AND at<?", whereArgs: [a, b])) {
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
