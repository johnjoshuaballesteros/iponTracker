import 'dart:async';
import 'package:flutter/material.dart';
import 'alarms.dart';
import 'data.dart' as db;
import 'logic.dart';
import 'screens.dart';
import 'ui.dart';

const green = Color(0xFF12724A), amber = Color(0xFFB86E00), red = Color(0xFFB3261E);

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await loadPrefs();
  await Alarms.init();
  runApp(ValueListenableBuilder(valueListenable: prefs, builder: (_, p, __) => MaterialApp(
      title: 'Ipon Tracker', debugShowCheckedModeBanner: false,
      theme: theme(Brightness.light), darkTheme: theme(Brightness.dark), themeMode: p.$2,
      home: Dashboard())));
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

  void relabel() { if (s != null) Alarms.sync(s!); }

  @override
  void dispose() {
    prefs.removeListener(relabel);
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
      if (next != null) prefs.removeListener(relabel);
      if (next != null) prefs.addListener(relabel);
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
      return Scaffold(appBar: AppBar(actions: toggles(context)), body: Center(child: Column(mainAxisSize: MainAxisSize.min, children: [
        const Logo(120), const SizedBox(height: 24),
        Text('Ipon Tracker', style: Theme.of(context).textTheme.headlineMedium),
        const SizedBox(height: 24),
        FilledButton(onPressed: () => open(const GoalScreen()), child: Text(tr('Set your savings goal', 'Gumawa ng ipon goal'))),
      ])));
    }
    final next = s.unpaid.firstOrNull;
    var wait = '';
    if (next != null) {
      final d = next.$1;
      final left = DateTime(d.year, d.month, d.day, s.i('minute') ~/ 60, s.i('minute') % 60).difference(DateTime.now());
      wait = left.isNegative ? tr('Due now', 'Oras na') : '${left.inDays}d ${left.inHours % 24}h ${left.inMinutes % 60}m';
    }
    final left = s.i('target') - s.balance;
    final value = (s.balance / s.i('target')).clamp(0, 1).toDouble();
    const white = TextStyle(color: Colors.white);
    return Scaffold(
      appBar: AppBar(title: const Row(children: [Logo(32), SizedBox(width: 8), Text('Ipon')]), actions: toggles(context)),
      bottomNavigationBar: NavigationBar(
        onDestinationSelected: (i) {
          if (i == 1) open(GoalScreen(s: s));
          if (i == 2) open(AlarmScreen(s));
          if (i == 3) open(HistoryScreen(s));
        },
        destinations: [
          NavigationDestination(icon: const Icon(Icons.home), label: 'Home'),
          NavigationDestination(icon: const Icon(Icons.flag), label: tr('Goal', 'Layunin')),
          NavigationDestination(icon: const Icon(Icons.alarm), label: 'Alarm'),
          NavigationDestination(icon: const Icon(Icons.history), label: tr('History', 'Talaan')),
        ]),
      body: ListView(padding: const EdgeInsets.all(16), children: [
        if (!allowed)
          MaterialBanner(content: Text(tr('Alarms are blocked. Allow notifications and exact alarms.', 'Naka-block ang alarm. Payagan ang notifications at exact alarms.')), actions: [
            TextButton(onPressed: () async { await Alarms.allowed(ask: true); await run(db.Store.refresh); }, child: Text(tr('Allow', 'Payagan'))),
          ]),
        Container(
          padding: const EdgeInsets.all(24),
          decoration: BoxDecoration(borderRadius: BorderRadius.circular(28),
              gradient: const LinearGradient(colors: [Color(0xFF12724A), Color(0xFF0A4A38)])),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text('${s.g['name']}', style: white),
            FittedBox(child: Text(money(s.cur, s.balance), style: white.copyWith(fontSize: 44, fontWeight: FontWeight.bold))),
            Text('${tr('of', 'sa')} ${money(s.cur, s.i('target'))} (${(value * 100).floor()}%)', style: white),
            const SizedBox(height: 16),
            LinearProgressIndicator(value: value, minHeight: 12, color: const Color(0xFFFFC83D),
                backgroundColor: Colors.white24, borderRadius: BorderRadius.circular(6)),
            const SizedBox(height: 12),
            Text(left <= 0 ? tr('Goal reached!', 'Naabot mo na!') : '${money(s.cur, left)} ${tr('to go', 'pa ang kulang')}, ${s.cyclesLeft} ${tr('deposits', 'hulog')}'
                '${s.finish == null ? '' : ' (${key(s.finish!)})'}', style: white),
          ])),
        const SizedBox(height: 12),
        if (s.overdue > 0)
          Card(color: amber, child: ListTile(
              textColor: Colors.white, iconColor: Colors.white, leading: const Icon(Icons.priority_high),
              title: Text('${tr('Delayed', 'Naantala')}: ${money(s.cur, s.overdue)}'),
              subtitle: Text(tr('Tap to pay in full or spread it out', 'Pindutin para bayaran nang buo o hati-hatiin')),
              onTap: () => catchUp(s))),
        if (next != null && left > 0)
          Card(child: ListTile(leading: const Icon(Icons.alarm), title: Text('${tr('Next alarm', 'Susunod na alarm')}: $wait'),
              subtitle: Text('${money(s.cur, next.$2)}, ${key(next.$1)}'))),
        const SizedBox(height: 12),
        FilledButton.icon(icon: const Icon(Icons.add), label: Text(tr('Deposit', 'Maghulog')), onPressed: () async {
          final r = await ask(context, tr('Log deposit', 'Itala ang hulog'), amount: next?.$2 ?? s.i('amount'));
          if (r != null) await confirmDeposit(s, r.$1);
        }),
        const SizedBox(height: 8),
        OutlinedButton.icon(icon: const Icon(Icons.snooze), label: Text('Snooze ${s.i('snooze')} min'),
            onPressed: () => run(() async { await db.Store.snooze(); return db.Store.refresh(); })),
        TextButton.icon(icon: const Icon(Icons.remove), label: Text(tr('Deduct', 'Bawas')),
            style: TextButton.styleFrom(foregroundColor: Theme.of(context).colorScheme.error), onPressed: () async {
          final r = await ask(context, tr('Deduct', 'Bawas'), reason: true);
          if (r != null) await run(() => db.Store.deduct(r.$1, r.$2));
        }),
      ]),
    );
  }

  Future<void> confirmDeposit(db.State s, int amount) async {
    final yes = await showDialog<bool>(context: context, builder: (c) => AlertDialog(
        icon: const Logo(48),
        title: Text(tr('Confirm deposit', 'Kumpirmahin ang hulog')),
        content: Text('${tr('Deposit', 'Ihulog ang')} ${money(s.cur, amount)}?\n\n'
            '${tr('New balance', 'Bagong ipon')}: ${money(s.cur, s.balance + amount)}', textAlign: TextAlign.center),
        actions: [
          TextButton(onPressed: () => Navigator.pop(c, false), child: Text(tr('Cancel', 'Kanselahin'))),
          FilledButton(onPressed: () => Navigator.pop(c, true), child: Text(tr('Yes, deposit', 'Oo, ihulog'))),
        ]));
    if (yes == true && mounted) await run(() => db.Store.deposit(amount));
  }

  Future<void> catchUp(db.State s) async {
    final n = await showModalBottomSheet<int>(context: context, builder: (c) => SafeArea(
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          for (final (n, label) in [(0, '${tr('Pay now', 'Bayaran na')}: ${money(s.cur, s.overdue)}'), (2, tr('Spread over next 2', 'Hatiin sa susunod na 2')), (4, tr('Spread over next 4', 'Hatiin sa susunod na 4')), (8, tr('Spread over next 8', 'Hatiin sa susunod na 8'))])
            ListTile(title: Text(label), onTap: () => Navigator.pop(c, n)),
        ])));
    if (n == 0) await confirmDeposit(s, s.overdue);
    if (n != null && n > 0) await run(() => db.Store.spread(n));
  }
}
