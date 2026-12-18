import 'package:flutter/material.dart';
import 'alarms.dart';
import 'budget.dart';
import 'history.dart';
import 'data.dart';
import 'logic.dart';
import 'main.dart' show green;
import 'screens.dart';
import 'ui.dart';

class MoneyTab extends StatelessWidget {
  const MoneyTab({super.key});
  @override
  Widget build(BuildContext context) => DefaultTabController(length: 3, child: Scaffold(
      appBar: AppBar(title: Text(tr('Money', 'Pera')), actions: [IconButton(tooltip: tr('History', 'Kasaysayan'), icon: const Icon(Icons.history), onPressed: () => Navigator.push(context, MaterialPageRoute(builder: (_) => const HistoryScreen(area: 'utang'))))], bottom: TabBar(tabs: [Tab(text: tr('Expenses', 'Gastos')), Tab(text: tr('Bills', 'Bayarin')), const Tab(text: 'Utang')])),
      body: const TabBarView(children: [BudgetScreen(), BillsPage(), LedgerPage()])));
}

Future<String?> pickDate(BuildContext c, String? cur) async {
  final p = await showDatePicker(context: c, firstDate: DateTime(2020), lastDate: DateTime(2100), initialDate: cur == null ? DateTime.now() : DateTime.parse(cur));
  return p == null ? null : key(day(p));
}

Future<void> resync() async => Alarms.sync(await Store.all());

class BillsPage extends StatefulWidget {
  const BillsPage({super.key});
  @override
  createState() => _Bills();
}

class _Bills extends State<BillsPage> {
  List<Map<String, Object?>> rows = [];
  static const names = {'Electricity': 'Kuryente', 'Water': 'Tubig', 'Internet': 'Internet', 'Rent': 'Renta', 'Load': 'Load', 'Subscription': 'Subscription'};

  @override
  void initState() {
    super.initState();
    load();
  }

  Future<void> load() async {
    final r = await Store.bills();
    if (mounted) setState(() => rows = r);
  }

