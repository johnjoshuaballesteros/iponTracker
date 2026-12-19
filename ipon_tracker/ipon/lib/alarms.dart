import 'dart:typed_data';
import 'dart:ui';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:flutter_timezone/flutter_timezone.dart';
import 'package:timezone/data/latest_all.dart' as tzdata;
import 'package:timezone/timezone.dart' as tz;
import 'data.dart';
import 'logic.dart';
import 'ui.dart';

/// Handles the "Paid" button on a bill notification, even when the app is closed.
@pragma('vm:entry-point')
Future<void> notifAction(NotificationResponse r) async {
  final p = (r.payload ?? '').split(':');
  if (r.actionId != 'paid' || p.length != 3 || p[0] != 'bill') return;
  DartPluginRegistrant.ensureInitialized();
  try {
    await Store.payBill(int.parse(p[1]), p[2]);
  } catch (e) {
    await Alarms.init();
    await Alarms.warn('$e');
  }
  await Alarms.sync(await Store.all());
}

class Alarms {
  static final _p = FlutterLocalNotificationsPlugin();
  static Future<void> _queue = Future.value();
  static AndroidFlutterLocalNotificationsPlugin? get _android =>
      _p.resolvePlatformSpecificImplementation<AndroidFlutterLocalNotificationsPlugin>();

  static Future<void> init() async {
    tzdata.initializeTimeZones();
    await _p.initialize(const InitializationSettings(
        android: AndroidInitializationSettings('ipon_logo'),
        iOS: DarwinInitializationSettings()),
        onDidReceiveNotificationResponse: notifAction, onDidReceiveBackgroundNotificationResponse: notifAction);
  }

  /// Returns false when notifications or exact alarms are blocked.
  static Future<bool> allowed({bool ask = false}) async {
    final a = _android;
    if (a != null) {
      if (ask) {
        await a.requestNotificationsPermission();
        await a.requestExactAlarmsPermission();
        await a.requestFullScreenIntentPermission();
      }
      return (await a.areNotificationsEnabled() ?? false) && (await a.canScheduleExactNotifications() ?? false);
    }
    final i = _p.resolvePlatformSpecificImplementation<IOSFlutterLocalNotificationsPlugin>();
    if (ask) await i?.requestPermissions(alert: true, sound: true, badge: true);
    return (await i?.checkPermissions())?.isEnabled ?? false;
  }

  static Future<void> warn(String m) => _p.show(77, 'Balans', m, const NotificationDetails(android: AndroidNotificationDetails('balans_dues', 'Collections')));

  /// Serialized, so rapid taps cannot create duplicate alarms.
  static Future<void> sync(List<Goal> goals) =>
      _queue = _queue.then((_) => _sync(goals)).catchError((Object e) => print('Alarm sync failed: $e'));

