import 'dart:async';

import 'package:flutter/widgets.dart';

import 'alarms.dart';
import 'model.dart';
import 'repo.dart';

typedef Undo = Future<void> Function();

/// 화면이 보는 상태. 바꿀 때마다 저장하고, 다시 읽고, 알림을 맞춘다.
class Store extends ChangeNotifier {
  Store(this._repo, this.alarms, this.data, {DateTime Function()? clock}) : now = clock ?? DateTime.now;

  static Future<Store> open(Repo repo, Alarms alarms, {DateTime Function()? clock}) async =>
      Store(repo, alarms, await repo.load(), clock: clock);

  final Repo _repo;
  final Alarms alarms;
  final DateTime Function() now;
  AppData data;
  bool notificationsAllowed = true;

  /// 제시간에 울릴 수 있는지. 꺼져 있어도 알림은 오지만 폰이 늦출 수 있다.
  bool exactAllowed = true;

  String get today => dayKey(now());

  Future<void> refresh() async {
    data = await _repo.load();
    notifyListeners();
    unawaited(_syncAlarms());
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

  DoseLog _entry(String day, Dose d, {required bool taken}) =>
      DoseLog(taken: taken, time: logTime(data, day, d.slot, now()), dose: d.med.dose, unit: d.med.unit);

  Future<Undo> take(String day, Dose d) => _log(day, d, _entry(day, d, taken: true));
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

  /// [start]는 새 약을 먹기 시작하는 날(기본은 오늘). 고칠 때는 쓰지 않는다.
  Future<void> saveMed(
    Med? old, {
    required String name,
    required int dose,
    required String unit,
    required String meal,
    required int stock,
    required List<Slot> slots,
    List<int> days = everyDay,
    String? start,
  }) async {
    if (old == null) {
      await _repo.addMed(
        name: name,
        dose: dose,
        unit: unit,
        meal: meal,
        stock: stock,
        slots: slots,
        days: days,
        start: start ?? today,
      );
    } else {
      await _repo.updateMed(
        old,
        name: name,
        dose: dose,
        unit: unit,
        meal: meal,
        stock: stock == old.stock ? null : stock,
        slots: slots,
        days: days,
        today: today,
      );
    }
    await refresh();
  }

  Future<void> saveRescueMed(
    Med? old, {
    required String name,
    required int dose,
    required String unit,
    required int stock,
    required int gap,
  }) async {
    await _repo.saveRescueMed(id: old?.id, name: name, dose: dose, unit: unit, stock: stock, gap: gap);
    await refresh();
  }

  /// 비상약을 지금 먹었다고 적는다.
  Future<Undo> takeRescue(Med m, String? reason) async {
    final log = await _repo.addRescue(m.id, now(), reason);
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

  Future<Undo> deleteMed(Med m) async {
    await _repo.endMed(m.id, today);
    await refresh();
    return () async {
      await _repo.endMed(m.id, null);
      await refresh();
    };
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
