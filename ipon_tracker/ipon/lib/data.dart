import 'package:path/path.dart';
import 'package:sqflite/sqflite.dart';
import 'logic.dart';
import 'ui.dart';

class Goal {
  Goal(this.g, this.tx);
  final Map<String, Object?> g;
  final List<Map<String, Object?>> tx; // oldest first
  int i(String k) => g[k] as int;
  int get id => i('id');
  String get name => g['name'] as String;
  bool get emergency => i('emergency') == 1;
  int get balance => tx.fold(i('start'), (a, x) => a + (x['type'] == 'in' ? 1 : -1) * (x['amount'] as int));

  /// Withdrawals from non-emergency goals are utang; later deposits repay it first.
  int get utang => emergency ? 0 : tx.fold(0, (d, x) {
        final a = x['amount'] as int;
        return x['type'] == 'out' ? ((x['note'] as String).startsWith('↔') ? d : d + a) : (d > a ? d - a : 0);
      });

  String? get pace {
    final s = g['target_date'] as String?, left = i('target') - balance;
    if (s == null || left <= 0) return null;
    final days = DateTime.parse('${s}T00:00:00Z').difference(day(DateTime.now())).inDays;
    if (days <= 0) return tr('Target date has passed', 'Lampas na sa target date');
    final weeks = (days + 6) ~/ 7;
    return '${tr('To reach $s', 'Para umabot sa $s')}: ${money('₱', (left + weeks - 1) ~/ weeks)} ${tr('per week', 'kada linggo')}';
  }

  List<DateTime> get _deposits => [
        for (final x in tx)
          if (x['type'] == 'in') day(DateTime.fromMillisecondsSinceEpoch(x['at'] as int))
      ];

  /// (due date, has a deposit in its period)
  Iterable<(DateTime, bool)> get periods sync* {
    final from = DateTime.parse('${g['sched_from'] ?? g['created']}T00:00:00Z'), dep = _deposits;
    var prev = from.subtract(const Duration(days: 1));
    for (final d in dues(Freq.values[i('freq')], i('day'), from)) {
      yield (d, dep.any((x) => x.isAfter(prev) && !x.isAfter(d)));
      prev = d;
    }
  }

  List<DateTime> get missed => [
        for (final p in periods.takeWhile((p) => p.$1.isBefore(day(DateTime.now()))))
          if (!p.$2) p.$1
      ];

  /// Missed schedules since the last deposit.
  int get late {
    if (balance >= i('target')) return 0;
    final dep = _deposits;
    return missed.where((d) => dep.isEmpty || d.isAfter(dep.last)).length;
  }

  Iterable<DateTime> get upcoming => balance >= i('target')
      ? <DateTime>[]
      : periods.where((p) => !p.$2 && !p.$1.isBefore(day(DateTime.now()))).map((p) => p.$1);
}

