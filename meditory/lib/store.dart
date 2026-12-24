import 'dart:async';

import 'package:flutter/widgets.dart';

import 'alarms.dart';
import 'lock.dart';
import 'model.dart';
import 'repo.dart';

typedef Undo = Future<void> Function();

enum LockChange { done, cancelled, noDeviceLock }

/// 화면이 보는 상태. 바꿀 때마다 저장하고, 다시 읽고, 알림을 맞춘다.
class Store extends ChangeNotifier {
  Store(this._repo, this.alarms, AppData data, {DateTime Function()? clock, this.locker = const NoLock()})
    : now = clock ?? DateTime.now,
      data = data.on(dayKey((clock ?? DateTime.now)()), (clock ?? DateTime.now)());

  static Future<Store> open(
    Repo repo,
    Alarms alarms, {
    DateTime Function()? clock,
    Locker locker = const NoLock(),
  }) async => Store(repo, alarms, await repo.load(), clock: clock, locker: locker);

  final Repo _repo;
  final Alarms alarms;
  final Locker locker;
  final DateTime Function() now;
  AppData data;
  bool notificationsAllowed = true;

  /// 제시간에 울릴 수 있는지. 꺼져 있어도 알림은 오지만 폰이 늦출 수 있다.
  bool exactAllowed = true;

  String get today => dayKey(now());

  Future<void> refresh() async {
    data = (await _repo.load()).on(today, now());
    notifyListeners();
    unawaited(_syncAlarms());
  }

  /// 시간이 흘러 날이 바뀌었거나 어느 때의 시간대가 끝났으면 다시 계산한다(언제까지 먹을 수 있는지가 달라진다).
  void tick() {
    final at = now(), was = data.now;
    if (was != null && dayKey(at) == dayKey(was) && data.passedAt(at).length == data.passedAt(was).length) return;
    unawaited(refresh());
  }

  Future<void> _syncAlarms() async {
    try {
      await alarms.sync(data);
      await _checkPermissions();
    } catch (e) {
      debugPrint('알림 맞추기 실패: $e');
    }
  }

  Future<void> _checkPermissions() async {
    final ok = await alarms.allowed(), exact = await alarms.exactAllowed();
    if (ok == notificationsAllowed && exact == exactAllowed) return;
    notificationsAllowed = ok;
    exactAllowed = exact;
    notifyListeners();
  }

  Future<Undo> _log(String day, Dose d, DoseLog? next) async {
    final prev = await _repo.setLog(day, d.med.id, d.slot, next);
    await refresh();
    return () async {
      await _repo.setLog(day, d.med.id, d.slot, prev);
      await refresh();
    };
  }

  DoseLog _entry(String day, Dose d, {required bool taken, String? time}) =>
      DoseLog(taken: taken, time: time ?? logTime(data, day, d.slot, now()), dose: d.med.dose, unit: d.med.unit);

  /// [time]을 주면 그 시간에 먹은 것으로 적는다(지난 날을 나중에 체크할 때).
  Future<Undo> take(String day, Dose d, {String? time}) => _log(day, d, _entry(day, d, taken: true, time: time));

  /// 지난 날의 약을 체크할 때 처음 보여 줄 시간: 그 시간대의 시작, 편할 때는 12:00.
  String defaultTakenTime(Slot slot) => data.times[slot]?.start ?? '12:00';

  /// 오늘은 지금보다 늦은 시간에 먹었다고 적을 수 없다. 문제없으면 null.
  String? takenTimeError(String day, String time) =>
      day.compareTo(today) > 0 || (day == today && time.compareTo(clockText(now())) > 0)
      ? '지금보다 늦은 시간은 저장할 수 없어요'
      : null;

  /// 먹은 시간만 고친다. 남은 양, 복용률, 발자국, 도토리는 그대로다.
  Future<Undo> setTakenTime(String day, Dose d, String time) async {
    final old = d.log!.time;
    await _repo.setLogTime(day, d.med.id, d.slot, time);
    await refresh();
    return () async {
      await _repo.setLogTime(day, d.med.id, d.slot, old);
      await refresh();
    };
  }

  /// 비상약을 먹은 시간을 고친다. 날짜는 그대로다.
  Future<Undo> setRescueTime(RescueLog log, String time) async {
    await _repo.setRescueTime(log.id, onDay(log.day, time));
    await refresh();
    return () async {
      await _repo.setRescueTime(log.id, log.at);
      await refresh();
    };
  }

  Future<Undo> skip(String day, Dose d) => _log(day, d, _entry(day, d, taken: false));
  Future<Undo> clear(String day, Dose d) => _log(day, d, null);

