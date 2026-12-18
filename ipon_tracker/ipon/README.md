# Ipon Tracker

## Run
1. `flutter create --platforms=android,ios .` (keeps the files here; delete the generated `test/widget_test.dart`)
2. `flutter pub get && flutter analyze && flutter test && flutter run`

## Android setup
`android/app/src/main/AndroidManifest.xml`, above `<application>`:
```xml
<uses-permission android:name="android.permission.POST_NOTIFICATIONS"/>
<uses-permission android:name="android.permission.SCHEDULE_EXACT_ALARM"/>
<uses-permission android:name="android.permission.USE_FULL_SCREEN_INTENT"/>
<uses-permission android:name="android.permission.RECEIVE_BOOT_COMPLETED"/>
<uses-permission android:name="android.permission.VIBRATE"/>
```
Inside `<application>`:
```xml
<receiver android:exported="false" android:name="com.dexterous.flutterlocalnotifications.ScheduledNotificationReceiver"/>
<receiver android:exported="false" android:name="com.dexterous.flutterlocalnotifications.ScheduledNotificationBootReceiver">
  <intent-filter>
    <action android:name="android.intent.action.BOOT_COMPLETED"/>
    <action android:name="android.intent.action.MY_PACKAGE_REPLACED"/>
  </intent-filter>
</receiver>
```
On `<activity>`: `android:showWhenLocked="true" android:turnScreenOn="true"`.
In `android/app/build.gradle(.kts)`, enable core library desugaring as described in the flutter_local_notifications README.

iOS: add the Time Sensitive Notifications capability.

## Structure
lib/main.dart (dashboard), screens.dart (goal, alarm, history), data.dart (SQLite, rules), alarms.dart, logic.dart (money, dates); test/logic_test.dart

## Schema
See `Store.db` in data.dart: `goal` (one row) and `tx` (deposit, deduct, delay). Balance is always calculated from `tx`, never stored.

## Edge cases: handled in code, NOT yet run
| Case | Handling | Test |
|---|---|---|
| Rounding | integer centavos | unit |
| Days 29-31, leap year | clamp to month end | unit |
| Spread remainder | distributed per centavo | unit |
| Zero/negative input, over-deduction | rejected | manual |
| App killed mid-write | SQLite transaction | manual |
| Rapid taps | busy flag, serialized alarm sync | manual |
| Reboot, Doze | boot receiver, alarmClock mode | real device |
| Permission denied | banner, inexact fallback | real device |

## Limits
- iOS cannot ring continuously or force a persistent notification.
- 30 alarms are queued ahead; opening the app refills them.
- After a timezone change, alarms realign when the app is next opened.
- Some Android phones need battery optimization turned off for this app. Android 14+ may let users swipe away ongoing notifications.
- Pinned to the flutter_local_notifications 19.x API; newer majors need code changes.