class Store {
  static Database? _db;
  static Future<Database> get db async => _db ??= await openDatabase(
        join(await getDatabasesPath(), 'ipon2.db'),
        version: 7,
        onUpgrade: (d, old, _) async {
          if (old < 2) await d.execute('CREATE TABLE expense(id INTEGER PRIMARY KEY AUTOINCREMENT, category TEXT, amount INTEGER CHECK(amount>0), note TEXT, at INTEGER)');
          if (old < 3) {
            await d.execute('ALTER TABLE goal ADD COLUMN target_date TEXT');
            await d.execute('CREATE TABLE lim(category TEXT PRIMARY KEY, amount INTEGER NOT NULL)');
          }
          if (old < 5) await d.execute('CREATE TABLE history(id INTEGER PRIMARY KEY AUTOINCREMENT, at INTEGER, area TEXT, text TEXT)');
          if (old < 4) {
            await d.execute('CREATE TABLE bill(id INTEGER PRIMARY KEY AUTOINCREMENT, name TEXT, category TEXT, amount INTEGER CHECK(amount>0), due TEXT, repeat INTEGER, dom INTEGER, paid INTEGER DEFAULT 0)');
            await d.execute('CREATE TABLE ledger(id INTEGER PRIMARY KEY AUTOINCREMENT, person TEXT, amount INTEGER CHECK(amount>0), dir INTEGER, due TEXT, note TEXT, created TEXT)');
            await d.execute('CREATE TABLE ledger_pay(id INTEGER PRIMARY KEY AUTOINCREMENT, ledger INTEGER, amount INTEGER CHECK(amount>0), at INTEGER)');
          }
          if (old < 6) await _v6(d);
          if (old < 7) await _v7(d);
        },
        onCreate: (d, _) async {
          await d.execute('CREATE TABLE expense(id INTEGER PRIMARY KEY AUTOINCREMENT, category TEXT, amount INTEGER CHECK(amount>0), note TEXT, at INTEGER)');
          await d.execute('CREATE TABLE lim(category TEXT PRIMARY KEY, amount INTEGER NOT NULL)');
          await d.execute('CREATE TABLE bill(id INTEGER PRIMARY KEY AUTOINCREMENT, name TEXT, category TEXT, amount INTEGER CHECK(amount>0), due TEXT, repeat INTEGER, dom INTEGER, paid INTEGER DEFAULT 0)');
          await d.execute('CREATE TABLE ledger(id INTEGER PRIMARY KEY AUTOINCREMENT, person TEXT, amount INTEGER CHECK(amount>0), dir INTEGER, due TEXT, note TEXT, created TEXT)');
          await d.execute('CREATE TABLE ledger_pay(id INTEGER PRIMARY KEY AUTOINCREMENT, ledger INTEGER, amount INTEGER CHECK(amount>0), at INTEGER)');
          await d.execute('CREATE TABLE history(id INTEGER PRIMARY KEY AUTOINCREMENT, at INTEGER, area TEXT, text TEXT)');
          await d.execute('''CREATE TABLE goal(id INTEGER PRIMARY KEY AUTOINCREMENT, name TEXT NOT NULL,
            target INTEGER NOT NULL CHECK(target>0), start INTEGER NOT NULL CHECK(start>=0),
            emergency INTEGER, created TEXT, freq INTEGER, day INTEGER, minute INTEGER,
            loud INTEGER, snooze INTEGER, snooze_until INTEGER DEFAULT 0, target_date TEXT)''');
          await d.execute('''CREATE TABLE tx(id INTEGER PRIMARY KEY AUTOINCREMENT, goal INTEGER NOT NULL,
            type TEXT CHECK(type IN('in','out')), amount INTEGER CHECK(amount>0), note TEXT, at INTEGER)''');
          await _v6(d);
          await _v7(d);
        },
      );

  static Future<void> _v6(Database d) async {
    for (final t in ['expense', 'tx', 'ledger', 'ledger_pay', 'bill']) {
      await d.execute("ALTER TABLE $t ADD COLUMN acct TEXT DEFAULT 'cash'");
    }
    await d.execute('CREATE TABLE xfer(id INTEGER PRIMARY KEY AUTOINCREMENT, at INTEGER, src TEXT, dst TEXT, amount INTEGER CHECK(amount>0), note TEXT)');
  }

  /// sched_from: when the reminder schedule last changed, so old dates are not counted as missed.
  static Future<void> _v7(Database d) => d.execute('ALTER TABLE goal ADD COLUMN sched_from TEXT');

  static Future<List<Goal>> all() async => (await db).transaction((t) async {
        final tx = await t.query('tx', orderBy: 'id');
        return [for (final g in await t.query('goal', orderBy: 'id')) Goal(g, tx.where((x) => x['goal'] == g['id']).toList())];
      });

  /// Balance check and insert happen in one transaction.
  static Future<void> add(int goal, String type, int amount, [String note = '', String acct = 'cash']) async => guarded((t) async {
        final g = await t.query('goal', where: 'id=?', whereArgs: [goal]);
        final tx = await t.query('tx', where: 'goal=?', whereArgs: [goal], orderBy: 'id');
        if (g.isEmpty || amount <= 0 || (type == 'out' && amount > Goal(g.first, tx).balance)) {
          throw tr('Not enough savings or invalid amount.', 'Kulang ang ipon o mali ang halaga.');
        }
        await t.insert('tx', {'goal': goal, 'type': type, 'amount': amount, 'note': note, 'acct': acct, 'at': DateTime.now().millisecondsSinceEpoch});
        await t.update('goal', {'snooze_until': 0}, where: 'id=?', whereArgs: [goal]);
        await log(t, 'ipon', '${type == 'in' ? tr('Deposit', 'Hulog') : tr('Withdrawal', 'Bawas')} ${money('₱', amount)} · ${g.first['name']}${note.isEmpty ? '' : ' ($note)'} · ${acctName(acct)}');
      });

