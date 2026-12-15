import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'data.dart';
import 'logic.dart';
import 'screens.dart';
import 'ui.dart';

/// Backup is plain JSON on the clipboard; restore replaces everything or nothing.
Future<void> backup(BuildContext context) async {
  final d = await Store.db;
  await Clipboard.setData(ClipboardData(text: jsonEncode({for (final t in ['goal', 'tx', 'expense']) t: await d.query(t)})));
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
      for (final t in ['goal', 'tx', 'expense']) {
        await x.delete(t);
        for (final row in data[t] as List) {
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
    if (mounted) setState(() => rows = r);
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
      appBar: AppBar(title: Text(tr('Budget', 'Badyet'))),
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
          ListTile(title: Text('${name(e.key)}: ${money('₱', e.value)} (${(e.value * 100 / spent).round()}%)'),
              subtitle: LinearProgressIndicator(value: e.value / spent, minHeight: 10)),
        const Divider(),
        for (final x in rows)
          ListTile(title: Text('${name(x['category'] as String)}: ${money('₱', x['amount'] as int)}'),
              subtitle: Text('${key(DateTime.fromMillisecondsSinceEpoch(x['at'] as int))} ${x['note']}'),
              trailing: IconButton(icon: const Icon(Icons.delete_outline), onPressed: () => remove(x['id'] as int))),
      ]),
    );
  }
}
