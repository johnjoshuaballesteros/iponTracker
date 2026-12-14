import 'package:flutter/material.dart';
import 'data.dart' as db;
import 'logic.dart';
import 'main.dart';

void toast(BuildContext c, Object m) => ScaffoldMessenger.of(c).showSnackBar(SnackBar(content: Text('$m')));
String plain(int v) => '${v ~/ 100}.${'${v % 100}'.padLeft(2, '0')}';
InputDecoration label(String t) => InputDecoration(labelText: t);
const number = TextInputType.numberWithOptions(decimal: true);

/// Amount dialog. Stays open until input is valid.
Future<(int, String)?> ask(BuildContext context, String title, {int? amount, bool reason = false}) {
  var a = amount == null ? '' : plain(amount), why = '';
  String? error;
  return showDialog<(int, String)>(context: context, builder: (c) => StatefulBuilder(
      builder: (c, set) => AlertDialog(title: Text(title), scrollable: true,
        content: Column(mainAxisSize: MainAxisSize.min, children: [
          TextFormField(initialValue: a, keyboardType: number, onChanged: (v) => a = v,
              decoration: InputDecoration(labelText: 'Amount', errorText: error)),
          if (reason) TextField(decoration: label('Reason (required)'), onChanged: (v) => why = v),
        ]),
        actions: [
          TextButton(onPressed: () => Navigator.pop(c), child: const Text('Cancel')),
          FilledButton(onPressed: () {
            final v = parseMoney(a);
            if (v == null || v <= 0 || (reason && why.trim().isEmpty)) {
              set(() => error = reason ? 'Enter an amount above 0 and a reason' : 'Enter an amount above 0');
            } else {
              Navigator.pop(c, (v, why));
            }
          }, child: const Text('Save')),
        ])));
}

Future<void> saveAndClose(BuildContext c, Map<String, Object?> v) async {
  try {
    await db.Store.save(v);
    if (c.mounted) Navigator.pop(c);
  } catch (e) {
    if (c.mounted) toast(c, e);
  }
}

Widget page(String title, List<Widget> children) =>
    Scaffold(appBar: AppBar(title: Text(title)), body: ListView(padding: const EdgeInsets.all(20), children: children));

class GoalScreen extends StatefulWidget {
  const GoalScreen({super.key, this.s});
  final db.State? s;
  @override
  createState() => _Goal();
}

class _Goal extends State<GoalScreen> {
  late final g = widget.s?.g;
  late var name = g?['name'] as String? ?? '';
  late var target = g == null ? '' : plain(g!['target'] as int);
  late var start = g == null ? '0' : plain(g!['start'] as int);
  late var cur = widget.s?.cur ?? '₱';

  @override
  Widget build(BuildContext context) => page(g == null ? 'Add goal' : 'Edit goal', [
        TextFormField(initialValue: name, maxLength: 40, decoration: label('Goal name'), onChanged: (v) => name = v),
        TextFormField(initialValue: target, keyboardType: number, decoration: label('Target amount'), onChanged: (v) => target = v),
        TextFormField(initialValue: start, keyboardType: number, decoration: label('Starting balance'), onChanged: (v) => start = v),
        DropdownButtonFormField<String>(initialValue: cur, decoration: label('Currency'), onChanged: (v) => cur = v!,
            items: [for (final c in ['₱', '\$', '€', '£', '¥']) DropdownMenuItem(value: c, child: Text(c))]),
        const SizedBox(height: 20),
        FilledButton(child: const Text('Save goal'), onPressed: () {
          final t = parseMoney(target), b = parseMoney(start);
          if (name.trim().isEmpty || t == null || t <= 0 || b == null) return toast(context, 'Enter a name, a target above 0, and a balance of 0 or more.');
          saveAndClose(context, {'name': name.trim(), 'target': t, 'start': b, 'currency': cur});
        }),
      ]);
}

