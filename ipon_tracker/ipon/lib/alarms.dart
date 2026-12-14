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
  static Future<void> sync(List<Goal> goals) =>
      _queue = _queue.then((_) => _sync(goals)).catchError((Object e) => print('Alarm sync failed: $e'));

  static Future<void> _sync(List<Goal> goals) async {
    tz.setLocalLocation(tz.getLocation(await FlutterTimezone.getLocalTimezone()));
    await _p.cancelAll();
    final exact = await _android?.canScheduleExactNotifications() ?? false;
    final now = tz.TZDateTime.now(tz.local);
    for (final g in goals) {
      if (g.balance >= g.i('target')) continue;
      final loud = g.i('loud') == 1;
      final details = NotificationDetails(
        android: AndroidNotificationDetails(
          loud ? 'ipon_alarm' : 'ipon_reminder', loud ? 'Ipon alarm' : 'Ipon reminder',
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
  }
}