  Future<(int, Undo)> takeAll(AlarmTarget t) async {
    final done = await _repo.takeAll(t.day, data.pendingDoses(t.day, t.slot), logTime(data, t.day, t.slot, now()));
    await refresh();
    return (
      done.length,
      () async {
        for (final d in done) {
          await _repo.setLog(t.day, d.med.id, d.slot, null);
        }
        await refresh();
      },
    );
  }

  Future<bool> snooze(AlarmTarget t) async {
    final ok = await _repo.snooze(t.day, t.slot, now());
    await refresh();
    return ok;
  }

  bool canSnooze(AlarmTarget t) => (data.snoozes[(t.day, t.slot)]?.count ?? 0) < Snooze.maxCount;

  /// 저장한 뒤의 이력: 시작하는 날을 [start]로 옮기고(null이면 그대로), 먹는 때나 요일이 바뀌었으면
  /// 오늘부터(아직 시작 전이면 시작하는 날부터) 적용한다.
  List<Schedule> plannedSchedules(Med? old, List<Slot> slots, List<int> days, String? start) {
    if (old == null) return [Schedule(start ?? today, slots, days: days)];
    final moved = start == null || start == old.startDay ? old.schedules : moveStart(old.schedules, start);
    final now = moved.last;
    if (now.slots.join() == slots.join() && now.days.join() == days.join()) return moved;
    final from = today.compareTo(moved.first.from) < 0 ? moved.first.from : today;
    return changeFrom(moved, from, slots, days);
  }

  /// 그렇게 저장하면 새로 생기는, 기록 없는 지난 날의 (날, 시간대). 오늘은 넣지 않는다.
  /// 고칠 때는 전의 시작하는 날보다 앞쪽만 본다.
  List<(String, Slot)> newPastDoses(Med? old, List<Schedule> schedules) {
    if (schedules.isEmpty) return const [];
    final planned = Med(id: old?.id ?? -1, name: '', dose: 1, unit: '', meal: '', stock: 0, schedules: schedules);
    final yesterday = addDays(today, -1);
    final end = old == null || old.startDay.compareTo(today) >= 0 ? yesterday : addDays(old.startDay, -1);
    return [
      for (var day = schedules.first.from; day.compareTo(end) <= 0; day = addDays(day, 1))
        for (final slot in planned.slotsOn(day))
          if (data.logs[day]?[(planned.id, slot)] == null) (day, slot),
    ];
  }

  /// [start]는 먹기 시작하는 날(null이면 새 약은 오늘, 고칠 때는 그대로).
  /// [fillPast]면 새로 생긴 지난 날을 먹은 걸로 채우고, 채운 것만 지우는 되돌리기를 돌려준다.
  Future<Undo?> saveMed(
    Med? old, {
    MedKind kind = MedKind.daily,
    String place = '',
    bool finite = false,
    required String name,
    required int dose,
    required String unit,
    required String meal,
    required int stock,
    required List<Slot> slots,
    List<int> days = everyDay,
    String? start,
    bool fillPast = false,
  }) async {
    // 다 먹은 뒤 쉬었던 기간은 먹을 약이 없던 날로 남긴다.
    final rested = old == null ? null : _restedSchedules(old);
    if (rested != null) old = old!.withSchedules(rested);
    final schedules = plannedSchedules(old, slots, days, start);
    final (id, filled) = await _repo.saveDailyMed(
      id: old?.id,
      kind: kind,
      place: place,
      finite: finite,
      name: name,
      dose: dose,
      unit: unit,
      meal: meal,
      stock: old != null && stock == old.stock ? null : stock,
      schedules: schedules,
      fill: [
        if (fillPast)
          for (final (day, slot) in newPastDoses(old, schedules)) (day, slot, defaultTakenTime(slot)),
      ],
    );
    await refresh();
    if (filled.isEmpty) return null;
    return () async {
      await _repo.removeFilled(id, filled);
      await refresh();
    };
  }

  Future<void> saveRescueMed(
    Med? old, {
    required String name,
    required int dose,
    required String unit,
    required int stock,
    required int gap,
    String place = '',
  }) async {
    await _repo.saveRescueMed(id: old?.id, name: name, dose: dose, unit: unit, stock: stock, gap: gap, place: place);
    await refresh();
  }

  /// 비상약을 지금 먹었다고 적는다.
  /// [at]을 주면 그때 먹은 것으로 적는다.
  Future<Undo> takeRescue(Med m, String? reason, {DateTime? at}) async {
    final log = await _repo.addRescue(m.id, at ?? now(), reason);
    await refresh();
    return () async {
      if (log != null) await _repo.removeRescue(log);
      await refresh();
    };
  }