  Future<void> sheet([Map<String, Object?>? e]) async {
    final nameC = TextEditingController(text: e?['name'] as String? ?? '');
    var amount = e == null ? '' : plain(e['amount'] as int), due = e?['due'] as String? ?? key(day(DateTime.now())), rep = e?['repeat'] as int? ?? 1, cat = e?['category'] as String? ?? 'Other';
    String? error;
    final act = await showModalBottomSheet<String>(context: context, isScrollControlled: true, showDragHandle: true, builder: (c) => StatefulBuilder(
        builder: (c, set) => Padding(padding: EdgeInsets.fromLTRB(16, 0, 16, 16 + MediaQuery.of(c).viewInsets.bottom), child: SingleChildScrollView(child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
          Wrap(spacing: 8, children: [for (final k in names.keys) ActionChip(label: Text(tr(k, names[k]!)), onPressed: () => set(() { nameC.text = tr(k, names[k]!); cat = k; }))]),
          TextField(controller: nameC, maxLength: 40, decoration: label(tr('Bill name', 'Pangalan ng bayarin'))),
          const SizedBox(height: 12),
          TextFormField(initialValue: amount, keyboardType: number, onChanged: (v) => amount = v, decoration: InputDecoration(labelText: tr('Amount', 'Halaga'), prefixText: '₱ ', errorText: error)),
          ListTile(contentPadding: EdgeInsets.zero, title: Text(tr('Due date', 'Petsa ng bayad')), trailing: Text(due), onTap: () async {
            final p = await pickDate(c, due);
            if (p != null) set(() => due = p);
          }),
          Wrap(spacing: 8, children: [
            for (final (v, t) in [(0, tr('Once', 'Isang beses')), (1, tr('Monthly', 'Buwan-buwan')), (2, tr('Weekly', 'Lingguhan'))])
              ChoiceChip(label: Text(t), selected: rep == v, onSelected: (_) => set(() => rep = v)),
          ]),
          const SizedBox(height: 8),
          Text(tr('Reminders: 3 days before, 1 day before, and on the day.', 'Paalala: 3 araw bago, 1 araw bago, at sa mismong araw.'), style: const TextStyle(fontSize: 12)),
          const SizedBox(height: 12),
          Row(children: [
            if (e != null) TextButton(onPressed: () => Navigator.pop(c, 'del'), child: Text(tr('Delete', 'Burahin'))),
            const Spacer(),
            FilledButton(child: Text(tr('Save', 'I-save')), onPressed: () {
              final v = parseMoney(amount);
              if (nameC.text.trim().isEmpty || v == null || v <= 0) return set(() => error = tr('Enter a name and an amount above 0', 'Maglagay ng pangalan at halagang higit sa 0'));
              Navigator.pop(c, 'save');
            }),
          ]),
        ])))));
    final nm = nameC.text.trim();
    nameC.dispose();
    final d = await Store.db;
    if (act == 'del') await d.delete('bill', where: 'id=?', whereArgs: [e!['id']]);
    if (act == 'save') {
      final row = {'name': nm, 'category': cat, 'amount': parseMoney(amount)!, 'due': due, 'repeat': rep, 'dom': DateTime.parse('${due}T00:00:00Z').day};
      e == null ? await d.insert('bill', row) : await d.update('bill', row, where: 'id=?', whereArgs: [e['id']]);
    }
    await load();
    await resync();
  }

  @override
  Widget build(BuildContext context) {
    final err = Theme.of(context).colorScheme.error, today = key(day(DateTime.now()));
    return Scaffold(
      floatingActionButton: FloatingActionButton.extended(onPressed: sheet, icon: const Icon(Icons.add), label: Text(tr('Add bill', 'Bagong bayarin'))),
      body: ListView(padding: const EdgeInsets.fromLTRB(16, 8, 16, 96), children: [
        if (rows.isEmpty) Padding(padding: const EdgeInsets.only(top: 64), child: Text(tr('No bills yet. Add your electricity, water, rent and more.', 'Wala pang bayarin. Idagdag ang kuryente, tubig, renta at iba pa.'), textAlign: TextAlign.center)),
        for (final b in rows)
          Card(child: ListTile(
              leading: Icon((b['due'] as String).compareTo(today) < 0 ? Icons.error : Icons.receipt_long, color: (b['due'] as String).compareTo(today) < 0 ? err : null),
              title: Text('${b['name']}: ${money('₱', b['amount'] as int)}'),
              subtitle: Text('${b['due']}${b['repeat'] == 0 ? '' : b['repeat'] == 1 ? ' · ${tr('monthly', 'buwan-buwan')}' : ' · ${tr('weekly', 'lingguhan')}'}${(b['due'] as String).compareTo(today) < 0 ? ' · ${tr('OVERDUE', 'LAMPAS NA')}' : ''}',
                  style: TextStyle(color: (b['due'] as String).compareTo(today) < 0 ? err : null)),
              trailing: FilledButton.tonal(child: Text(tr('Paid', 'Bayad na')), onPressed: () async {
                try {
                  await Store.payBill(b['id'] as int, b['due'] as String);
                  await load();
                  await resync();
                  if (context.mounted) toast(context, tr('Marked paid and added to expenses.', 'Bayad na at naidagdag sa gastos.'));
                } catch (e) {
                  if (context.mounted) toast(context, e);
                }
              }),
              onTap: () => sheet(b))),
      ]),
    );
  }
}

class LedgerPage extends StatefulWidget {
  const LedgerPage({super.key});
  @override
  createState() => _Ledger();
}

class _Ledger extends State<LedgerPage> {
  List<Map<String, Object?>> rows = [];

  @override
  void initState() {
    super.initState();
    load();
  }

  Future<void> load() async {
    final r = await Store.ledger();
    if (mounted) setState(() => rows = r);
  }