class AlarmScreen extends StatefulWidget {
  const AlarmScreen(this.s, {super.key});
  final db.State s;
  @override
  createState() => _Alarm();
}

class _Alarm extends State<AlarmScreen> {
  late var amount = plain(widget.s.i('amount'));
  late var freq = widget.s.freq;
  late var on = widget.s.i('day');
  late var time = TimeOfDay(hour: widget.s.i('minute') ~/ 60, minute: widget.s.i('minute') % 60);
  late var loud = widget.s.i('loud') == 1;
  late var snooze = widget.s.i('snooze');

  Widget pick(String t, int value, Map<int, String> m, void Function(int) set) => DropdownButtonFormField<int>(
      key: ValueKey('$t$freq'), initialValue: value, decoration: label(t), onChanged: (v) => setState(() => set(v!)),
      items: [for (final e in m.entries) DropdownMenuItem(value: e.key, child: Text(e.value))]);

  @override
  Widget build(BuildContext context) => page('Alarm settings', [
        TextFormField(initialValue: amount, keyboardType: number, decoration: label('Deposit per cycle'), onChanged: (v) => amount = v),
        pick('Frequency', freq.index, {for (final f in Freq.values) f.index: f.name}, (v) {
          freq = Freq.values[v];
          on = freq == Freq.monthly ? DateTime.now().day : DateTime.now().weekday;
        }),
        if (freq == Freq.monthly)
          pick('Day of month (short months use the last day)', on, {for (var i = 1; i <= 31; i++) i: '$i'}, (v) => on = v)
        else if (freq != Freq.daily)
          pick('Day of week', on, {for (final (i, d) in ['Monday', 'Tuesday', 'Wednesday', 'Thursday', 'Friday', 'Saturday', 'Sunday'].indexed) i + 1: d}, (v) => on = v),
        ListTile(title: const Text('Time'), trailing: Text(time.format(context)), onTap: () async {
          final t = await showTimePicker(context: context, initialTime: time);
          if (t != null && mounted) setState(() => time = t);
        }),
        SwitchListTile(title: const Text('Loud repeating alarm'), value: loud, onChanged: (v) => setState(() => loud = v)),
        pick('Snooze length', snooze, {5: '5 min', 10: '10 min', 30: '30 min', 60: '1 hour'}, (v) => snooze = v),
        FilledButton(child: const Text('Save alarm'), onPressed: () {
          final a = parseMoney(amount);
          if (a == null || a <= 0) return toast(context, 'Deposit must be above 0.');
          saveAndClose(context, {'amount': a, 'freq': freq.index, 'day': on, 'minute': time.hour * 60 + time.minute, 'loud': loud ? 1 : 0, 'snooze': snooze});
        }),
      ]);
}

class HistoryScreen extends StatelessWidget {
  const HistoryScreen(this.s, {super.key});
  final db.State s;
  @override
  Widget build(BuildContext context) => DefaultTabController(length: 3, child: Scaffold(
        appBar: AppBar(title: const Text('History'),
            bottom: const TabBar(tabs: [Tab(text: 'Deposits'), Tab(text: 'Delays'), Tab(text: 'Deductions')])),
        body: TabBarView(children: [
          for (final (type, sign, color) in [('deposit', '+', green), ('delay', '!', amber), ('deduct', '-', red)])
            ListView(children: [
              if (!s.tx.any((x) => x['type'] == type)) const ListTile(title: Text('Nothing logged yet')),
              for (final x in s.tx.where((x) => x['type'] == type))
                ListTile(
                    leading: CircleAvatar(backgroundColor: color, foregroundColor: Colors.white, child: Text(sign)),
                    title: Text(money(s.cur, x['amount'] as int)),
                    subtitle: Text('${x['note']}\n${DateTime.fromMillisecondsSinceEpoch(x['at'] as int).toString().substring(0, 16)}')),
            ]),
        ])));
}