  Future<Undo> cancelRescue(RescueLog log) async {
    await _repo.removeRescue(log);
    await refresh();
    return () async {
      await _repo.restoreRescue(log);
      await refresh();
    };
  }

  /// 약 채우기: 새로 받은 양을 더한다. 되돌리면 채운 양만 뺀다(그사이 먹은 것은 그대로).
  Future<Undo> refill(Med m, int amount) async {
    // 남은 약까지만 먹는 약을 다 먹은 뒤에 채우면 오늘부터 다시 시작한다. 그 사이는 세지 않는다.
    final rested = _restedSchedules(m);
    final asked = data.doneAsked;
    await _repo.addStock(m.id, amount, schedules: rested);
    if (asked.contains(m.id)) await _repo.setDoneAsked({...asked}..remove(m.id));
    await refresh();
    return () async {
      await _repo.addStock(m.id, -amount, schedules: rested == null ? null : m.schedules);
      await _repo.setDoneAsked(asked);
      await refresh();
    };
  }

  /// 남은 약까지만 먹는 약을 다 먹고 날이 지났으면, 마지막으로 먹은 날부터 어제까지를 먹을 약이 없는
  /// 날로 비워 둔 이력을 돌려준다. 그럴 일이 없으면 null.
  List<Schedule>? _restedSchedules(Med m) {
    if (!m.finite || !m.out || m.rescue || !m.active || m.schedules.isEmpty) return null;
    final from = data.pastUse(m).lastDose?.$1 ?? m.startDay;
    if (from.compareTo(today) >= 0) return null;
    return [
      for (final s in m.schedules)
        if (s.from.compareTo(from) < 0) s,
      Schedule(from, const [], days: m.days),
      Schedule(today, m.slots, days: m.days),
    ];
  }

  /// 다 먹었다는 안내를 한 번 했다고 적어 둔다.
  Future<void> markDoneAsked(int id) async {
    if (data.doneAsked.contains(id)) return;
    await _repo.setDoneAsked({...data.doneAsked, id});
    await refresh();
  }

  /// 그만 먹기: 지난 약으로 옮긴다. 알림은 멈추고 기록은 남는다.
  Future<Undo> stopMed(Med m) async {
    await _repo.endMed(m.id, today);
    await refresh();
    return () async {
      await _repo.endMed(m.id, null);
      await refresh();
    };
  }

  /// 지난 약을 다시 먹을 때의 일정. 그만두었던 기간은 먹을 약이 없는 날로 남겨 놓침으로 세지 않는다.
  List<Schedule> revivedSchedules(Med old, List<Slot> slots, List<int> days) {
    final ended = old.endedOn ?? today;
    return [
      for (final s in old.schedules)
        if (s.from.compareTo(ended) < 0) s,
      if (ended.compareTo(today) < 0) Schedule(ended, const [], days: days),
      Schedule(today, slots, days: days),
    ];
  }

  /// 다시 먹기: 지난 약을 오늘부터 다시 약통에 둔다. 예전 기록은 그대로 이어진다.
  Future<void> reviveMed(
    Med old, {
    required MedKind kind,
    required String name,
    required int dose,
    required String unit,
    required String meal,
    required int stock,
    required List<Slot> slots,
    required List<int> days,
    required int gap,
    String place = '',
    bool finite = false,
  }) async {
    if (old.rescue) {
      await _repo.saveRescueMed(
        id: old.id,
        name: name,
        dose: dose,
        unit: unit,
        stock: stock,
        gap: gap,
        place: place,
        revive: true,
      );
    } else {
      await _repo.saveDailyMed(
        id: old.id,
        kind: kind,
        place: place,
        finite: finite,
        name: name,
        dose: dose,
        unit: unit,
        meal: meal,
        stock: stock,
        schedules: revivedSchedules(old, slots, days),
        revive: true,
      );
    }
    await refresh();
  }