  Future<void> sheet([Map<String, Object?>? e]) async {
    var person = e?['person'] as String? ?? '', amount = e == null ? '' : plain(e['amount'] as int), note = e?['note'] as String? ?? '', mine = e == null || e['dir'] == 1;
    String? due = e?['due'] as String?, error;
    final paid = e == null ? 0 : e['paid'] as int;
    final ok = await showModalBottomSheet<bool>(context: context, isScrollControlled: true, showDragHandle: true, builder: (c) => StatefulBuilder(
        builder: (c, set) => Padding(padding: EdgeInsets.fromLTRB(16, 0, 16, 16 + MediaQuery.of(c).viewInsets.bottom), child: SingleChildScrollView(child: Column(mainAxisSize: MainAxisSize.min, children: [
          SegmentedButton<bool>(segments: [ButtonSegment(value: true, label: Text(tr('Owed to me', 'May utang sa akin'))), ButtonSegment(value: false, label: Text(tr('I owe', 'May utang ako')))],
              selected: {mine}, onSelectionChanged: (v) => set(() => mine = v.first)),
          const SizedBox(height: 12),
          TextFormField(initialValue: person, maxLength: 40, onChanged: (v) => person = v, decoration: label(tr('Person', 'Pangalan ng tao'))),
          const SizedBox(height: 12),
          TextFormField(initialValue: amount, keyboardType: number, onChanged: (v) => amount = v, decoration: InputDecoration(labelText: tr('Amount', 'Halaga'), prefixText: '₱ ', errorText: error)),
          ListTile(contentPadding: EdgeInsets.zero, title: Text(tr('Promised date (optional)', 'Usapang petsa (opsyonal)')), trailing: Text(due ?? '-'),
              onTap: () async { final p = await pickDate(c, due); if (p != null) set(() => due = p); }, onLongPress: () => set(() => due = null)),
          TextFormField(initialValue: note, maxLength: 80, onChanged: (v) => note = v, decoration: label(tr('Note (optional)', 'Note (opsyonal)'))),
          const SizedBox(height: 12),
          SizedBox(width: double.infinity, child: FilledButton(child: Text(tr('Save', 'I-save')), onPressed: () {
            final v = parseMoney(amount);
            if (person.trim().isEmpty || v == null || v <= 0) return set(() => error = tr('Enter a name and an amount above 0', 'Maglagay ng pangalan at halagang higit sa 0'));
            if (v < paid) return set(() => error = tr('Less than what was already paid', 'Mas mababa sa naibayad na'));
            Navigator.pop(c, true);
          })),
        ])))));
    if (ok != true) return;
    final row = {'person': person.trim(), 'amount': parseMoney(amount)!, 'dir': mine ? 1 : -1, 'due': due, 'note': note.trim()};
    final who = mine ? tr('Owed to me', 'May utang sa akin') : tr('I owe', 'May utang ako');
    try {
      await Store.guarded((t) async {
        if (e == null) {
          await t.insert('ledger', {...row, 'created': key(day(DateTime.now()))});
          await Store.log(t, 'utang', '${tr('Added', 'Idinagdag')}: ${row['person']} · $who · ${money('₱', row['amount'] as int)}');
        } else {
          await t.update('ledger', row, where: 'id=?', whereArgs: [e['id']]);
          await Store.log(t, 'utang', '${tr('Edited', 'Binago')}: ${row['person']} · ${money('₱', e['amount'] as int)} → ${money('₱', row['amount'] as int)}');
        }
      });
    } catch (err) {
      if (mounted) toast(context, err);
    }
    await load();
    await resync();
  }

  Future<void> open(Map<String, Object?> l, int left) async {
    final act = await showDialog<String>(context: context, builder: (c) => SimpleDialog(title: Text('${l['person']}: ${money('₱', left)}'), children: [
          if (left > 0) SimpleDialogOption(onPressed: () => Navigator.pop(c, 'pay'), child: Text(l['dir'] == 1 ? tr('Record payment received', 'Itala ang natanggap na bayad') : tr('Record payment made', 'Itala ang naibayad'))),
          SimpleDialogOption(onPressed: () => Navigator.pop(c, 'edit'), child: Text(tr('Edit', 'Baguhin'))),
          SimpleDialogOption(onPressed: () => Navigator.pop(c, 'del'), child: Text(tr('Delete', 'Burahin'))),
        ]));
    if (act == 'edit') return sheet(l);
    if (act == null) return;
    try {
      if (act == 'del') {
        await Store.guarded((t) async {
          await t.delete('ledger_pay', where: 'ledger=?', whereArgs: [l['id']]);
          await t.delete('ledger', where: 'id=?', whereArgs: [l['id']]);
          await Store.log(t, 'utang', '${tr('Deleted', 'Binura')}: ${l['person']} · ${money('₱', l['amount'] as int)}');
        });
      } else if (act == 'pay' && mounted) {
        final r = await ask(context, tr('Payment', 'Bayad'), amount: left);
        if (r == null) return;
        if (r.$1 > left) {
          if (mounted) toast(context, tr('More than the balance.', 'Higit sa natitirang balanse.'));
          return;
        }
        await Store.guarded((t) async {
          await t.insert('ledger_pay', {'ledger': l['id'], 'amount': r.$1, 'at': DateTime.now().millisecondsSinceEpoch});
          await Store.log(t, 'utang', '${l['dir'] == 1 ? tr('Payment received', 'Natanggap na bayad') : tr('Payment made', 'Naibayad')}: ${l['person']} · ${money('₱', r.$1)}');
        });
      }
    } catch (err) {
      if (mounted) toast(context, err);
    }
    await load();
    await resync();
  }

