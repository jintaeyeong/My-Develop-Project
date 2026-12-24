import 'dart:async';
import 'dart:io';
import 'dart:isolate';
import 'dart:ui';

import 'package:flutter/foundation.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:timezone/timezone.dart' as tz;

import 'model.dart';
import 'repo.dart';

const actionTakeAll = 'take_all', actionSnooze = 'snooze';
const _portName = 'meditory.changed';

/// 알림이 가리키는 날과 시간대.
typedef AlarmTarget = ({String day, Slot slot});

class PlannedAlarm {
  const PlannedAlarm({
    required this.id,
    required this.at,
    required this.title,
    required this.body,
    required this.day,
    required this.slot,
    required this.canSnooze,
  });
  final int id;
  final DateTime at;
  final String title;
  final String? body;
  final String day;
  final Slot slot;
  final bool canSnooze;

  String get payload => '$day|${slot.name}|${at.millisecondsSinceEpoch}|${canSnooze ? 1 : 0}';
}

AlarmTarget? parsePayload(String? s) {
  final parts = s?.split('|') ?? const [];
  if (parts.length < 2) return null;
  final slot = Slot.values.asNameMap()[parts[1]];
  return slot == null ? null : (day: parts[0], slot: slot);
}

int _alarmId(String day, Slot slot, {bool snoozed = false}) {
  final d = dayDate(day);
  final n = DateTime.utc(d.year, d.month, d.day).millisecondsSinceEpoch ~/ Duration.millisecondsPerDay;
  return n * 10 + slot.index + (snoozed ? 5 : 0);
}

/// 앞으로 [days]일 동안 울릴 알림. 이미 챙긴 시간대는 빠진다.
///
/// "매일 반복" 알림은 오늘 것만 건너뛸 수가 없어서 날마다 하나씩 잡아 둔다.
List<PlannedAlarm> planAlarms(AppData data, DateTime now, {required int days}) {
  if (!data.alarm) return const [];
  PlannedAlarm? make(String day, Slot slot, DateTime at, {required bool snoozed}) {
    final pending = data.pendingDoses(day, slot);
    if (pending.isEmpty || !at.isAfter(now)) return null;
    return PlannedAlarm(
      id: _alarmId(day, slot, snoozed: snoozed),
      at: at,
      title: data.hideNames ? '약 드실 시간이에요' : '${slot.label} 약 드실 시간이에요',
      body: data.hideNames ? null : pending.map((d) => d.med.name).join(', '),
      day: day,
      slot: slot,
      canSnooze: (data.snoozes[(day, slot)]?.count ?? 0) < Snooze.maxCount,
    );
  }

  final today = dayKey(now);
  return [
    for (var i = 0; i < days; i++)
      for (final slot in Slot.timedSlots)
        ?make(addDays(today, i), slot, data.times[slot]!.startOn(addDays(today, i)), snoozed: false),
    for (final e in data.snoozes.entries) ?make(e.key.$1, e.key.$2, e.value.until, snoozed: true),
  ];
}

/// 화면이 쓰는 알림 기능. 테스트에서는 가짜로 바꾼다.
abstract class Alarms {
  Future<void> sync(AppData data);
  Future<bool> requestPermission();
  Future<bool> allowed();
  Future<void> openSettings();
}

class LocalAlarms implements Alarms {
  final _plugin = FlutterLocalNotificationsPlugin();

  /// iOS는 앱 하나가 알림을 64개까지만 잡아 둘 수 있다(하루 3개).
  static int get _days => Platform.isIOS ? 20 : 30;

  static const _takeTitle = '모두 먹었어요', _snoozeTitle = '30분 뒤에';

  Future<void> init({void Function(AlarmTarget)? onTap}) {
    _rescheduleAll = onTap != null;
    return _plugin.initialize(
      settings: InitializationSettings(
        android: const AndroidInitializationSettings('ic_stat_acorn'),
        iOS: DarwinInitializationSettings(
          requestAlertPermission: false,
          requestBadgePermission: false,
          requestSoundPermission: false,
          notificationCategories: [
            for (final snooze in [true, false])
              DarwinNotificationCategory(
                snooze ? 'dose' : 'dose_last',
                actions: [
                  DarwinNotificationAction.plain(actionTakeAll, _takeTitle),
                  if (snooze) DarwinNotificationAction.plain(actionSnooze, _snoozeTitle),
                ],
              ),
          ],
        ),
      ),
      onDidReceiveNotificationResponse: onTap == null
          ? null
          : (r) {
              final t = parsePayload(r.payload);
              if (t != null) onTap(t);
            },
      onDidReceiveBackgroundNotificationResponse: onTap == null ? null : onAlarmAction,
    );
  }

  /// 앱이 꺼져 있을 때 알림을 눌러서 켰다면 그 알림.
  Future<AlarmTarget?> launchTarget() async {
    final d = await _plugin.getNotificationAppLaunchDetails();
    return d?.didNotificationLaunchApp ?? false ? parsePayload(d!.notificationResponse?.payload) : null;
  }

  AndroidFlutterLocalNotificationsPlugin? get _android => _plugin.resolvePlatformSpecificImplementation();
  IOSFlutterLocalNotificationsPlugin? get _ios => _plugin.resolvePlatformSpecificImplementation();

  @override
  Future<bool> requestPermission() async =>
      await _android?.requestNotificationsPermission() ??
      await _ios?.requestPermissions(alert: true, sound: true) ??
      false;