  static Future<void> _sync(List<Goal> goals) async {
    tzdata.initializeTimeZones();
    tz.setLocalLocation(tz.getLocation(await FlutterTimezone.getLocalTimezone()));
    await _p.cancelAll();
    final exact = await _android?.canScheduleExactNotifications() ?? false;
    final now = tz.TZDateTime.now(tz.local);
    for (final g in goals) {
      if (g.balance >= g.i('target')) continue;
      final loud = g.i('loud') == 1;
      final details = NotificationDetails(
        android: AndroidNotificationDetails(
          loud ? 'ipon_alarm' : 'ipon_reminder', loud ? 'Balans alarm' : 'Balans reminder',
          importance: Importance.max, priority: Priority.max,
          ongoing: true, autoCancel: false, fullScreenIntent: loud,
          category: loud ? AndroidNotificationCategory.alarm : AndroidNotificationCategory.reminder,
          audioAttributesUsage: loud ? AudioAttributesUsage.alarm : AudioAttributesUsage.notification,
          additionalFlags: loud ? Int32List.fromList([4]) : null,
        ),
        iOS: const DarwinNotificationDetails(interruptionLevel: InterruptionLevel.timeSensitive),
      );
      final title = '${tr('Time to save', 'Oras nang mag-ipon')}: ${g.name}';
      final body = tr('Open the app to deposit or snooze.', 'Buksan ang app para maghulog o mag-snooze.');
      tz.TZDateTime at(DateTime d) =>
          tz.TZDateTime(tz.local, d.year, d.month, d.day, g.i('minute') ~/ 60, g.i('minute') % 60);
      Future<void> add(int n, tz.TZDateTime when) => _p.zonedSchedule(g.id * 100 + n, title, body, when, details,
          androidScheduleMode: exact ? AndroidScheduleMode.alarmClock : AndroidScheduleMode.inexactAllowWhileIdle);

      final next = g.upcoming.take(8).toList();
      final snooze = g.i('snooze_until');
      if (snooze > now.millisecondsSinceEpoch) {
        await add(99, tz.TZDateTime.fromMillisecondsSinceEpoch(tz.local, snooze));
      } else if (g.late > 0 || !at(next.first).isAfter(now)) {
        await _p.show(g.id * 100 + 98, title, body, details);
      }
      for (final (n, d) in next.indexed) {
        if (at(d).isAfter(now)) await add(n, at(d));
      }
    }
    final mode = exact ? AndroidScheduleMode.alarmClock : AndroidScheduleMode.inexactAllowWhileIdle;
    final bill = NotificationDetails(android: AndroidNotificationDetails('balans_bills', 'Bills', importance: Importance.max, priority: Priority.high,
        actions: [AndroidNotificationAction('paid', tr('Paid', 'Bayad na'), cancelNotification: true)]));
    const plain = NotificationDetails(android: AndroidNotificationDetails('balans_dues', 'Collections', importance: Importance.high, priority: Priority.high));
    final today = day(DateTime.now());
    Future<void> remind(int id, String due, List<int> offsets, String title, String Function(int) body, NotificationDetails d, [String? payload]) async {
      final dd = DateTime.parse('${due}T00:00:00Z');
      if (dd.isBefore(today)) {
        await _p.show(id + 9, title, tr('OVERDUE', 'LAMPAS NA'), d, payload: payload);
      }
      for (final (n, off) in offsets.indexed) {
        final x = dd.subtract(Duration(days: off)), when = tz.TZDateTime(tz.local, x.year, x.month, x.day, 8);
        if (when.isAfter(now)) await _p.zonedSchedule(id + n, title, body(off), when, d, payload: payload, androidScheduleMode: mode);
      }
    }
    String soon(int off) => off == 0 ? tr('Due today', 'Due ngayon') : '${tr('Due in', 'Due sa')} $off ${tr('day(s)', 'araw')}';
    for (final b in await Store.bills()) {
      await remind(100000 + (b['id'] as int) * 10, b['due'] as String, [3, 1, 0], '${b['name']}: ${money('₱', b['amount'] as int)}', soon, bill, 'bill:${b['id']}:${b['due']}');
    }
    final bal = await Store.balances(), top = bal.values.fold<int>(0, (a, b) => a > b ? a : b), soonLimit = key(today.add(const Duration(days: 3)));
    for (final b in await Store.bills()) {
      if ((b['due'] as String).compareTo(soonLimit) <= 0 && (b['amount'] as int) > top) {
        await _p.show(300000 + (b['id'] as int), '${b['name']}: ${tr('not enough funds', 'kulang ang pondo')}',
            '${tr('Needed', 'Kailangan')} ${money('₱', b['amount'] as int)}, ${tr('highest account', 'pinakamataas na account')} ${money('₱', top)}', plain);
      }
    }
    for (final l in await Store.ledger()) {
      final left = (l['amount'] as int) - (l['paid'] as int);
      if (left <= 0 || l['due'] == null) continue;
      await remind(200000 + (l['id'] as int) * 10, l['due'] as String, [1, 0],
          '${l['dir'] == 1 ? tr('Collect from', 'Singilin si') : tr('Pay', 'Bayaran si')} ${l['person']}: ${money('₱', left)}', soon, plain);
    }
  }
}
