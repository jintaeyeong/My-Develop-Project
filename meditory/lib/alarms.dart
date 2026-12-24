import 'dart:async';
import 'dart:isolate';
import 'dart:ui';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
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
    this.weekly = false,
  });
  final int id;

  /// 울릴 시각. [weekly]면 처음 울릴 시각이고 그 뒤로 7일마다 울린다.
  final DateTime at;
  final String title;
  final String? body;
  final String day;
  final Slot slot;
  final bool canSnooze, weekly;

  String get payload => '${weekly ? _weekly : day}|${slot.name}|${at.millisecondsSinceEpoch}|${canSnooze ? 1 : 0}';
}

const _weekly = 'weekly';

/// 알림이 어느 날 어느 시간대 것인지. 매주 울리는 알림은 [now]에서 가장 가까운 지난 차례로 본다.
AlarmTarget? parsePayload(String? s, DateTime now) {
  final parts = s?.split('|') ?? const [];
  if (parts.length < 3) return null;
  final slot = Slot.values.asNameMap()[parts[1]];
  if (slot == null) return null;
  if (parts[0] != _weekly) return (day: parts[0], slot: slot);
  final first = DateTime.fromMillisecondsSinceEpoch(int.tryParse(parts[2]) ?? 0);
  var day = dayKey(first);
  DateTime nextTurn() {
    final d = dayDate(addDays(day, 7));
    return DateTime(d.year, d.month, d.day, first.hour, first.minute);
  }

  while (!nextTurn().isAfter(now)) {
    day = addDays(day, 7);
  }
  return (day: day, slot: slot);
}

int _alarmId(String day, Slot slot, {bool snoozed = false}) {
  final d = dayDate(day);
  final n = DateTime.utc(d.year, d.month, d.day).millisecondsSinceEpoch ~/ Duration.millisecondsPerDay;
  return n * 10 + slot.index + (snoozed ? 5 : 0);
}

/// 미리 챙긴 시간대는 이만큼의 주 동안 한 번짜리 알림으로 잇는다.
const _weeksAhead = 8;

/// 잡아 둘 알림. 이미 챙긴 시간대는 빠진다.
///
/// 요일과 시간대마다 "매주 반복" 알림을 하나씩 둔다. 폰이 알아서 이어 가므로 앱을 오래 안 열어도
/// 끊기지 않는다. 반복 알림은 이번 차례만 건너뛸 수가 없어서, 오늘 미리 챙긴 시간대는 반복을 빼고
/// 한 번짜리 알림으로 바꿔 둔다. 그 시간이 지나고 앱이나 알림 버튼을 쓰면 다시 반복으로 돌아온다.
/// 먹는 요일이 아닌 날은 먹을 약이 없으니 알림도 없다.
List<PlannedAlarm> planAlarms(AppData data, DateTime now) {
  if (!data.alarm) return const [];
  // 남은 약까지만 먹는 약이 언제까지 나오는지는 오늘을 알아야 계산된다.
  data = data.on(dayKey(now), now);
  PlannedAlarm? make(String day, Slot slot, DateTime at, {bool snoozed = false, bool weekly = false}) {
    final pending = data.pendingDoses(day, slot);
    if (pending.isEmpty || !at.isAfter(now)) return null;
    // 약 이름을 숨기면 무엇을 먹는지도 드러내지 않는다.
    final pills = pending.any((d) => !d.med.supplement), extras = pending.any((d) => d.med.supplement);
    final what = pills && extras ? '약과 영양제' : (extras ? '영양제' : '약');
    return PlannedAlarm(
      id: weekly ? 1000 + dayDate(day).weekday * 10 + slot.index : _alarmId(day, slot, snoozed: snoozed),
      at: at,
      title: data.hideNames ? '약 드실 시간이에요' : '${slot.label} $what 드실 시간이에요',
      body: data.hideNames ? null : pending.map((d) => d.med.name).join(', '),
      day: day,
      slot: slot,
      weekly: weekly,
      canSnooze: weekly || (data.snoozes[(day, slot)]?.count ?? 0) < Snooze.maxCount,
    );
  }

  final today = dayKey(now);
  final plan = <PlannedAlarm?>[];
  for (final slot in Slot.timedSlots) {
    final range = data.times[slot]!;
    for (var i = 0; i < 7; i++) {
      var day = addDays(today, i);
      if (!range.startOn(day).isAfter(now)) day = addDays(day, 7);
      final touched = data.logs[day]?.keys.any((k) => k.$2 == slot) ?? false;
      // 아직 시작하지 않은 약이 있는 시간대는 주마다 먹을 약이 달라지니 반복으로 둘 수 없다.
      // 남은 약까지만 먹는 약도 끝나는 날이 있으니 마찬가지다.
      final changing = data.activeMeds.any(
        (m) => (m.finite || m.startDay.compareTo(today) > 0) && m.slots.contains(slot),
      );
      if (!touched && !changing) {
        plan.add(make(day, slot, range.startOn(day), weekly: true));
        continue;
      }
      for (var w = 0; w <= _weeksAhead; w++) {
        final d = addDays(day, w * 7);
        plan.add(make(d, slot, range.startOn(d)));
      }
    }
  }
  for (final e in data.snoozes.entries) {
    plan.add(make(e.key.$1, e.key.$2, e.value.until, snoozed: true));
  }
  return plan.nonNulls.toList();
}