  @override
  Future<bool> allowed() async =>
      await _android?.areNotificationsEnabled() ?? (await _ios?.checkPermissions())?.isEnabled ?? false;

  @override
  Future<void> openSettings() => _plugin.openAppNotificationSettings();

  /// 앱을 켜고 처음 맞출 때는 모두 다시 잡는다. 앱을 강제 종료하면 안드로이드가 알람을 지우는데
  /// 플러그인의 예약 목록에는 그대로 남아 있어서, 목록만 믿으면 알림이 영영 안 온다.
  bool _rescheduleAll = false;

  AppData? _next;
  Future<void>? _running;

  /// 잡아 둔 알림을 [data]에 맞춘다. 달라진 것만 고치고, 겹쳐 부르면 마지막 것만 남긴다.
  @override
  Future<void> sync(AppData data) {
    _next = data;
    return _running ??= () async {
      try {
        while (_next != null) {
          final d = _next!;
          _next = null;
          await _sync(d);
        }
      } finally {
        _running = null;
      }
    }();
  }

  Future<void> _sync(AppData data) async {
    final plan = {for (final a in planAlarms(data, DateTime.now(), days: _days)) a.id: a};
    final kept = <int>{};
    for (final p in await _plugin.pendingNotificationRequests()) {
      final a = plan[p.id];
      if (a == null) {
        await _plugin.cancel(id: p.id);
      } else if (!_rescheduleAll && a.payload == p.payload && a.title == p.title && (a.body ?? '') == (p.body ?? '')) {
        kept.add(p.id);
      }
    }
    // 이미 떠 있는 알림도 그 시간대를 다 챙겼으면 치운다.
    for (final n in await _plugin.getActiveNotifications()) {
      final t = parsePayload(n.payload);
      if (n.id != null && t != null && data.pendingDoses(t.day, t.slot).isEmpty) await _plugin.cancel(id: n.id!);
    }
    for (final a in plan.values) {
      if (kept.contains(a.id) || !a.at.isAfter(DateTime.now())) continue;
      await _plugin.zonedSchedule(
        id: a.id,
        title: a.title,
        body: a.body,
        payload: a.payload,
        scheduledDate: tz.TZDateTime.fromMillisecondsSinceEpoch(tz.UTC, a.at.millisecondsSinceEpoch),
        notificationDetails: _details(a),
        // 시간대가 몇 시간짜리라 정확한 알람 권한 없이 쓴다. 대신 안드로이드가 최대 1시간까지 늦출 수 있다.
        androidScheduleMode: AndroidScheduleMode.inexactAllowWhileIdle,
      );
    }
    _rescheduleAll = false;
  }

  NotificationDetails _details(PlannedAlarm a) => NotificationDetails(
    android: AndroidNotificationDetails(
      'dose_time',
      '약 먹을 시간',
      channelDescription: '아침·점심·저녁 시간대가 시작될 때 알려 드려요',
      importance: Importance.high,
      priority: Priority.high,
      category: AndroidNotificationCategory.reminder,
      color: const Color(0xFF7A4B2C),
      styleInformation: a.body == null ? null : BigTextStyleInformation(a.body!),
      actions: [
        const AndroidNotificationAction(actionTakeAll, _takeTitle),
        if (a.canSnooze) const AndroidNotificationAction(actionSnooze, _snoozeTitle),
      ],
    ),
    iOS: DarwinNotificationDetails(categoryIdentifier: a.canSnooze ? 'dose' : 'dose_last'),
  );
}

/// 알림 버튼이 뒤에서 저장한 것을 열려 있는 앱에 알려 준다.
void listenForChanges(void Function() onChanged) {
  final port = ReceivePort()..listen((_) => onChanged());
  IsolateNameServer.removePortNameMapping(_portName);
  IsolateNameServer.registerPortWithName(port.sendPort, _portName);
}

/// 알림 버튼이 하는 일.
Future<void> applyAlarmAction(Repo repo, String? action, AlarmTarget t, DateTime now) async {
  switch (action) {
    case actionTakeAll:
      final data = await repo.load();
      await repo.takeAll(t.day, data.pendingDoses(t.day, t.slot), logTime(data, t.day, t.slot, now));
    case actionSnooze:
      await repo.snooze(t.day, t.slot, now);
  }
}

/// 오늘이면 지금 시각, 지난 날이면 그 시간대의 시작 시각으로 남긴다.
String logTime(AppData data, String day, Slot slot, DateTime now) =>
    day == dayKey(now) ? clockText(now) : data.times[slot]?.start ?? '15:00';

/// 앱을 열지 않고 알림 버튼을 눌렀을 때. 앱과 다른 isolate에서 돈다.
@pragma('vm:entry-point')
Future<void> onAlarmAction(NotificationResponse r) async {
  DartPluginRegistrant.ensureInitialized();
  final t = parsePayload(r.payload);
  if (t == null) return;
  final repo = await Repo.open(background: true);
  try {
    await applyAlarmAction(repo, r.actionId, t, DateTime.now());
    final alarms = LocalAlarms();
    await alarms.init();
    await alarms.sync(await repo.load());
  } catch (e) {
    debugPrint('알림 버튼 처리 실패: $e');
  } finally {
    await repo.close();
    IsolateNameServer.lookupPortByName(_portName)?.send(null);
  }
}
