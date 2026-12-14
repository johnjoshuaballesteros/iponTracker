import 'dart:async';
import 'package:flutter/material.dart';
import 'alarms.dart';
import 'data.dart' as db;
import 'logic.dart';
import 'screens.dart';

const green = Color(0xFF12724A), amber = Color(0xFFB86E00), red = Color(0xFFB3261E);

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await Alarms.init();
  runApp(MaterialApp(
      title: 'Ipon Tracker',
      theme: ThemeData(colorSchemeSeed: green),
      darkTheme: ThemeData(colorSchemeSeed: green, brightness: Brightness.dark),
      home: const Dashboard()));
}

class Dashboard extends StatefulWidget {
  const Dashboard({super.key});
  @override
  createState() => _Dashboard();
}

class _Dashboard extends State<Dashboard> with WidgetsBindingObserver {
  db.State? s;
  bool loading = true, busy = false, allowed = true;
  late final Timer timer;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    timer = Timer.periodic(const Duration(minutes: 1), (_) => run(db.Store.refresh, alarms: false));
    Alarms.allowed(ask: true).whenComplete(() => run(db.Store.refresh));
  }

  @override
  void dispose() {
    timer.cancel();
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) run(db.Store.refresh);
  }

  Future<void> run(Future<db.State?> Function() op, {bool alarms = true}) async {
    if (busy) return;
    busy = true;
    try {
      final next = await op();
      if (alarms && next != null) await Alarms.sync(next);
      final ok = await Alarms.allowed();
      if (mounted) setState(() { s = next; allowed = ok; loading = false; });
    } catch (e) {
      if (mounted) {
        setState(() => loading = false);
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('$e')));
      }
    } finally {
      busy = false;
    }
  }

  Future<void> open(Widget page) async {
    await Navigator.push(context, MaterialPageRoute(builder: (_) => page));
    await run(db.Store.refresh);
  }

  @override
  Widget build(BuildContext context) {
    final s = this.s;
    if (loading) return const Scaffold(body: Center(child: CircularProgressIndicator()));
    if (s == null) {
      return Scaffold(body: Center(child: FilledButton(
          onPressed: () => open(const GoalScreen()), child: const Text('Set your savings goal'))));
    }
    final next = s.unpaid.firstOrNull;
    var wait = '';
    if (next != null) {
      final d = next.$1;
      final left = DateTime(d.year, d.month, d.day, s.i('minute') ~/ 60, s.i('minute') % 60).difference(DateTime.now());
      wait = left.isNegative ? 'Due now' : 'In ${left.inDays}d ${left.inHours % 24}h ${left.inMinutes % 60}m';
    }
    final left = s.i('target') - s.balance;
    return Scaffold(
      appBar: AppBar(title: Text('${s.g['name']}'), actions: [
        IconButton(tooltip: 'Edit goal', icon: const Icon(Icons.edit), onPressed: () => open(GoalScreen(s: s))),
        IconButton(tooltip: 'Alarm settings', icon: const Icon(Icons.alarm), onPressed: () => open(AlarmScreen(s))),
        IconButton(tooltip: 'History', icon: const Icon(Icons.history), onPressed: () => open(HistoryScreen(s))),
      ]),
      body: ListView(padding: const EdgeInsets.all(24), children: [
        if (!allowed)
          MaterialBanner(content: const Text('Alarms are blocked. Allow notifications and exact alarms.'), actions: [
            TextButton(onPressed: () async { await Alarms.allowed(ask: true); await run(db.Store.refresh); }, child: const Text('Allow')),
          ]),
        Text(money(s.cur, s.balance), style: Theme.of(context).textTheme.displayMedium?.copyWith(color: green)),
        Text('saved of ${money(s.cur, s.i('target'))}'),
        const SizedBox(height: 12),
        LinearProgressIndicator(value: (s.balance / s.i('target')).clamp(0, 1).toDouble(), minHeight: 20,
            color: green, borderRadius: BorderRadius.circular(10)),
        const SizedBox(height: 8),
        Text(left <= 0 ? 'Goal reached!' : '${money(s.cur, left)} to go, ${s.cyclesLeft} deposits'
            '${s.finish == null ? '' : ', finishing ${key(s.finish!)}'}'),
        if (s.overdue > 0)
          Card(color: amber, child: ListTile(
              textColor: Colors.white, iconColor: Colors.white, leading: const Icon(Icons.priority_high),
              title: Text('Delayed: ${money(s.cur, s.overdue)} due'),
              subtitle: const Text('Tap to pay in full or spread it out'),
              onTap: () => catchUp(s))),
        if (next != null && left > 0)
          ListTile(contentPadding: EdgeInsets.zero, title: Text('Next alarm: $wait'),
              subtitle: Text('${money(s.cur, next.$2)} on ${key(next.$1)}')),
        const SizedBox(height: 16),
        FilledButton.icon(icon: const Icon(Icons.add), label: const Text('Deposit'), onPressed: () async {
          final r = await ask(context, 'Log deposit', amount: next?.$2 ?? s.i('amount'));
          if (r != null) await run(() => db.Store.deposit(r.$1));
        }),
        OutlinedButton.icon(icon: const Icon(Icons.snooze), label: Text('Snooze ${s.i('snooze')} min'),
            onPressed: () => run(() async { await db.Store.snooze(); return db.Store.refresh(); })),
        TextButton.icon(icon: const Icon(Icons.remove), label: const Text('Deduct / Bawas'),
            style: TextButton.styleFrom(foregroundColor: red), onPressed: () async {
          final r = await ask(context, 'Deduct / Bawas', reason: true);
          if (r != null) await run(() => db.Store.deduct(r.$1, r.$2));
        }),
      ]),
    );
  }

  Future<void> catchUp(db.State s) async {
    final n = await showModalBottomSheet<int>(context: context, builder: (c) => SafeArea(
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          for (final (n, label) in [(0, 'Pay ${money(s.cur, s.overdue)} now'), (2, 'Spread over next 2'), (4, 'Spread over next 4'), (8, 'Spread over next 8')])
            ListTile(title: Text(label), onTap: () => Navigator.pop(c, n)),
        ])));
    if (n != null) await run(() => n == 0 ? db.Store.deposit(s.overdue) : db.Store.spread(n));
  }
}
