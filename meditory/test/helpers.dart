import 'package:meditory/alarms.dart';
import 'package:meditory/lock.dart';
import 'package:meditory/model.dart';
import 'package:meditory/repo.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

const today = '2026-12-22'; // 화요일
DateTime at(String day, String time) => DateTime.parse('$day $time:00');

Future<Repo> memoryRepo() =>
    Repo.open(path: inMemoryDatabasePath, factory: databaseFactoryFfiNoIsolate, background: true);

/// [stock]과 [dose]는 정 단위로 적는다(저장은 10배 한 정수).
Med med(
  int id,
  List<Slot> slots, {
  String from = '2026-12-01',
  String? ended,
  num stock = 30,
  num dose = 1,
  List<int> days = everyDay,
  MedKind kind = MedKind.daily,
}) => Med(
  id: id,
  kind: kind,
  name: '약$id',
  dose: (dose * 10).round(),
  unit: '정',
  meal: '식후',
  stock: (stock * 10).round(),
  schedules: [Schedule(from, slots, days: days)],
  endedOn: ended,
);

const mwf = [DateTime.monday, DateTime.wednesday, DateTime.friday];

const tookIt = DoseLog(taken: true, time: '09:12', dose: 10, unit: '정', used: 10);
const skippedIt = DoseLog(taken: false, time: '09:12', dose: 10, unit: '정');

/// 하루 7번: 약 7개를 아침에 하나씩.
AppData sevenADay(Map<String, int> takenByDay, {int skipped = 0}) => AppData(
  meds: [
    for (var i = 1; i <= 7; i++) med(i, [Slot.morning]),
  ],
  logs: {
    for (final e in takenByDay.entries)
      e.key: {
        for (var i = 1; i <= e.value; i++) (i, Slot.morning): tookIt,
        for (var i = e.value + 1; i <= e.value + skipped; i++) (i, Slot.morning): skippedIt,
      },
  },
);

class FakeAlarms implements Alarms {
  final synced = <AppData>[];
  int asked = 0;
  bool ok = true, exact = true;
  int exactAsked = 0;

  @override
  Future<bool> allowed() async => ok;
  @override
  Future<void> openSettings() async {}
  @override
  Future<bool> requestPermission() async {
    asked++;
    return ok = true;
  }

  @override
  Future<bool> exactAllowed() async => exact;
  void Function()? onRequestExact;

  @override
  @override
  Future<void> requestExact() async {
    exactAsked++;
    onRequestExact?.call();
  }

  @override
  Future<void> sync(AppData data) async => synced.add(data);
}

/// 폰의 잠금을 흉내 낸다.
class FakeLock implements Locker {
  /// 폰에 화면 잠금이 있는지, 확인 창에서 통과하는지.
  bool hasDeviceLock = true, pass = true;
  int asked = 0;
  final reasons = <String>[];
  bool? private;

  /// 폰을 켠 뒤 흐른 시간.
  /// 확인 창이 떠 있는 동안 일어나는 일(앱이 잠깐 뒤로 간 것처럼 보이는 것)을 흉내 낸다.
  Future<void> Function()? whileAsking;

  @override
  Future<bool> available() async => hasDeviceLock;

  @override
  Future<bool> authenticate(String reason) async {
    asked++;
    reasons.add(reason);
    await whileAsking?.call();
    return pass;
  }

  @override
  Future<void> setPrivate(bool on) async => private = on;
}
