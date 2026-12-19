import 'package:flutter/material.dart';
import 'data.dart' as db;
import 'logic.dart';
import 'main.dart';
import 'ui.dart';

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
              decoration: InputDecoration(labelText: tr('Amount', 'Halaga'), errorText: error)),
          if (reason) Padding(padding: const EdgeInsets.only(top: 12), child: TextField(decoration: label(tr('Reason (required)', 'Dahilan (kailangan)')), onChanged: (v) => why = v)),
        ]),
        actions: [
          TextButton(onPressed: () => Navigator.pop(c), child: Text(tr('Cancel', 'Kanselahin'))),
          FilledButton(onPressed: () {
            final v = parseMoney(a);
            if (v == null || v <= 0 || (reason && why.trim().isEmpty)) {
              set(() => error = reason ? tr('Enter an amount above 0 and a reason', 'Maglagay ng halaga at dahilan') : tr('Enter an amount above 0', 'Maglagay ng halagang higit sa 0'));
            } else {
              Navigator.pop(c, (v, why));
            }
          }, child: Text(tr('Save', 'I-save'))),
        ])));
}

Widget page(String title, List<Widget> children) =>
    Scaffold(appBar: AppBar(title: Text(title)), body: ListView(padding: const EdgeInsets.all(20), children: children));

class GoalScreen extends StatefulWidget {
  const GoalScreen({super.key, this.g});
  final db.Goal? g;
  @override
  createState() => _Goal();
}

class _Goal extends State<GoalScreen> {
  late final g = widget.g;
  late final name = TextEditingController(text: g?.name);
  late var target = g == null ? '' : plain(g!.i('target'));
  late var start = g == null ? '0' : plain(g!.i('start'));
  late var emergency = g?.emergency ?? false;
  late var freq = g?.i('freq') ?? 1;
  late var on = g == null ? DateTime.now().weekday : (g!.i('freq') == 2 ? (g!.i('day') >= 100 ? g!.i('day') ~/ 100 : 15) : g!.i('day'));
  late var on2 = g != null && g!.i('freq') == 2 && g!.i('day') >= 100 ? g!.i('day') % 100 : 30;
  late var minute = g?.i('minute') ?? 540;
  late var loud = (g?.i('loud') ?? 1) == 1;
  late var snooze = g?.i('snooze') ?? 10;

  late String? date = g?.g['target_date'] as String?;

  @override
  void dispose() {
    name.dispose();
    super.dispose();
  }

  Widget pick(String t, int value, Map<int, String> m, void Function(int) set) => Padding(
      padding: const EdgeInsets.only(top: 12),
      child: DropdownButtonFormField<int>(key: ValueKey('$t$freq'), initialValue: value, decoration: label(t),
          onChanged: (v) => setState(() => set(v!)),
          items: [for (final e in m.entries) DropdownMenuItem(value: e.key, child: Text(e.value))]));