  /// 저장한 약의 종류를 비상약으로, 또는 비상약을 평소 먹는 약·영양제로 바꾼다.
  /// 앞의 약은 오늘부터 지난 약에 남고(기록은 그대로), 같은 내용의 새 약이 그 종류로 생긴다.
  /// 되돌리면 종류, 남은 양, 알림이 모두 바꾸기 전으로 돌아간다.
  Future<Undo> convertMed(
    Med old, {
    required MedKind kind,
    required String name,
    required int dose,
    required String unit,
    required String meal,
    required int stock,
    List<Slot> slots = const [],
    List<int> days = everyDay,
    String? start,
    int gap = 0,
    String place = '',
    bool finite = false,
  }) async {
    final rescue = kind == MedKind.asNeeded;
    // 지난 날부터 시작하게 하면 기록 없는 날이 놓침으로 생기므로, 빨라도 오늘부터다.
    final from = start == null || start.compareTo(today) < 0 ? today : start;
    final newId = await _repo.convertMed(
      oldId: old.id,
      day: today,
      kind: kind,
      name: name,
      dose: dose,
      unit: unit,
      meal: rescue ? '' : meal,
      stock: stock,
      gap: rescue ? gap : 0,
      place: place,
      finite: !rescue && finite,
      schedules: rescue ? const [] : [Schedule(from, slots, days: days)],
    );
    await refresh();
    return () async {
      await _repo.undoConvert(oldId: old.id, oldStock: old.stock, newId: newId);
      await refresh();
    };
  }

  /// 완전히 지우기: 약과 먹은 기록을 모두 지운다. 되돌릴 수 없다.
  Future<void> purgeMed(Med m) async {
    await _repo.purgeMed(m.id);
    await refresh();
  }

  Future<void> setTime(Slot s, TimeRange r) async {
    await _repo.setTime(s, r);
    await refresh();
  }

  Future<void> _flag(String key, bool on) async {
    await _repo.setFlag(key, on);
    await refresh();
  }

  Future<void> setBig(bool on) => _flag('big', on);
  Future<void> setHideNames(bool on) => _flag('hideNames', on);

  /// 앱 잠금을 켜거나 끈다. 켤 때도 끌 때도 폰의 잠금 확인을 한 번 거친다.
  /// 설정에서 앱 잠금을 켜거나 끄려고 폰의 확인 창을 띄운 동안. 그 창 때문에 앱이 뒤로 간 것처럼
  /// 보여도 다시 잠그지 않는다.
  bool confirmingLock = false;

  Future<LockChange> setAppLock(bool on) async {
    if (on && !await locker.available()) return LockChange.noDeviceLock;
    // 끌 때 폰의 화면 잠금이 이미 없으면 확인할 방법이 없으니 그냥 끈다.
    final canAsk = on || await locker.available();
    confirmingLock = true;
    try {
      if (canAsk && !await locker.authenticate(on ? '앱 잠금을 켜려면 확인해 주세요' : '앱 잠금을 끄려면 확인해 주세요')) {
        return LockChange.cancelled;
      }
      await _flag('appLock', on);
    } finally {
      confirmingLock = false;
    }
    return LockChange.done;
  }

  /// 폰의 화면 잠금이 없어졌을 때 확인 없이 끈다. 기록은 그대로 둔다.
  Future<void> dropAppLock() => _flag('appLock', false);
  Future<void> finishOnboarding() => _flag('onboarded', true);

  Future<void> setAlarm(bool on) async {
    await _flag('alarm', on);
    if (on) await askNotifications();
  }

  Future<void> askNotifications() => _askPhone(alarms.requestPermission);

  /// 폰이 더는 묻지 않으면(이미 거절함) 폰 설정을 연다.
  Future<void> enableNotifications() async {
    await askNotifications();
    if (!notificationsAllowed) await alarms.openSettings();
  }

  /// 첫 약을 담은 뒤 딱 한 번 제시간에 울리게 할지 묻는다. 알림을 껐거나 폰에서 거절했으면 묻지 않는다.
  /// 거절하면 설정 화면에만 남는다.
  bool get shouldOfferExact => data.alarm && notificationsAllowed && !exactAllowed && !data.askedExact;

  Future<void> answerExactOffer({required bool accept}) async {
    await _repo.setFlag('askedExact', true);
    accept ? await openExactSettings() : await refresh();
  }

  Future<void> openExactSettings() => _askPhone(alarms.requestExact);

  /// 폰에 권한을 묻고, 답을 확인한 뒤 알림을 다시 맞춘다.
  Future<void> _askPhone(Future<void> Function() ask) async {
    try {
      await ask();
      await _checkPermissions();
    } catch (e) {
      debugPrint('알림 권한 요청 실패: $e');
    }
    await refresh();
  }

  Future<void> reset() async {
    await _repo.reset();
    await refresh();
  }
}

class StoreScope extends InheritedNotifier<Store> {
  const StoreScope({super.key, required Store store, required super.child}) : super(notifier: store);

  static Store of(BuildContext context) => context.dependOnInheritedWidgetOfExactType<StoreScope>()!.notifier!;
}
