import 'package:path/path.dart';
import 'package:sqflite/sqflite.dart';
import 'logic.dart';
import 'ui.dart';

class State {
  State(this.g, this.tx, this.now);
  final Map<String, Object?> g;
  final List<Map<String, Object?>> tx;
  final DateTime now;
  int i(String k) => g[k] as int;
  String get cur => g['currency'] as String;
  Freq get freq => Freq.values[i('freq')];
  int sum(String t, [int after = 0]) => tx
      .where((x) => x['type'] == t && (x['id'] as int) > after)
      .fold(0, (a, x) => a + (x['amount'] as int));
  int get balance => i('start') + sum('deposit') - sum('deduct');
  int get paid => sum('deposit', i('anchor_tx'));

  /// (date, amount, cumulative expected since anchor)
  Iterable<(DateTime, int, int)> get plan sync* {
    var total = i('carried'), n = 0;
    for (final d in dues(freq, i('day'), DateTime.parse('${g['anchor']}T00:00:00Z'))) {
      final a = cycleAmount(n++, i('amount'), i('extra'), i('extra_n'));
      yield (d, a, total += a);
    }
  }

  int get net => plan.takeWhile((p) => p.$1.isBefore(day(now))).fold(i('carried'), (_, p) => p.$3) - paid;
  int get overdue => net > 0 ? net : 0;
  Iterable<(DateTime, int, int)> get unpaid => plan.where((p) => p.$3 > paid && !p.$1.isBefore(day(now)));
  int get unbilledExtra {
    var billed = plan.takeWhile((p) => p.$1.isBefore(day(now))).length;
    var left = 0;
    for (; billed < i('extra_n'); billed++) {
      left += cycleAmount(billed, 0, i('extra'), i('extra_n'));
    }
    return left;
  }

  int get cyclesLeft => cycles(i('target') - balance, i('amount'));
  DateTime? get finish => cyclesLeft == 0 || cyclesLeft > 5000 ? null : unpaid.elementAt(cyclesLeft - 1).$1;
}

class Store {
  static Database? _db;
  static Future<Database> get db async => _db ??= await openDatabase(
        join(await getDatabasesPath(), 'ipon.db'),
        version: 1,
        onCreate: (d, _) async {
          await d.execute('''CREATE TABLE goal(id INTEGER PRIMARY KEY CHECK(id=1),
            name TEXT NOT NULL, target INTEGER NOT NULL CHECK(target>0),
            start INTEGER NOT NULL CHECK(start>=0), currency TEXT NOT NULL,
            amount INTEGER NOT NULL CHECK(amount>0), freq INTEGER, day INTEGER, minute INTEGER,
            loud INTEGER, snooze INTEGER, anchor TEXT, anchor_tx INTEGER,
            carried INTEGER, extra INTEGER, extra_n INTEGER, snooze_until INTEGER)''');
          await d.execute('''CREATE TABLE tx(id INTEGER PRIMARY KEY AUTOINCREMENT,
            type TEXT CHECK(type IN('deposit','deduct','delay')), amount INTEGER CHECK(amount>0),
            note TEXT, at INTEGER, due TEXT, UNIQUE(type,due))''');
        },
      );

  static Future<State?> _read(DatabaseExecutor d) async {
    final g = await d.query('goal');
    return g.isEmpty ? null : State(g.first, await d.query('tx', orderBy: 'id DESC'), DateTime.now());
  }

  /// Every read-check-write runs in one transaction: all or nothing.
  static Future<State?> _run(Future<void> Function(Transaction t, State? s) f) async =>
      (await db).transaction((t) async {
        await f(t, await _read(t));
        return _read(t);
      });

  static Future<void> _log(Transaction t, String type, int amount, String note, [String? due]) => t.insert(
      'tx', {'type': type, 'amount': amount, 'note': note, 'due': due, 'at': DateTime.now().millisecondsSinceEpoch},
      conflictAlgorithm: ConflictAlgorithm.ignore);

  static Future<State?> refresh() => _run((t, s) async {
        if (s == null) return;
        for (final p in s.plan.takeWhile((p) => p.$1.isBefore(day(s.now)))) {
          final short = p.$3 - s.paid;
          if (short > 0) await _log(t, 'delay', short < p.$2 ? short : p.$2, 'Missed ${key(p.$1)}', key(p.$1));
        }
      });

  static Future<State?> deposit(int a) => _run((t, s) async {
        if (s == null || a <= 0) throw tr('Enter an amount above zero.', 'Maglagay ng halagang higit sa zero.');
        await _log(t, 'deposit', a, 'Deposit');
        await t.update('goal', {'snooze_until': 0});
      });

  static Future<State?> deduct(int a, String why) => _run((t, s) async {
        if (s == null || a <= 0 || why.trim().isEmpty) throw tr('Enter an amount and a reason.', 'Maglagay ng halaga at dahilan.');
        if (a > s.balance) throw '${tr('Your savings are only', 'Ang ipon mo ay')} ${money(s.cur, s.balance)}.';
        final added = cycles(s.i('target') - s.balance + a, s.i('amount')) - s.cyclesLeft;
        await _log(t, 'deduct', a, '${why.trim()} (+$added cycles)');
      });

  static Future<State?> spread(int n) => _run((t, s) async {
        if (s == null || n < 1 || s.overdue == 0) return;
        await t.update('goal', {..._reanchor(s), 'carried': 0, 'extra': s.overdue + s.unbilledExtra, 'extra_n': n});
      });

  static Map<String, Object?> _reanchor(State s) => {
        'anchor': key(day(DateTime.now())),
        'anchor_tx': s.tx.isEmpty ? 0 : s.tx.first['id'],
      };

  static Future<State?> save(Map<String, Object?> v) => _run((t, s) async {
        if (s == null) {
          await t.insert('goal', {
            'id': 1, 'freq': 1, 'day': 5, 'minute': 540, 'amount': 50000, 'loud': 1, 'snooze': 10,
            'anchor': key(day(DateTime.now())), 'anchor_tx': 0,
            'carried': 0, 'extra': 0, 'extra_n': 0, 'snooze_until': 0, ...v,
          });
          return;
        }
        if (v.containsKey('start') && (v['start'] as int) + s.sum('deposit') < s.sum('deduct')) {
          throw tr('Starting balance is too low for your deductions.', 'Masyadong mababa ang panimulang ipon para sa mga bawas.');
        }
        final changed = ['amount', 'freq', 'day'].any((k) => v.containsKey(k) && v[k] != s.g[k]);
        await t.update('goal', {
          ...v,
          if (changed) ...{..._reanchor(s), 'carried': s.net + s.unbilledExtra, 'extra': 0, 'extra_n': 0},
        });
      });

  static Future<void> snooze() async => (await db).rawUpdate('UPDATE goal SET snooze_until=? + snooze*60000',
      [DateTime.now().millisecondsSinceEpoch]);
}