  @override
  Widget build(BuildContext context) {
    final err = Theme.of(context).colorScheme.error, today = key(day(DateTime.now()));
    return Scaffold(
      floatingActionButton: FloatingActionButton.extended(onPressed: sheet, icon: const Icon(Icons.add), label: Text(tr('Add bill', 'Bagong bayarin'))),
      body: ListView(padding: const EdgeInsets.fromLTRB(16, 8, 16, 96), children: [
        if (rows.isEmpty) Padding(padding: const EdgeInsets.only(top: 64), child: Text(tr('No bills yet. Add your electricity, water, rent and more.', 'Wala pang bayarin. Idagdag ang kuryente, tubig, renta at iba pa.'), textAlign: TextAlign.center)),
        for (final b in rows)
          Card(child: ListTile(
              leading: Icon((b['due'] as String).compareTo(today) < 0 ? Icons.error : Icons.receipt_long, color: (b['due'] as String).compareTo(today) < 0 ? err : null),
              title: Text('${b['name']}: ${money('₱', b['amount'] as int)}'),
              subtitle: Text('${b['due']}${b['repeat'] == 0 ? '' : b['repeat'] == 1 ? ' · ${tr('monthly', 'buwan-buwan')}' : ' · ${tr('weekly', 'lingguhan')}'}${(b['due'] as String).compareTo(today) < 0 ? ' · ${tr('OVERDUE', 'LAMPAS NA')}' : ''}',
                  style: TextStyle(color: (b['due'] as String).compareTo(today) < 0 ? err : null)),
              trailing: FilledButton.tonal(child: Text(tr('Paid', 'Bayad na')), onPressed: () async {
                try {
                  await Store.payBill(b['id'] as int, b['due'] as String);
                  await load();
                  await resync();
                  if (context.mounted) toast(context, tr('Marked paid and added to expenses.', 'Bayad na at naidagdag sa gastos.'));
                } catch (e) {
                  if (context.mounted) toast(context, e);
                }
              }),
              onTap: () => sheet(b))),
      ]),
    );
  }
}

class LedgerPage extends StatefulWidget {
  const LedgerPage({super.key});
  @override
  createState() => _Ledger();
}

class _Ledger extends State<LedgerPage> {
  List<Map<String, Object?>> rows = [];

  @override
  void initState() {
    super.initState();
    load();
  }

  Future<void> load() async {
    final r = await Store.ledger();
    if (mounted) setState(() => rows = r);
  }

  Future<void> sheet([Map<String, Object?>? e]) async {
    var person = e?['person'] as String? ?? '', amount = e == null ? '' : plain(e['amount'] as int), note = e?['note'] as String? ?? '', mine = e == null || e['dir'] == 1;
    String? due = e?['due'] as String?, error;
    final paid = e == null ? 0 : e['paid'] as int;
    final ok = await showModalBottomSheet<bool>(context: context, isScrollControlled: true, showDragHandle: true, builder: (c) => StatefulBuilder(
        builder: (c, set) => Padding(padding: EdgeInsets.fromLTRB(16, 0, 16, 16 + MediaQuery.of(c).viewInsets.bottom), child: SingleChildScrollView(child: Column(mainAxisSize: MainAxisSize.min, children: [
          SegmentedButton<bool>(segments: [ButtonSegment(value: true, label: Text(tr('Owed to me', 'May utang sa akin'))), ButtonSegment(value: false, label: Text(tr('I owe', 'May utang ako')))],
              selected: {mine}, onSelectionChanged: (v) => set(() => mine = v.first)),
          const SizedBox(height: 12),
          TextFormField(initialValue: person, maxLength: 40, onChanged: (v) => person = v, decoration: label(tr('Person', 'Pangalan ng tao'))),
          const SizedBox(height: 12),
          TextFormField(initialValue: amount, keyboardType: number, onChanged: (v) => amount = v, decoration: InputDecoration(labelText: tr('Amount', 'Halaga'), prefixText: '₱ ', errorText: error)),
          ListTile(contentPadding: EdgeInsets.zero, title: Text(tr('Promised date (optional)', 'Usapang petsa (opsyonal)')), trailing: Text(due ?? '-'),
              onTap: () async { final p = await pickDate(c, due); if (p != null) set(() => due = p); }, onLongPress: () => set(() => due = null)),
          TextFormField(initialValue: note, maxLength: 80, onChanged: (v) => note = v, decoration: label(tr('Note (optional)', 'Note (opsyonal)'))),
          const SizedBox(height: 12),
          SizedBox(width: double.infinity, child: FilledButton(child: Text(tr('Save', 'I-save')), onPressed: () {
            final v = parseMoney(amount);
            if (person.trim().isEmpty || v == null || v <= 0) return set(() => error = tr('Enter a name and an amount above 0', 'Maglagay ng pangalan at halagang higit sa 0'));
            if (v < paid) return set(() => error = tr('Less than what was already paid', 'Mas mababa sa naibayad na'));
            Navigator.pop(c, true);
          })),
        ])))));
    if (ok != true) return;
    final row = {'person': person.trim(), 'amount': parseMoney(amount)!, 'dir': mine ? 1 : -1, 'due': due, 'note': note.trim()};
    final who = mine ? tr('Owed to me', 'May utang sa akin') : tr('I owe', 'May utang ako');
    try {
      await Store.guarded((t) async {
        if (e == null) {
          await t.insert('ledger', {...row, 'created': key(day(DateTime.now()))});
          await Store.log(t, 'utang', '${tr('Added', 'Idinagdag')}: ${row['person']} · $who · ${money('₱', row['amount'] as int)}');
        } else {
          await t.update('ledger', row, where: 'id=?', whereArgs: [e['id']]);
          await Store.log(t, 'utang', '${tr('Edited', 'Binago')}: ${row['person']} · ${money('₱', e['amount'] as int)} → ${money('₱', row['amount'] as int)}');
        }
      });
    } catch (err) {
      if (mounted) toast(context, err);
    }
    await load();
    await resync();
  }

