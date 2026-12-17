import 'dart:async';
import 'package:flutter/material.dart';
import 'alarms.dart';
import 'budget.dart';
import 'lock.dart';
import 'data.dart' as db;
import 'logic.dart';
import 'screens.dart';
import 'ui.dart';

const green = Color(0xFF12724A), amber = Color(0xFFB86E00), red = Color(0xFFB3261E);

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await loadPrefs();
  await loadPin();
  try {
    await Alarms.init();
  } catch (e) {
    debugPrint('Alarm setup failed: $e'); // the app must still open
  }
  runApp(ValueListenableBuilder(valueListenable: prefs, builder: (_, p, __) => MaterialApp(
      title: 'Ipon Tracker', debugShowCheckedModeBanner: false,
      theme: theme(Brightness.light), darkTheme: theme(Brightness.dark), themeMode: p.$2,
      builder: (_, child) => LockGate(child: child!),
      home: Dashboard())));
}

class Dashboard extends StatefulWidget {
  const Dashboard({super.key});
  @override
  createState() => _Dashboard();
}

class _Dashboard extends State<Dashboard> with WidgetsBindingObserver {
  List<db.Goal>? goals;
  bool allowed = true;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    prefs.addListener(load);
    Alarms.allowed(ask: true).whenComplete(load);
  }

  @override
  void dispose() {
    prefs.removeListener(load);
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) load();
  }

  Future<void> load() async {
    try {
      final list = await db.Store.all();
      if (mounted) setState(() => goals = list);
      await Alarms.sync(list);
      final ok = await Alarms.allowed();
      if (mounted) setState(() => allowed = ok);
    } catch (e) {
      if (mounted) toast(context, e);
    }
  }

  Future<void> open(Widget page) async {
    await Navigator.push(context, MaterialPageRoute(builder: (_) => page));
    await load();
  }

  @override
  Widget build(BuildContext context) {
    final list = goals;
    return Scaffold(
      appBar: AppBar(title: const Row(children: [Logo(32), SizedBox(width: 8), Text('Ipon')]), actions: [
        ...toggles(context),
        PopupMenuButton<int>(
          onSelected: (v) async {
            if (v == 0) return open(const BudgetScreen());
            if (v == 1) return backup(context);
            if (v == 3) return setPin(context);
            await restore(context);
            await load();
          },
          itemBuilder: (_) => [
            PopupMenuItem(value: 0, child: Text(tr('Budget tracker', 'Badyet at gastos'))),
            const PopupMenuItem(value: 1, child: Text('Backup')),
            const PopupMenuItem(value: 2, child: Text('Restore')),
            const PopupMenuItem(value: 3, child: Text('PIN lock')),
          ]),
      ]),
      floatingActionButton: FloatingActionButton.extended(onPressed: () => open(const GoalScreen()),
          icon: const Icon(Icons.add), label: Text(tr('New goal', 'Bagong ipon'))),
      body: list == null ? const Center(child: CircularProgressIndicator()) : ListView(padding: const EdgeInsets.fromLTRB(16, 16, 16, 96), children: [
        if (!allowed)
          TextButton(onPressed: () async { await Alarms.allowed(ask: true); await load(); },
              child: Text(tr('Alarms are blocked. Tap to allow.', 'Naka-block ang alarm. Pindutin para payagan.'))),
        if (list.isEmpty) ...[
          const SizedBox(height: 80), const Center(child: Logo(120)), const SizedBox(height: 16),
          Text(tr('Add your first savings goal', 'Gumawa ng una mong ipon'), textAlign: TextAlign.center),
        ],
        for (final g in list)
          Card(child: ListTile(
              contentPadding: const EdgeInsets.all(16),
              title: Text('${g.name}: ${money('₱', g.balance)}'),
              subtitle: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text('${tr('Target', 'Target')} ${money('₱', g.i('target'))}'),
                const SizedBox(height: 8),
                LinearProgressIndicator(value: (g.balance / g.i('target')).clamp(0, 1).toDouble(), minHeight: 10, color: green),
                if (g.utang > 0) Text('Utang: ${money('₱', g.utang)}', style: const TextStyle(color: amber)),
                if (g.late > 0) Text('${tr('Delayed', 'Naantala')}: ${g.late}x', style: const TextStyle(color: amber)),
              ]),
              onTap: () => open(Detail(g.id)))),
      ]),
    );
  }
}

class Detail extends StatefulWidget {
  const Detail(this.id, {super.key});
  final int id;
  @override
  createState() => _Detail();
}

class _Detail extends State<Detail> {
  db.Goal? g;
  bool busy = false;

  @override
  void initState() {
    super.initState();
    run(() async {});
  }

  Future<void> run(Future<void> Function() op) async {
    if (busy) return;
    busy = true;
    try {
      await op();
      final list = await db.Store.all();
      await Alarms.sync(list);
      if (mounted) setState(() => g = list.where((x) => x.id == widget.id).firstOrNull);
    } catch (e) {
      if (mounted) toast(context, e);
    } finally {
      busy = false;
    }
  }

  Future<bool> confirm(String title, String text) async =>
      await showDialog<bool>(context: context, builder: (c) => AlertDialog(title: Text(title), content: Text(text), actions: [
        TextButton(onPressed: () => Navigator.pop(c, false), child: Text(tr('Cancel', 'Kanselahin'))),
        FilledButton(onPressed: () => Navigator.pop(c, true), child: Text(tr('Yes', 'Oo'))),
      ])) ?? false;