  /// null amount deletes. Rolls back if savings would go negative.
  static Future<void> editTx(int goal, int id, int? amount) async => guarded((t) async {
        final found = await t.query('tx', where: 'id=?', whereArgs: [id]);
        if (found.isEmpty) return;
        final o = found.first;
        if ((o['note'] as String? ?? '').startsWith('↔')) throw tr('A transfer cannot be edited. Transfer it back instead.', 'Hindi puwedeng baguhin ang lipat. Ilipat pabalik na lang.');
        if (amount == null) {
          await t.delete('tx', where: 'id=?', whereArgs: [id]);
        } else {
          await t.update('tx', {'amount': amount}, where: 'id=?', whereArgs: [id]);
        }
        final g = await t.query('goal', where: 'id=?', whereArgs: [goal]);
        final tx = await t.query('tx', where: 'goal=?', whereArgs: [goal], orderBy: 'id');
        if (Goal(g.first, tx).balance < 0) throw tr('Savings would go negative.', 'Magiging negatibo ang ipon.');
        final kind = o['type'] == 'in' ? tr('deposit', 'hulog') : tr('withdrawal', 'bawas');
        await log(t, 'ipon', amount == null
            ? '${tr('Deleted', 'Binura')} $kind ${money('₱', o['amount'] as int)} · ${g.first['name']}'
            : '${tr('Edited', 'Binago')} $kind ${money('₱', o['amount'] as int)} → ${money('₱', amount)} · ${g.first['name']}');
      });

  static Future<void> transfer(Goal from, Goal to, int amount) async => (await db).transaction((t) async {
        final tx = await t.query('tx', where: 'goal=?', whereArgs: [from.id], orderBy: 'id');
        if (amount <= 0 || amount > Goal(from.g, tx).balance) throw tr('Not enough savings.', 'Kulang ang ipon.');
        final at = DateTime.now().millisecondsSinceEpoch;
        await t.insert('tx', {'goal': from.id, 'type': 'out', 'amount': amount, 'note': '↔ ${to.name}', 'at': at});
        await t.insert('tx', {'goal': to.id, 'type': 'in', 'amount': amount, 'note': '↔ ${from.name}', 'at': at});
        await log(t, 'ipon', '${tr('Transferred', 'Inilipat')} ${money('₱', amount)}: ${from.name} → ${to.name}');
      });

  static Future<List<Map<String, Object?>>> bills() async => (await db).query('bill', where: 'paid=0', orderBy: 'due');

  static Future<List<Map<String, Object?>>> ledger() async => (await db).rawQuery(
      'SELECT l.*, COALESCE((SELECT SUM(amount) FROM ledger_pay WHERE ledger=l.id),0) AS paid FROM ledger l ORDER BY id DESC');

  /// Logs the expense and moves a repeating bill to its next date. Safe against double taps.
  static Future<void> payBill(int id, String due, [String? acct]) async => guarded((t) async {
        final r = await t.query('bill', where: 'id=? AND due=? AND paid=0', whereArgs: [id, due]);
        if (r.isEmpty) return;
        final b = r.first, rep = b['repeat'] as int, d = DateTime.parse('${due}T00:00:00Z');
        await t.insert('expense', {'category': b['category'] == 'Load' ? 'Load' : 'Bills', 'amount': b['amount'], 'note': b['name'], 'acct': acct ?? b['acct'], 'at': DateTime.now().millisecondsSinceEpoch});
        final next = rep == 1 ? dues(Freq.monthly, b['dom'] as int, d.add(const Duration(days: 1))).first : d.add(const Duration(days: 7));
        await t.update('bill', rep == 0 ? {'paid': 1} : {'due': key(next)}, where: 'id=?', whereArgs: [id]);
      });

  static Future<void> log(DatabaseExecutor x, String area, String text) =>
      x.insert('history', {'at': DateTime.now().millisecondsSinceEpoch, 'area': area, 'text': text});

  static Future<Map<String, int>> _bal(DatabaseExecutor x) async {
    final m = {for (final a in accts) a: 0};
    Future<void> add(String sql, int sign) async {
      for (final r in await x.rawQuery(sql)) {
        m.update(r['acct'] as String? ?? 'cash', (v) => v + sign * (r['s'] as int? ?? 0), ifAbsent: () => 0);
      }
    }
    await add("SELECT acct, SUM(amount) s FROM expense WHERE category='Income' GROUP BY acct", 1);
    await add("SELECT acct, SUM(amount) s FROM expense WHERE category!='Income' GROUP BY acct", -1);
    await add("SELECT acct, SUM(amount) s FROM tx WHERE type='in' AND COALESCE(note,'') NOT LIKE '↔%' GROUP BY acct", -1);
    await add("SELECT acct, SUM(amount) s FROM tx WHERE type='out' AND COALESCE(note,'') NOT LIKE '↔%' GROUP BY acct", 1);
    await add("SELECT acct, SUM(amount) s FROM ledger WHERE dir=1 GROUP BY acct", -1);
    await add("SELECT acct, SUM(amount) s FROM ledger WHERE dir=-1 GROUP BY acct", 1);
    await add("SELECT p.acct acct, SUM(p.amount) s FROM ledger_pay p JOIN ledger l ON l.id=p.ledger WHERE l.dir=1 GROUP BY p.acct", 1);
    await add("SELECT p.acct acct, SUM(p.amount) s FROM ledger_pay p JOIN ledger l ON l.id=p.ledger WHERE l.dir=-1 GROUP BY p.acct", -1);
    await add("SELECT src acct, SUM(amount) s FROM xfer GROUP BY src", -1);
    await add("SELECT dst acct, SUM(amount) s FROM xfer GROUP BY dst", 1);
    return m;
  }