  Future<void> open(Map<String, Object?> l, int left) async {
    final act = await showDialog<String>(context: context, builder: (c) => SimpleDialog(title: Text('${l['person']}: ${money('₱', left)}'), children: [
          if (left > 0) SimpleDialogOption(onPressed: () => Navigator.pop(c, 'pay'), child: Text(l['dir'] == 1 ? tr('Record payment received', 'Itala ang natanggap na bayad') : tr('Record payment made', 'Itala ang naibayad'))),
          SimpleDialogOption(onPressed: () => Navigator.pop(c, 'edit'), child: Text(tr('Edit', 'Baguhin'))),
          SimpleDialogOption(onPressed: () => Navigator.pop(c, 'del'), child: Text(tr('Delete', 'Burahin'))),
        ]));
    if (act == 'edit') return sheet(l);
    final d = await Store.db;
    if (act == 'del') {
      await d.delete('ledger_pay', where: 'ledger=?', whereArgs: [l['id']]);
      await d.delete('ledger', where: 'id=?', whereArgs: [l['id']]);
      await Store.log(d, 'utang', '${tr('Deleted', 'Binura')}: ${l['person']} · ${money('₱', l['amount'] as int)}');
    } else if (act == 'pay' && mounted) {
      final r = await ask(context, tr('Payment', 'Bayad'), amount: left);
      if (r == null) return;
      if (r.$1 > left) {
        if (mounted) toast(context, tr('More than the balance.', 'Higit sa natitirang balanse.'));
        return;
      }
      await d.insert('ledger_pay', {'ledger': l['id'], 'amount': r.$1, 'at': DateTime.now().millisecondsSinceEpoch});
      await Store.log(d, 'utang', '${l['dir'] == 1 ? tr('Payment received', 'Natanggap na bayad') : tr('Payment made', 'Naibayad')}: ${l['person']} · ${money('₱', r.$1)}');
    }
    await load();
    await resync();
  }

  @override
  Widget build(BuildContext context) {
    final err = Theme.of(context).colorScheme.error, today = key(day(DateTime.now()));
    return Scaffold(
      floatingActionButton: FloatingActionButton.extended(onPressed: sheet, icon: const Icon(Icons.add), label: Text(tr('Add', 'Magdagdag'))),
      body: ListView(padding: const EdgeInsets.fromLTRB(16, 8, 16, 96), children: [
        if (rows.isEmpty) Padding(padding: const EdgeInsets.only(top: 64), child: Text(tr('No records yet.', 'Wala pang tala.'), textAlign: TextAlign.center)),
        for (final l in rows)
          Builder(builder: (_) {
            final left = (l['amount'] as int) - (l['paid'] as int), late = left > 0 && l['due'] != null && (l['due'] as String).compareTo(today) < 0;
            return Card(child: ListTile(
                leading: Icon(l['dir'] == 1 ? Icons.call_received : Icons.call_made, color: left == 0 ? null : (l['dir'] == 1 ? green : err)),
                title: Text('${l['person']}: ${left == 0 ? tr('Paid', 'Bayad na') : money('₱', left)}'),
                subtitle: Text('${l['dir'] == 1 ? tr('Owed to me', 'May utang sa akin') : tr('I owe', 'May utang ako')} · ${money('₱', l['amount'] as int)}'
                    '${l['due'] == null ? '' : ' · ${l['due']}'}${late ? ' · ${tr('OVERDUE', 'LAMPAS NA')}' : ''}', style: TextStyle(color: late ? err : null)),
                onTap: () => open(l, left)));
          }),
      ]),
    );
  }
}