  @override
  Widget build(BuildContext context) {
    final g = this.g;
    if (g == null) return const Scaffold(body: Center(child: CircularProgressIndicator()));
    final error = Theme.of(context).colorScheme.error;
    final rows = [
      for (final x in g.tx)
        (x['at'] as int, x['type'] == 'in' ? '+' : '-', x['amount'] as int, x['note'] as String, x['id'] as int),
      for (final d in g.missed) (DateTime(d.year, d.month, d.day).millisecondsSinceEpoch, '!', 0, '', 0),
    ]..sort((a, b) => b.$1.compareTo(a.$1));
    return Scaffold(
      appBar: AppBar(title: Text(g.name), actions: [
        IconButton(tooltip: tr('Edit', 'Baguhin'), icon: const Icon(Icons.edit), onPressed: () async {
          await Navigator.push(context, MaterialPageRoute(builder: (_) => GoalScreen(g: g)));
          await run(() async {});
        }),
        IconButton(tooltip: tr('Delete', 'Burahin'), icon: const Icon(Icons.delete), onPressed: () async {
          if (!await confirm(tr('Delete goal?', 'Burahin ang ipon?'), tr('Its history will be lost.', 'Mawawala ang talaan nito.'))) return;
          await run(() => db.Store.delete(g.id));
          if (context.mounted) Navigator.pop(context);
        }),
      ]),
      body: ListView(padding: const EdgeInsets.all(16), children: [
        Text(money('₱', g.balance), style: Theme.of(context).textTheme.displaySmall?.copyWith(color: green)),
        Text('${tr('of', 'sa')} ${money('₱', g.i('target'))}'),
        if (g.utang > 0) Text('Utang: ${money('₱', g.utang)}', style: const TextStyle(color: amber, fontSize: 20)),
        if (g.pace case final p?) Text(p, style: const TextStyle(color: green)),
        if (g.upcoming.firstOrNull case final d?) Text('${tr('Next alarm', 'Susunod na alarm')}: ${key(d)}'),
        const SizedBox(height: 16),
        FilledButton.icon(icon: const Icon(Icons.add), label: Text(tr('Deposit', 'Maghulog')), onPressed: () async {
          final r = await ask(context, tr('How much will you deposit?', 'Magkano ang ihuhulog mo?'));
          if (r != null && await confirm(tr('Confirm deposit', 'Kumpirmahin ang hulog'), '${g.name}: ${money('₱', r.$1)}?')) {
            await run(() => db.Store.add(g.id, 'in', r.$1));
          }
        }),
        OutlinedButton.icon(icon: const Icon(Icons.remove), label: Text(tr('Withdraw', 'Bawas')),
            style: OutlinedButton.styleFrom(foregroundColor: error), onPressed: () async {
          final r = await ask(context, tr('Withdraw', 'Bawas'), reason: true);
          if (r == null) return;
          final note = g.emergency ? '' : tr('\nThis becomes utang to pay back.', '\nMagiging utang ito na huhulugan mo.');
          if (await confirm(tr('Confirm withdrawal', 'Kumpirmahin ang bawas'), '${money('₱', r.$1)}$note')) {
            await run(() => db.Store.add(g.id, 'out', r.$1, r.$2));
          }
        }),
        TextButton.icon(icon: const Icon(Icons.swap_horiz), label: Text(tr('Transfer', 'Lipat-pondo')), onPressed: () async {
          final others = (await db.Store.all()).where((x) => x.id != g.id).toList();
          if (!context.mounted) return;
          if (others.isEmpty) return toast(context, tr('Create another goal first.', 'Gumawa muna ng isa pang ipon.'));
          final to = await showDialog<db.Goal>(context: context, builder: (d) => SimpleDialog(title: Text(tr('Move to', 'Ilipat sa')), children: [
                for (final o in others) SimpleDialogOption(onPressed: () => Navigator.pop(d, o), child: Text(o.name)),
              ]));
          if (to == null || !context.mounted) return;
          final r = await ask(context, '${g.name} → ${to.name}');
          if (r != null && await confirm(tr('Confirm transfer', 'Kumpirmahin ang lipat'), '${money('₱', r.$1)}: ${g.name} → ${to.name}')) {
            await run(() => db.Store.transfer(g, to, r.$1));
          }
        }),
        TextButton(onPressed: () => run(() => db.Store.snooze(g)), child: Text('Snooze ${g.i('snooze')} min')),
        for (final (at, sign, amount, note, txId) in rows)
          ListTile(
              trailing: sign == '!' ? null : PopupMenuButton<bool>(
                onSelected: (edit) async {
                  if (edit) {
                    final r = await ask(context, tr('Correct the amount', 'Itama ang halaga'), amount: amount);
                    if (r != null) await run(() => db.Store.editTx(g.id, txId, r.$1));
                  } else if (await confirm(tr('Undo this entry?', 'Burahin ang tala?'), money('₱', amount))) {
                    await run(() => db.Store.editTx(g.id, txId, null));
                  }
                },
                itemBuilder: (_) => [
                  PopupMenuItem(value: true, child: Text(tr('Edit', 'Baguhin'))),
                  PopupMenuItem(value: false, child: Text(tr('Undo', 'Burahin'))),
                ]),
              leading: CircleAvatar(backgroundColor: sign == '+' ? green : sign == '-' ? error : amber, foregroundColor: Colors.white, child: Text(sign)),
              title: Text(sign == '!' ? tr('Missed schedule', 'Hindi nakahulog') : money('₱', amount)),
              subtitle: Text('${note.isEmpty ? '' : '$note\n'}${key(DateTime.fromMillisecondsSinceEpoch(at))}')),
      ]),
    );
  }
}