  @override
  Widget build(BuildContext context) {
    final time = TimeOfDay(hour: minute ~/ 60, minute: minute % 60);
    return page(g == null ? tr('New goal', 'Bagong ipon') : tr('Edit goal', 'Baguhin ang ipon'), [
      Wrap(spacing: 8, children: [
        for (final n in ['Wedding', 'Motor', 'Savings', 'Emergency'])
          ActionChip(label: Text(n), onPressed: () => setState(() { name.text = n; emergency = n == 'Emergency'; })),
      ]),
      TextField(controller: name, maxLength: 40, decoration: label(tr('Goal name', 'Pangalan ng ipon'))),
      const SizedBox(height: 12),
      TextFormField(initialValue: target, keyboardType: number, decoration: label(tr('Target amount', 'Target na halaga')), onChanged: (v) => target = v),
      const SizedBox(height: 12),
      TextFormField(initialValue: start, keyboardType: number, decoration: label(tr('Starting balance', 'Panimulang ipon')), onChanged: (v) => start = v),
      ListTile(contentPadding: EdgeInsets.zero, title: Text(tr('Target date (optional)', 'Target date (opsyonal)')),
          trailing: Text(date ?? '-'), onTap: () async {
        final p = await showDatePicker(context: context, firstDate: DateTime.now(), lastDate: DateTime(2100),
            initialDate: date == null || DateTime.parse(date!).isBefore(DateTime.now()) ? DateTime.now().add(const Duration(days: 90)) : DateTime.parse(date!));
        if (p != null) setState(() => date = key(day(p)));
      }, onLongPress: () => setState(() => date = null)),
      SwitchListTile(title: Text(tr('Emergency fund', 'Pang-emergency')),
          subtitle: Text(tr('Withdrawals are not counted as utang', 'Hindi magiging utang ang bawas')),
          value: emergency, onChanged: (v) => setState(() => emergency = v)),
      pick(tr('Reminder', 'Paalala'), freq, {0: tr('Daily', 'Araw-araw'), 1: tr('Weekly', 'Lingguhan'), 2: tr('Twice a month', 'Dalawang beses kada buwan'), 3: tr('Monthly', 'Buwanan')}, (v) {
        freq = v;
        if (v == 2) { on = 15; on2 = 30; }
        on = v == 3 ? DateTime.now().day : DateTime.now().weekday;
      }),
      if (freq == 3)
        pick(tr('Day of month', 'Petsa'), on, {for (var i = 1; i <= 31; i++) i: '$i'}, (v) => on = v)
      else if (freq == 2) ...[
        pick(tr('First day of month', 'Unang petsa'), on, {for (var i = 1; i <= 31; i++) i: '$i'}, (v) => on = v),
        pick(tr('Second day of month', 'Pangalawang petsa'), on2, {for (var i = 1; i <= 31; i++) i: '$i'}, (v) => on2 = v),
      ]
      else if (freq != 0)
        pick(tr('Day of week', 'Araw'), on, {for (final (i, d) in tr('Monday,Tuesday,Wednesday,Thursday,Friday,Saturday,Sunday', 'Lunes,Martes,Miyerkules,Huwebes,Biyernes,Sabado,Linggo').split(',').indexed) i + 1: d}, (v) => on = v),
      ListTile(title: Text(tr('Time', 'Oras')), trailing: Text(time.format(context)), onTap: () async {
        final t = await showTimePicker(context: context, initialTime: time);
        if (t != null && mounted) setState(() => minute = t.hour * 60 + t.minute);
      }),
      SwitchListTile(title: Text(tr('Loud alarm', 'Malakas na alarm')), value: loud, onChanged: (v) => setState(() => loud = v)),
      pick('Snooze (min)', snooze, {5: '5', 10: '10', 30: '30', 60: '60'}, (v) => snooze = v),
      const SizedBox(height: 16),
      FilledButton(child: Text(tr('Save', 'I-save')), onPressed: () async {
        final t = parseMoney(target), b = parseMoney(start), n = name.text.trim();
        String? err;
        if (n.isEmpty) {
          err = tr('Enter a goal name.', 'Maglagay ng pangalan ng ipon.');
        } else if (t == null || t <= 0) {
          err = tr('Target must be above 0.', 'Dapat higit sa 0 ang target.');
        } else if (b == null) {
          err = tr('Enter a valid starting balance (0 or more).', 'Maglagay ng tamang panimulang ipon (0 pataas).');
        } else if (b > t) {
          err = tr('Starting balance cannot be more than the target.', 'Hindi puwedeng mas mataas ang panimulang ipon sa target.');
        } else if (g != null && t < g!.balance) {
          err = tr('Target cannot be lower than your current savings.', 'Hindi puwedeng mas mababa ang target sa kasalukuyang ipon.');
        } else if (g != null && g!.tx.fold<int>(b, (a, x) => a + (x['type'] == 'in' ? 1 : -1) * (x['amount'] as int)) < 0) {
          err = tr('Starting balance is too low for your withdrawals.', 'Masyadong mababa ang panimulang ipon para sa mga bawas.');
        } else if (freq == 2) {
          final gap = (on - on2).abs();
          if (gap < 10) {
            err = tr('The two dates must be at least 10 days apart.', 'Dapat hindi bababa sa 10 araw ang pagitan ng dalawang petsa.');
          } else if (gap > 18) {
            err = tr('The dates are too far apart. Keep the gap within 18 days so the next month also has 10 days.', 'Masyadong malayo ang dalawang petsa. Hanggang 18 araw lang para may 10 araw din sa susunod na buwan.');
          }
        }
        if (err != null) return toast(context, err);
        final lo = on < on2 ? on : on2, hi = on < on2 ? on2 : on;
        if (!await sure(context, g == null ? tr('Save new goal?', 'I-save ang bagong ipon?') : tr('Save changes?', 'I-save ang pagbabago?'), n)) return;
        try {
          await db.Store.save(g?.id, {'name': n, 'target': t!, 'start': b!, 'emergency': emergency ? 1 : 0, 'target_date': date,
              'freq': freq, 'day': freq == 2 ? lo * 100 + hi : on, 'minute': minute, 'loud': loud ? 1 : 0, 'snooze': snooze});
          if (context.mounted) Navigator.pop(context);
        } catch (e) {
          if (context.mounted) toast(context, e);
        }
      }),
    ]);
  }
}