  static Future<Map<String, int>> balances() async => _bal(await db);

  /// Runs [f] in one transaction and rolls it back if any account would drop below zero.
  static Future<void> guarded(Future<void> Function(Transaction t) f) async => (await db).transaction((t) async {
        final before = await _bal(t);
        await f(t);
        final after = await _bal(t);
        for (final a in accts) {
          if (after[a]! < 0 && after[a]! < before[a]!) {
            throw '${tr('Not enough in', 'Kulang ang')} ${acctName(a)}. ${tr('Add income or move money first.', 'Magdagdag muna ng income o maglipat ng pera.')}';
          }
        }
      });

  static Future<void> addIncome(String acct, int amount) async => guarded((t) async {
        await t.insert('expense', {'category': 'Income', 'amount': amount, 'note': tr('Income received', 'Natanggap'), 'acct': acct, 'at': DateTime.now().millisecondsSinceEpoch});
        await log(t, 'pera', '${tr('Income', 'Income')} ${money('₱', amount)} → ${acctName(acct)}');
      });

  static Future<void> moveMoney(String from, String to, int amount) async => guarded((t) async {
        if (from == to || amount <= 0) throw tr('Choose two different accounts.', 'Pumili ng dalawang magkaibang account.');
        await t.insert('xfer', {'at': DateTime.now().millisecondsSinceEpoch, 'src': from, 'dst': to, 'amount': amount, 'note': ''});
        await log(t, 'pera', '${tr('Moved', 'Inilipat')} ${money('₱', amount)}: ${acctName(from)} → ${acctName(to)}');
      });

  static Future<void> save(int? id, Map<String, Object?> v) async {
    final d = await db, name = '${v['name']}';
    final dup = await d.query('goal', where: id == null ? 'LOWER(name)=?' : 'LOWER(name)=? AND id!=?', whereArgs: [name.toLowerCase(), if (id != null) id]);
    if (dup.isNotEmpty) throw tr('A goal with this name already exists.', 'May ipon nang ganyan ang pangalan.');
    if (id == null) {
      await d.insert('goal', {...v, 'created': key(day(DateTime.now())), 'sched_from': key(day(DateTime.now()))});
      await log(d, 'ipon', '${tr('New goal', 'Bagong ipon')}: ${v['name']} · ${money('₱', v['target'] as int)}');
    } else {
      final old = (await d.query('goal', where: 'id=?', whereArgs: [id])).first;
      final moved = v['freq'] != old['freq'] || v['day'] != old['day'];
      await d.update('goal', {...v, if (moved) 'sched_from': key(day(DateTime.now()))}, where: 'id=?', whereArgs: [id]);
      await log(d, 'ipon', '${tr('Edited goal', 'Binago ang ipon')}: ${v['name']} · ${money('₱', v['target'] as int)}');
    }
  }

  /// Deposits return to the accounts they came from. Goals with transfers cannot be deleted.
  static Future<void> delete(int id) async => guarded((t) async {
        final g = await t.query('goal', where: 'id=?', whereArgs: [id]);
        if (g.isEmpty) return;
        if ((await t.query('tx', where: "goal=? AND COALESCE(note,'') LIKE '↔%'", whereArgs: [id])).isNotEmpty) {
          throw tr('This goal has transfers. Move its savings out first.', 'May lipat-pondo ang ipon na ito. Ilabas muna ang laman.');
        }
        await t.delete('tx', where: 'goal=?', whereArgs: [id]);
        await t.delete('goal', where: 'id=?', whereArgs: [id]);
        await log(t, 'ipon', '${tr('Deleted goal', 'Binura ang ipon')}: ${g.first['name']}');
      });

  static Future<void> snooze(Goal g) async => (await db).update(
      'goal', {'snooze_until': DateTime.now().millisecondsSinceEpoch + g.i('snooze') * 60000},
      where: 'id=?', whereArgs: [g.id]);
}
