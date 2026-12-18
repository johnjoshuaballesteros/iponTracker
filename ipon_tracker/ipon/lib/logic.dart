/// Money is int centavos everywhere. Dates are UTC midnight "calendar days".
enum Freq { daily, weekly, biweekly, monthly }

DateTime day(DateTime d) => DateTime.utc(d.year, d.month, d.day);
String key(DateTime d) => d.toIso8601String().substring(0, 10);

int? parseMoney(String s) {
  final m = RegExp(r'^(\d{1,9})(?:\.(\d{1,2}))?$').firstMatch(s.replaceAll(',', '').trim());
  if (m == null) return null;
  return int.parse(m[1]!) * 100 + int.parse((m[2] ?? '').padRight(2, '0'));
}

String money(String c, int v) {
  final a = v.abs();
  final whole = '${a ~/ 100}'.replaceAllMapped(RegExp(r'\B(?=(\d{3})+$)'), (_) => ',');
  return '${v < 0 ? '-' : ''}$c$whole.${'${a % 100}'.padLeft(2, '0')}';
}

/// Infinite due dates on/after [from]. [anchorDay]: weekday 1-7 or month day 1-31.
Iterable<DateTime> dues(Freq f, int anchorDay, DateTime from) sync* {
  if (f == Freq.monthly) {
    for (var i = 0;; i++) {
      final last = DateTime.utc(from.year, from.month + i + 1, 0);
      final d = DateTime.utc(last.year, last.month, anchorDay > last.day ? last.day : anchorDay);
      if (!d.isBefore(from)) yield d;
    }
  }
  if (f == Freq.biweekly) {
    // "Twice a month": anchorDay = first * 100 + second (e.g. 1530). Older values fall back to 15 and 30.
    final a = anchorDay >= 100 ? anchorDay ~/ 100 : 15, b = anchorDay >= 100 ? anchorDay % 100 : 30;
    for (var i = 0;; i++) {
      final last = DateTime.utc(from.year, from.month + i + 1, 0);
      final x = {for (final n in [a, b]) DateTime.utc(last.year, last.month, n > last.day ? last.day : n)}.toList()..sort((p, q) => p.compareTo(q));
      for (final d in x) {
        if (!d.isBefore(from)) yield d;
      }
    }
  }
  var d = from;
  if (f != Freq.daily) d = d.add(Duration(days: (anchorDay - d.weekday + 7) % 7));
  final step = f == Freq.daily ? 1 : f == Freq.weekly ? 7 : 14;
  for (;; d = d.add(Duration(days: step))) {
    yield d;
  }
}

/// Amount due on cycle [i]: base plus its share of spread arrears (no lost centavos).
int cycleAmount(int i, int base, int extra, int n) =>
    base + (i < n ? extra ~/ n + (i < extra % n ? 1 : 0) : 0);

int cycles(int remaining, int amount) => remaining <= 0 ? 0 : (remaining + amount - 1) ~/ amount;
