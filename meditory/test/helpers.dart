import 'package:meditory/alarms.dart';
import 'package:meditory/model.dart';
import 'package:meditory/repo.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

const today = '2026-12-22'; // 화요일
DateTime at(String day, String time) => DateTime.parse('$day $time:00');

Future<Repo> memoryRepo() =>
    Repo.open(path: inMemoryDatabasePath, factory: databaseFactoryFfiNoIsolate, background: true);

Med med(int id, List<Slot> slots, {String from = '2026-12-01', String? ended, int stock = 30, int dose = 1}) => Med(
  id: id,
  name: '약$id',
  dose: dose,
  unit: '정',
  meal: '식후',
  stock: stock,
  schedules: [Schedule(from, slots)],
  endedOn: ended,
);

const tookIt = DoseLog(taken: true, time: '09:12', dose: 1, unit: '정', used: 1);
const skippedIt = DoseLog(taken: false, time: '09:12', dose: 1, unit: '정');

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