const _acctIcons = {'cash': Icons.payments, 'gcash': Icons.phone_android, 'bank': Icons.account_balance};

/// Bottom sheet to choose an account. Accounts with less than [need] are shown but disabled.
Future<String?> pickAcct(BuildContext c, String title, {String? skip, String? current, int need = 0}) async {
  final bal = await db.Store.balances();
  if (!c.mounted) return null;
  return showModalBottomSheet<String>(context: c, showDragHandle: true, builder: (d) {
    final cs = Theme.of(d).colorScheme;
    return SafeArea(child: Padding(padding: const EdgeInsets.fromLTRB(16, 0, 16, 16), child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
      Text(title, style: Theme.of(d).textTheme.titleLarge),
      if (need > 0) Padding(padding: const EdgeInsets.only(top: 4), child: Text('${tr('Needed', 'Kailangan')}: ${money('₱', need)}', style: TextStyle(color: cs.onSurfaceVariant))),
      const SizedBox(height: 12),
      for (final a in accts)
        if (a != skip)
          Builder(builder: (_) {
            final have = bal[a] ?? 0, ok = have >= need;
            return Card(margin: const EdgeInsets.only(bottom: 8), child: ListTile(
                enabled: ok,
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16), side: a == current ? BorderSide(color: cs.primary, width: 2) : BorderSide.none),
                leading: CircleAvatar(backgroundColor: ok ? cs.primaryContainer : cs.surfaceContainerHighest, child: Icon(_acctIcons[a], color: ok ? cs.onPrimaryContainer : cs.outline)),
                title: Text(acctName(a), style: const TextStyle(fontWeight: FontWeight.w600)),
                subtitle: Text(ok ? '${tr('Balance', 'Laman')}: ${money('₱', have)}' : '${tr('Not enough', 'Kulang')} (${money('₱', have)})', style: TextStyle(color: ok ? null : cs.error)),
                trailing: a == current ? Icon(Icons.check_circle, color: cs.primary) : const Icon(Icons.chevron_right),
                onTap: () => Navigator.pop(d, a)));
          }),
    ])));
  });
}

/// Yes/No confirmation used before every add, edit and delete.
Future<bool> sure(BuildContext c, String title, [String? body, bool danger = false]) async => await showDialog<bool>(context: c, builder: (d) => AlertDialog(
        title: Text(title), content: body == null ? null : Text(body),
        actions: [
          TextButton(onPressed: () => Navigator.pop(d, false), child: Text(tr('Cancel', 'Kanselahin'))),
          FilledButton(style: danger ? FilledButton.styleFrom(backgroundColor: Theme.of(d).colorScheme.error) : null, onPressed: () => Navigator.pop(d, true), child: Text(tr('Yes', 'Oo'))),
        ])) ?? false;
