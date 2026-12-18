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
    final from = DateTime.parse('${g['created']}T00:00:00Z'), dep = _deposits;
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
    final dep = _deposits;
    return missed.where((d) => dep.isEmpty || d.isAfter(dep.last)).length;
  }

  Iterable<DateTime> get upcoming =>
      periods.where((p) => !p.$2 && !p.$1.isBefore(day(DateTime.now()))).map((p) => p.$1);
}

class Store {
  static Database? _db;
  static Future<Database> get db async => _db ??= await openDatabase(
        join(await getDatabasesPath(), 'ipon2.db'),
        version: 4,
        onUpgrade: (d, old, _) async {
          if (old < 2) await d.execute('CREATE TABLE expense(id INTEGER PRIMARY KEY AUTOINCREMENT, category TEXT, amount INTEGER CHECK(amount>0), note TEXT, at INTEGER)');
          if (old < 3) {
            await d.execute('ALTER TABLE goal ADD COLUMN target_date TEXT');
            await d.execute('CREATE TABLE lim(category TEXT PRIMARY KEY, amount INTEGER NOT NULL)');
          }
          if (old < 4) {
            await d.execute('CREATE TABLE bill(id INTEGER PRIMARY KEY AUTOINCREMENT, name TEXT, category TEXT, amount INTEGER CHECK(amount>0), due TEXT, repeat INTEGER, dom INTEGER, paid INTEGER DEFAULT 0)');
            await d.execute('CREATE TABLE ledger(id INTEGER PRIMARY KEY AUTOINCREMENT, person TEXT, amount INTEGER CHECK(amount>0), dir INTEGER, due TEXT, note TEXT, created TEXT)');
            await d.execute('CREATE TABLE ledger_pay(id INTEGER PRIMARY KEY AUTOINCREMENT, ledger INTEGER, amount INTEGER CHECK(amount>0), at INTEGER)');
          }
        },
        onCreate: (d, _) async {
          await d.execute('CREATE TABLE expense(id INTEGER PRIMARY KEY AUTOINCREMENT, category TEXT, amount INTEGER CHECK(amount>0), note TEXT, at INTEGER)');
          await d.execute('CREATE TABLE lim(category TEXT PRIMARY KEY, amount INTEGER NOT NULL)');
          await d.execute('CREATE TABLE bill(id INTEGER PRIMARY KEY AUTOINCREMENT, name TEXT, category TEXT, amount INTEGER CHECK(amount>0), due TEXT, repeat INTEGER, dom INTEGER, paid INTEGER DEFAULT 0)');
          await d.execute('CREATE TABLE ledger(id INTEGER PRIMARY KEY AUTOINCREMENT, person TEXT, amount INTEGER CHECK(amount>0), dir INTEGER, due TEXT, note TEXT, created TEXT)');
          await d.execute('CREATE TABLE ledger_pay(id INTEGER PRIMARY KEY AUTOINCREMENT, ledger INTEGER, amount INTEGER CHECK(amount>0), at INTEGER)');
          await d.execute('''CREATE TABLE goal(id INTEGER PRIMARY KEY AUTOINCREMENT, name TEXT NOT NULL,
            target INTEGER NOT NULL CHECK(target>0), start INTEGER NOT NULL CHECK(start>=0),
            emergency INTEGER, created TEXT, freq INTEGER, day INTEGER, minute INTEGER,
            loud INTEGER, snooze INTEGER, snooze_until INTEGER DEFAULT 0, target_date TEXT)''');
          await d.execute('''CREATE TABLE tx(id INTEGER PRIMARY KEY AUTOINCREMENT, goal INTEGER NOT NULL,
            type TEXT CHECK(type IN('in','out')), amount INTEGER CHECK(amount>0), note TEXT, at INTEGER)''');
        },
      );

  static Future<List<Goal>> all() async => (await db).transaction((t) async {
        final tx = await t.query('tx', orderBy: 'id');
        return [for (final g in await t.query('goal', orderBy: 'id')) Goal(g, tx.where((x) => x['goal'] == g['id']).toList())];
      });