/// 화면이 쓰는 알림 기능. 테스트에서는 가짜로 바꾼다.
abstract class Alarms {
  Future<void> sync(AppData data);
  Future<bool> requestPermission();
  Future<bool> allowed();
  Future<void> openSettings();

  /// 제시간에 울릴 수 있는지(안드로이드 12부터 "알람 및 리마인더" 권한).
  Future<bool> exactAllowed();

  /// 그 권한을 켜는 폰 설정 화면을 연다. 돌아오면 끝난다.
  Future<void> requestExact();
}

class LocalAlarms implements Alarms {
  final _plugin = FlutterLocalNotificationsPlugin();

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
              final t = parsePayload(r.payload, DateTime.now());
              if (t != null) onTap(t);
            },
      onDidReceiveBackgroundNotificationResponse: onTap == null ? null : onAlarmAction,
    );
  }

  /// 앱이 꺼져 있을 때 알림을 눌러서 켰다면 그 알림.
  Future<AlarmTarget?> launchTarget() async {
    final d = await _plugin.getNotificationAppLaunchDetails();
    return d?.didNotificationLaunchApp ?? false ? parsePayload(d!.notificationResponse?.payload, DateTime.now()) : null;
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

  @override
  Future<bool> exactAllowed() async => await _android?.canScheduleExactNotifications() ?? true;

  @override
  Future<void> requestExact() async => await _android?.requestExactAlarmsPermission();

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
    final now = DateTime.now();
    // 권한이 있으면 제시간에, 없으면 폰이 늦출 수 있는 방식으로 잡는다. 방식이 바뀌면 모두 다시 잡는다.
    final exact = await exactAllowed();
    String payload(PlannedAlarm a) => '${a.payload}|${exact ? 'exact' : 'late'}';
    final plan = {for (final a in planAlarms(data, now)) a.id: a};
    final kept = <int>{};
    for (final p in await _plugin.pendingNotificationRequests()) {
      final a = plan[p.id];
      if (a == null) {
        await _plugin.cancel(id: p.id);
      } else if (!_rescheduleAll && payload(a) == p.payload && a.title == p.title && (a.body ?? '') == (p.body ?? '')) {
        kept.add(p.id);
      }
    }
    // 이미 떠 있는 알림도 그 시간대를 다 챙겼으면 치운다.
    for (final n in await _plugin.getActiveNotifications()) {
      final t = parsePayload(n.payload, now);
      if (n.id != null && t != null && data.pendingDoses(t.day, t.slot).isEmpty) await _plugin.cancel(id: n.id!);
    }
    for (final a in plan.values) {
      if (kept.contains(a.id) || !a.at.isAfter(DateTime.now())) continue;
      Future<void> schedule(AndroidScheduleMode mode) => _plugin.zonedSchedule(
        id: a.id,
        title: a.title,
        body: a.body,
        payload: payload(a),
        // 폰의 시간대 이름 없이 순간으로 넘긴다. 반복은 정확히 7일 간격이라, 서머타임이 있는 곳에서는
        // 앱을 다시 열 때까지 한 시간 어긋날 수 있다(한국은 해당 없음).
        scheduledDate: tz.TZDateTime.fromMillisecondsSinceEpoch(tz.UTC, a.at.millisecondsSinceEpoch),
        matchDateTimeComponents: a.weekly ? DateTimeComponents.dayOfWeekAndTime : null,
        notificationDetails: _details(a),
        androidScheduleMode: mode,
      );
      try {
        await schedule(exact ? AndroidScheduleMode.exactAllowWhileIdle : AndroidScheduleMode.inexactAllowWhileIdle);
      } on PlatformException {
        if (!exact) rethrow;
        // 확인한 직후에 권한이 꺼졌다. 늦더라도 울리게 한다.
        await schedule(AndroidScheduleMode.inexactAllowWhileIdle);
      }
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
      final data = (await repo.load()).on(dayKey(now), now);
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
  final t = parsePayload(r.payload, DateTime.now());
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
