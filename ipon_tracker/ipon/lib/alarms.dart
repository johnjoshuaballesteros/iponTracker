import 'dart:typed_data';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:flutter_timezone/flutter_timezone.dart';
import 'package:timezone/data/latest_all.dart' as tzdata;
import 'package:timezone/timezone.dart' as tz;
import 'data.dart';
import 'logic.dart';
import 'ui.dart';

class Alarms {
  static final _p = FlutterLocalNotificationsPlugin();
  static Future<void> _queue = Future.value();
  static AndroidFlutterLocalNotificationsPlugin? get _android =>
      _p.resolvePlatformSpecificImplementation<AndroidFlutterLocalNotificationsPlugin>();

  static Future<void> init() async {
    tzdata.initializeTimeZones();
    await _p.initialize(const InitializationSettings(
        android: AndroidInitializationSettings('@mipmap/ic_launcher'),
        iOS: DarwinInitializationSettings()));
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

  /// Serialized, so rapid taps cannot create duplicate alarms.
  static Future<void> sync(State s) =>
      _queue = _queue.then((_) => _sync(s)).catchError((Object e) => print('Alarm sync failed: $e'));

  static Future<void> _sync(State s) async {
    tz.setLocalLocation(tz.getLocation(await FlutterTimezone.getLocalTimezone()));
    await _p.cancelAll();
    if (s.balance >= s.i('target')) return;
    final loud = s.i('loud') == 1;
    final details = NotificationDetails(
      android: AndroidNotificationDetails(
        loud ? 'ipon_alarm' : 'ipon_reminder', loud ? 'Ipon alarm' : 'Ipon reminder',
        importance: Importance.max, priority: Priority.max,
        ongoing: true, autoCancel: false, fullScreenIntent: loud,
        category: loud ? AndroidNotificationCategory.alarm : AndroidNotificationCategory.reminder,
        audioAttributesUsage: loud ? AudioAttributesUsage.alarm : AudioAttributesUsage.notification,
        additionalFlags: loud ? Int32List.fromList([4]) : null, // repeat sound
      ),
      iOS: const DarwinNotificationDetails(interruptionLevel: InterruptionLevel.timeSensitive),
    );
    final exact = await _android?.canScheduleExactNotifications() ?? false;
    final now = tz.TZDateTime.now(tz.local);
    final snooze = s.i('snooze_until');
    final snoozed = snooze > now.millisecondsSinceEpoch;
    tz.TZDateTime at(DateTime d) =>
        tz.TZDateTime(tz.local, d.year, d.month, d.day, s.i('minute') ~/ 60, s.i('minute') % 60);
    Future<void> add(int id, tz.TZDateTime when, String body) => _p.zonedSchedule(
        id, '${tr('Time to save', 'Oras nang mag-ipon')}: ${s.g['name']}', body, when, details,
        androidScheduleMode: exact ? AndroidScheduleMode.alarmClock : AndroidScheduleMode.inexactAllowWhileIdle);

    final next = s.unpaid.take(30).toList();
    final dueNow = s.overdue > 0 || (next.isNotEmpty && !at(next.first.$1).isAfter(now));
    if (snoozed) {
      await add(999, tz.TZDateTime.fromMillisecondsSinceEpoch(tz.local, snooze), tr('Snooze is over. Log your deposit.', 'Tapos na ang snooze. Itala ang hulog.'));
    } else if (dueNow) {
      await _p.show(998, '${tr('Deposit waiting', 'May hulog na naghihintay')}: ${s.g['name']}', tr('Open the app to log or snooze.', 'Buksan ang app para magtala o mag-snooze.'), details);
    }
    var id = 0;
    for (final p in next) {
      if (at(p.$1).isAfter(now)) await add(id++, at(p.$1), '${tr('Deposit today', 'Ihulog ngayon')}: ${money(s.cur, p.$2)}');
    }
  }
}