  /// Balance check and insert happen in one transaction.
  static Future<void> add(int goal, String type, int amount, [String note = '']) async => (await db).transaction((t) async {
        final g = await t.query('goal', where: 'id=?', whereArgs: [goal]);
        final tx = await t.query('tx', where: 'goal=?', whereArgs: [goal], orderBy: 'id');
        if (g.isEmpty || amount <= 0 || (type == 'out' && amount > Goal(g.first, tx).balance)) {
          throw tr('Not enough savings or invalid amount.', 'Kulang ang ipon o mali ang halaga.');
        }
        await t.insert('tx', {'goal': goal, 'type': type, 'amount': amount, 'note': note, 'at': DateTime.now().millisecondsSinceEpoch});
        await t.update('goal', {'snooze_until': 0}, where: 'id=?', whereArgs: [goal]);
      });

  /// null amount deletes. Rolls back if savings would go negative.
  static Future<void> editTx(int goal, int id, int? amount) async => (await db).transaction((t) async {
        if (amount == null) {
          await t.delete('tx', where: 'id=?', whereArgs: [id]);
        } else {
          await t.update('tx', {'amount': amount}, where: 'id=?', whereArgs: [id]);
        }
        final g = await t.query('goal', where: 'id=?', whereArgs: [goal]);
        final tx = await t.query('tx', where: 'goal=?', whereArgs: [goal], orderBy: 'id');
        if (Goal(g.first, tx).balance < 0) throw tr('Savings would go negative.', 'Magiging negatibo ang ipon.');
      });

  static Future<void> transfer(Goal from, Goal to, int amount) async => (await db).transaction((t) async {
        final tx = await t.query('tx', where: 'goal=?', whereArgs: [from.id], orderBy: 'id');
        if (amount <= 0 || amount > Goal(from.g, tx).balance) throw tr('Not enough savings.', 'Kulang ang ipon.');
        final at = DateTime.now().millisecondsSinceEpoch;
        await t.insert('tx', {'goal': from.id, 'type': 'out', 'amount': amount, 'note': '↔ ${to.name}', 'at': at});
        await t.insert('tx', {'goal': to.id, 'type': 'in', 'amount': amount, 'note': '↔ ${from.name}', 'at': at});
      });

  static Future<List<Map<String, Object?>>> bills() async => (await db).query('bill', where: 'paid=0', orderBy: 'due');

  static Future<List<Map<String, Object?>>> ledger() async => (await db).rawQuery(
      'SELECT l.*, COALESCE((SELECT SUM(amount) FROM ledger_pay WHERE ledger=l.id),0) AS paid FROM ledger l ORDER BY id DESC');

  /// Logs the expense and moves a repeating bill to its next date. Safe against double taps.
  static Future<void> payBill(int id, String due) async => (await db).transaction((t) async {
        final r = await t.query('bill', where: 'id=? AND due=? AND paid=0', whereArgs: [id, due]);
        if (r.isEmpty) return;
        final b = r.first, rep = b['repeat'] as int, d = DateTime.parse('${due}T00:00:00Z');
        await t.insert('expense', {'category': b['category'] == 'Load' ? 'Load' : 'Bills', 'amount': b['amount'], 'note': b['name'], 'at': DateTime.now().millisecondsSinceEpoch});
        final next = rep == 1 ? dues(Freq.monthly, b['dom'] as int, d.add(const Duration(days: 1))).first : d.add(const Duration(days: 7));
        await t.update('bill', rep == 0 ? {'paid': 1} : {'due': key(next)}, where: 'id=?', whereArgs: [id]);
      });

  static Future<void> save(int? id, Map<String, Object?> v) async {
    final d = await db;
    if (id == null) {
      await d.insert('goal', {...v, 'created': key(day(DateTime.now()))});
    } else {
      await d.update('goal', v, where: 'id=?', whereArgs: [id]);
    }
  }

  static Future<void> delete(int id) async => (await db).transaction((t) async {
        await t.delete('tx', where: 'goal=?', whereArgs: [id]);
        await t.delete('goal', where: 'id=?', whereArgs: [id]);
      });

  static Future<void> snooze(Goal g) async => (await db).update(
      'goal', {'snooze_until': DateTime.now().millisecondsSinceEpoch + g.i('snooze') * 60000},
      where: 'id=?', whereArgs: [g.id]);
}
