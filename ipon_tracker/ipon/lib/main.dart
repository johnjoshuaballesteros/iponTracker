import 'dart:async';
import 'package:flutter/material.dart';
import 'alarms.dart';
import 'budget.dart';
import 'chart.dart';
import 'history.dart';
import 'lock.dart';
import 'reminders.dart';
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
      title: 'Balans', debugShowCheckedModeBanner: false,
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
  int tab = 0, spentMonth = 0;
  List<int> trendSave = [], trendSpend = [];
  List<Map<String, Object?>> soonBills = [];
  int owedToMe = 0, iOwe = 0;
  Map<String, int> accounts = {};
  List<DateTime> trendMonths = [];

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
      final m = DateTime.now();
      final r = await (await db.Store.db).rawQuery(
          "SELECT COALESCE(SUM(amount),0) AS s FROM expense WHERE category!='Income' AND at>=?", [DateTime(m.year, m.month).millisecondsSinceEpoch]);
      final now = DateTime.now();
      final months = [for (var k = 5; k >= 0; k--) DateTime(now.year, now.month - k)];
      int end(int k) => DateTime(months[k].year, months[k].month + 1).millisecondsSinceEpoch;
      final ex = await (await db.Store.db).query('expense', where: "category!='Income' AND at>=?", whereArgs: [months.first.millisecondsSinceEpoch]);
      final save = [for (var k = 0; k < 6; k++) list.fold<int>(0, (a, g) => a + (DateTime.parse('${g.g['created']}T00:00:00Z').millisecondsSinceEpoch < end(k) ? g.i('start') : 0) + g.tx.where((x) => (x['at'] as int) < end(k)).fold<int>(0, (b, x) => b + (x['type'] == 'in' ? 1 : -1) * (x['amount'] as int)))];
      final spend = [for (var k = 0; k < 6; k++) ex.where((x) => (x['at'] as int) >= months[k].millisecondsSinceEpoch && (x['at'] as int) < end(k)).fold<int>(0, (a, x) => a + (x['amount'] as int))];
      final limit = key(day(now).add(const Duration(days: 3)));
      final soon = (await db.Store.bills()).where((b) => (b['due'] as String).compareTo(limit) <= 0).toList();
      final led = await db.Store.ledger();
      final w = await db.Store.balances();
      int left(int dir) => led.where((l) => l['dir'] == dir).fold<int>(0, (a, l) => a + (l['amount'] as int) - (l['paid'] as int));
      if (mounted) setState(() { goals = list; spentMonth = r.first['s'] as int; trendSave = save; trendSpend = spend; trendMonths = months; soonBills = soon; owedToMe = left(1); iOwe = left(-1); accounts = w; });
      await Alarms.sync(list);
      final ok = await Alarms.allowed();
      if (mounted) setState(() => allowed = ok);
    } catch (e) {
      if (mounted) toast(context, e);
    }
  }

  Future<void> addMenu() async {
    final act = await showModalBottomSheet<String>(context: context, showDragHandle: true, builder: (c) => SafeArea(child: Column(mainAxisSize: MainAxisSize.min, children: [
          ListTile(leading: const Icon(Icons.add_card), title: Text(tr('Add income', 'Magdagdag ng income')), subtitle: const Text('Cash, GCash, Bank account'), onTap: () => Navigator.pop(c, 'in')),
          ListTile(leading: const Icon(Icons.swap_horiz), title: Text(tr('Move money', 'Maglipat ng pera')), subtitle: Text(tr('Between your accounts', 'Sa pagitan ng mga account mo')), onTap: () => Navigator.pop(c, 'move')),
        ])));
    if (act == null || !mounted) return;
    try {
      if (act == 'in') {
        final a = await pickAcct(context, tr('Receive into', 'Ilagay sa'));
        if (a == null || !mounted) return;
        final r = await ask(context, 'Income: ${acctName(a)}');
        if (r != null && mounted && await sure(context, tr('Confirm income', 'Kumpirmahin ang income'), '${money('₱', r.$1)} → ${acctName(a)}')) await db.Store.addIncome(a, r.$1);
      } else {
        final from = await pickAcct(context, tr('Move from', 'Mula sa'));
        if (from == null || !mounted) return;
        final to = await pickAcct(context, tr('Move to', 'Papunta sa'), skip: from);
        if (to == null || !mounted) return;
        final r = await ask(context, '${acctName(from)} → ${acctName(to)}');
        if (r != null && mounted && await sure(context, tr('Confirm transfer', 'Kumpirmahin ang lipat'), '${money('₱', r.$1)}: ${acctName(from)} → ${acctName(to)}')) await db.Store.moveMoney(from, to, r.$1);
      }
    } catch (e) {
      if (mounted) toast(context, e);
    }
    await load();
  }

  Future<void> open(Widget page) async {
    await Navigator.push(context, MaterialPageRoute(builder: (_) => page));
    await load();
  }

  Widget home(List<db.Goal> list) {
    final saved = list.fold(0, (a, g) => a + g.balance), utang = list.fold(0, (a, g) => a + g.utang);
    final today = day(DateTime.now());
    final due = list.where((g) => g.late > 0 || g.upcoming.firstOrNull == today).toList();
    const white = TextStyle(color: Colors.white);
    if (list.isEmpty) {
      return Center(child: Column(mainAxisSize: MainAxisSize.min, children: [
        Container(padding: const EdgeInsets.all(12), decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(24)), child: Image.asset('assets/wordmark.png', width: 200)),
        const SizedBox(height: 16),
        Text(tr('Start saving today', 'Simulan nang mag-ipon ngayon')), const SizedBox(height: 16),
        FilledButton(onPressed: () => open(const GoalScreen()), child: Text(tr('Create your first goal', 'Gumawa ng unang ipon'))),
      ]));
    }
    return RefreshIndicator(onRefresh: load, child: ListView(physics: const AlwaysScrollableScrollPhysics(), padding: const EdgeInsets.all(16), children: [
      if (!allowed)
        Card(color: amber, child: ListTile(textColor: Colors.white, leading: const Icon(Icons.alarm_off, color: Colors.white),
            title: Text(tr('Alarms are blocked', 'Naka-block ang alarm')), subtitle: Text(tr('Tap to allow', 'Pindutin para payagan')),
            onTap: () async { await Alarms.allowed(ask: true); await load(); })),
      Card(child: Padding(padding: const EdgeInsets.all(16), child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text(tr('My money (to spend and save)', 'Pera ko (panggastos at pang-ipon)')),
        Text(money('₱', accounts.values.fold(0, (a, b) => a + b)), style: Theme.of(context).textTheme.headlineSmall?.copyWith(color: green, fontWeight: FontWeight.bold)),
        const SizedBox(height: 8),
        Row(children: [for (final a in accts) Expanded(child: Column(children: [Text(acctName(a), style: const TextStyle(fontSize: 12)), Text(money('₱', accounts[a] ?? 0), style: const TextStyle(fontWeight: FontWeight.w600))]))]),
      ]))),
      const SizedBox(height: 12),
      Container(
          padding: const EdgeInsets.all(24),
          decoration: BoxDecoration(borderRadius: BorderRadius.circular(28),
              gradient: const LinearGradient(colors: [Color(0xFF12724A), Color(0xFF0A4A38)])),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(tr('Total savings', 'Kabuuang ipon'), style: white),
            FittedBox(child: Text(money('₱', saved), style: white.copyWith(fontSize: 44, fontWeight: FontWeight.bold))),
            Text('${list.length} ${tr('goals', 'ipon')}', style: white),
          ])),
      const SizedBox(height: 12),
      Card(child: Padding(padding: const EdgeInsets.all(16), child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text(tr('Last 6 months', 'Nakaraang 6 buwan'), style: Theme.of(context).textTheme.titleMedium),
        const SizedBox(height: 12),
        if (trendSave.isNotEmpty) TrendChart(trendSave, trendSpend, trendMonths),
        Align(alignment: Alignment.centerRight, child: TextButton(onPressed: () => open(const ReportScreen()), child: Text(tr('Yearly report', 'Taunang ulat')))),
      ]))),
      Row(children: [
        Expanded(child: Card(child: ListTile(title: Text(tr('Spent this month', 'Nagastos ngayong buwan'), style: const TextStyle(fontSize: 12)),
            subtitle: Text(money('₱', spentMonth), style: const TextStyle(fontSize: 18))))),
        Expanded(child: Card(child: ListTile(title: Text(tr('Savings debt', 'Utang sa ipon'), style: const TextStyle(fontSize: 12)),
            subtitle: Text(money('₱', utang), style: TextStyle(fontSize: 18, color: utang > 0 ? amber : null))))),
      ]),
      Row(children: [
        Expanded(child: Card(child: ListTile(title: Text(tr('To collect', 'Sisingilin'), style: const TextStyle(fontSize: 12)), subtitle: Text(money('₱', owedToMe), style: const TextStyle(fontSize: 18, color: green))))),
        Expanded(child: Card(child: ListTile(title: Text(tr('I owe', 'Utang ko'), style: const TextStyle(fontSize: 12)), subtitle: Text(money('₱', iOwe), style: TextStyle(fontSize: 18, color: iOwe > 0 ? amber : null))))),
      ]),
      Padding(padding: const EdgeInsets.symmetric(vertical: 8), child: Text(tr('Needs your attention', 'Kailangan ng pansin'), style: Theme.of(context).textTheme.titleMedium)),
      for (final b in soonBills)
        Builder(builder: (_) {
          final late = (b['due'] as String).compareTo(key(today)) < 0, c = late ? Theme.of(context).colorScheme.error : null;
          return Card(child: ListTile(
              leading: Icon(late ? Icons.error : Icons.receipt_long, color: c ?? amber),
              title: Text('${b['name']}: ${money('₱', b['amount'] as int)}'),
              subtitle: Text('${b['due']}${late ? ' · ${tr('OVERDUE', 'LAMPAS NA')}' : ''}', style: TextStyle(color: c)),
              trailing: FilledButton.tonal(onPressed: () async {
                if (await payBillFlow(context, b)) await load();
              }, child: Text(tr('Paid', 'Bayad na')))));
        }),
      if (due.isEmpty && soonBills.isEmpty) Card(child: ListTile(leading: const Icon(Icons.check_circle, color: green), title: Text(tr('Nothing to deposit today', 'Walang hulog ngayon')))),
      for (final g in due)
        Card(child: ListTile(
            leading: Icon(g.late > 0 ? Icons.priority_high : Icons.alarm, color: g.late > 0 ? amber : green),
            title: Text(g.name),
            subtitle: Text(g.late > 0 ? '${tr('Delayed', 'Naantala')}: ${g.late}x' : tr('Deposit day today', 'Araw ng hulog ngayon')),
            trailing: FilledButton.tonal(onPressed: () => open(Detail(g.id)), child: Text(tr('Deposit', 'Maghulog'))))),
    ]));
  }

  Widget goalList(List<db.Goal> list) => RefreshIndicator(onRefresh: load, child: ListView(
      physics: const AlwaysScrollableScrollPhysics(), padding: const EdgeInsets.fromLTRB(16, 16, 16, 96), children: [
        if (list.isEmpty) Padding(padding: const EdgeInsets.only(top: 80), child: Text(tr('No goals yet. Tap New goal.', 'Wala pang ipon. Pindutin ang Bagong ipon.'), textAlign: TextAlign.center)),
        for (final g in list)
          Card(child: ListTile(
              contentPadding: const EdgeInsets.all(16),
              title: Text('${g.name}: ${money('₱', g.balance)}'),
              subtitle: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text('Target ${money('₱', g.i('target'))} (${(g.balance * 100 / g.i('target')).floor()}%)'),
                const SizedBox(height: 8),
                LinearProgressIndicator(value: (g.balance / g.i('target')).clamp(0, 1).toDouble(), minHeight: 10, color: green),
                if (g.utang > 0) Text('Utang: ${money('₱', g.utang)}', style: const TextStyle(color: amber)),
                if (g.late > 0) Text('${tr('Delayed', 'Naantala')}: ${g.late}x', style: const TextStyle(color: amber)),
              ]),
              trailing: const Icon(Icons.chevron_right),
              onTap: () => open(Detail(g.id)))),
      ]));

  Widget settings() {
    final (lang, mode) = prefs.value;
    return ListView(padding: const EdgeInsets.all(16), children: [
      ListTile(title: Text(tr('Language', 'Wika')), subtitle: Padding(padding: const EdgeInsets.only(top: 8), child: SegmentedButton<String>(
          segments: const [ButtonSegment(value: 'en', label: Text('English')), ButtonSegment(value: 'tl', label: Text('Tagalog'))],
          selected: {lang}, onSelectionChanged: (v) => setPrefs(v.first, mode)))),
      ListTile(title: Text(tr('Appearance', 'Itsura')), subtitle: Padding(padding: const EdgeInsets.only(top: 8), child: SegmentedButton<ThemeMode>(
          segments: [
            ButtonSegment(value: ThemeMode.system, label: Text('Auto')),
            ButtonSegment(value: ThemeMode.light, icon: const Icon(Icons.light_mode), label: Text(tr('Light', 'Maliwanag'))),
            ButtonSegment(value: ThemeMode.dark, icon: const Icon(Icons.dark_mode), label: Text(tr('Dark', 'Madilim'))),
          ],
          selected: {mode}, onSelectionChanged: (v) => setPrefs(lang, v.first)))),
      const Divider(),
      ListTile(leading: const Icon(Icons.history), title: Text(tr('History', 'Kasaysayan')), onTap: () => open(const HistoryScreen())),
      ListTile(leading: const Icon(Icons.lock), title: const Text('PIN lock'), onTap: () => setPin(context)),
      ValueListenableBuilder<bool>(valueListenable: bioEnabled, builder: (_, on, __) => SwitchListTile(secondary: const Icon(Icons.fingerprint), title: const Text('Fingerprint unlock'), subtitle: Text(tr('Only fingerprints saved on this phone', 'Fingerprint lang na nasa phone')), value: on, onChanged: (v) => setBio(context, v))),
      ListTile(leading: const Icon(Icons.copy), title: const Text('Backup'), subtitle: Text(tr('Copy your data as text', 'Kopyahin ang data bilang text')), onTap: () => backup(context)),
      ListTile(leading: const Icon(Icons.restore), title: const Text('Restore'), onTap: () async { await restore(context); await load(); }),
      const Divider(),
      const ListTile(leading: Logo(32), title: Text('Balans'), subtitle: Text('Savings & Expense Tracker')),
    ]);
  }

  @override
  Widget build(BuildContext context) {
    final list = goals;
    final titles = ['Balans', tr('My savings', 'Mga ipon ko'), '', tr('Settings', 'Settings')];
    return Scaffold(
      appBar: tab == 2 ? null : AppBar(title: Row(children: [const Logo(32), const SizedBox(width: 8), Text(titles[tab])]), actions: [if (tab == 1) IconButton(tooltip: tr('History', 'Kasaysayan'), icon: const Icon(Icons.history), onPressed: () => open(const HistoryScreen(area: 'ipon')))]),
      floatingActionButton: tab == 1 ? FloatingActionButton.extended(onPressed: () => open(const GoalScreen()),
          icon: const Icon(Icons.add), label: Text(tr('New goal', 'Bagong ipon'))) : null,
      bottomNavigationBar: NavigationBar(
        selectedIndex: tab < 2 ? tab : tab + 1,
        onDestinationSelected: (i) {
          if (i == 2) {
            addMenu();
            return;
          }
          setState(() => tab = i < 2 ? i : i - 1);
          load();
        },
        destinations: [
          const NavigationDestination(icon: Icon(Icons.home_outlined), selectedIcon: Icon(Icons.home), label: 'Home'),
          NavigationDestination(icon: const Icon(Icons.savings_outlined), selectedIcon: const Icon(Icons.savings), label: tr('Savings', 'Ipon')),
          NavigationDestination(icon: const Icon(Icons.add_circle, size: 38, color: green), label: tr('Add', 'Dagdag')),
          NavigationDestination(icon: const Icon(Icons.pie_chart_outline), selectedIcon: const Icon(Icons.pie_chart), label: tr('Budget', 'Badyet')),
          const NavigationDestination(icon: Icon(Icons.settings_outlined), selectedIcon: Icon(Icons.settings), label: 'Settings'),
        ]),
      body: list == null ? const Center(child: CircularProgressIndicator()) : switch (tab) {
        0 => home(list),
        1 => goalList(list),
        2 => const MoneyTab(),
        _ => settings(),
      },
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
  bool busy = false, ok = false;

  @override
  void initState() {
    super.initState();
    run(() async {});
  }

  Future<void> run(Future<void> Function() op) async {
    if (busy) return;
    busy = true;
    ok = false;
    try {
      await op();
      ok = true;
      final list = await db.Store.all();
      await Alarms.sync(list);
      if (mounted) setState(() => g = list.where((x) => x.id == widget.id).firstOrNull);
    } catch (e) {
      if (mounted) toast(context, e);
    } finally {
      busy = false;
    }
  }

  Future<String> depositText(db.Goal g, int amount, String acct) async {
    final after = (await db.Store.balances())[acct]! - amount;
    return '${g.name}: ${money('₱', amount)}\n${acctName(acct)}: ${money('₱', after)} ${tr('left', 'matitira')}';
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
          if (!await confirm(tr('Delete goal?', 'Burahin ang ipon?'), tr('Its history will be lost and your deposits return to your accounts.', 'Mawawala ang talaan nito at babalik sa mga account mo ang mga naihulog.'))) return;
          await run(() => db.Store.delete(g.id));
          if (ok && context.mounted) Navigator.pop(context);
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
          if (r == null) return;
          final acct = await pickAcct(context, tr('Take from', 'Kunin mula sa'), need: r.$1);
          if (acct == null) return;
          if ((await db.Store.balances())[acct]! < r.$1) {
            if (context.mounted) toast(context, '${tr('Not enough in', 'Kulang ang')} ${acctName(acct)}.');
            return;
          }
          if (await confirm(tr('Confirm deposit', 'Kumpirmahin ang hulog'), await depositText(g, r.$1, acct))) {
            await run(() => db.Store.add(g.id, 'in', r.$1, '', acct));
            if (ok && mounted) toast(context, tr('Deposit saved. Keep it up!', 'Naihulog na. Ipagpatuloy mo!'));
          }
        }),
        OutlinedButton.icon(icon: const Icon(Icons.remove), label: Text(tr('Withdraw', 'Bawas')),
            style: OutlinedButton.styleFrom(foregroundColor: error), onPressed: () async {
          final r = await ask(context, tr('Withdraw', 'Bawas'), reason: true);
          if (r == null) return;
          final acct = await pickAcct(context, tr('Put money in', 'Ilagay ang pera sa'));
          if (acct == null) return;
          final note = g.emergency ? '' : tr('\nThis becomes utang to pay back.', '\nMagiging utang ito na huhulugan mo.');
          if (await confirm(tr('Confirm withdrawal', 'Kumpirmahin ang bawas'), '${money('₱', r.$1)}$note')) {
            await run(() => db.Store.add(g.id, 'out', r.$1, r.$2, acct));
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
                    if (r != null && await confirm(tr('Save changes?', 'I-save ang pagbabago?'), '${money('₱', amount)} → ${money('₱', r.$1)}')) await run(() => db.Store.editTx(g.id, txId, r.$1));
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
