import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:meditory/alarms.dart';
import 'package:meditory/model.dart';
import 'package:meditory/repo.dart';
import 'package:meditory/store.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'helpers.dart';

void main() {
  setUpAll(sqfliteFfiInit);

  Future<Store> storeWith(Repo repo, {int stock = 10, int dose = 1, List<Slot> slots = const [Slot.morning]}) async {
    final s = await Store.open(repo, FakeAlarms(), clock: () => at(today, '09:12'));
    await s.saveMed(null, name: '혈압약', dose: dose, unit: '정', meal: '식후', stock: stock, slots: slots);
    return s;
  }

  test('먹은 기록 지우기와 되돌리기: 기록, 시간, 남은 양이 모두 돌아온다', () async {
    final s = await storeWith(await memoryRepo());
    Dose dose() => s.data.doses(today).single;
    int stock() => s.data.meds.single.stock;

    await s.take(today, dose());
    expect((dose().taken, dose().log!.time, stock()), (true, '09:12', 9));
    expect(s.data.allTaken(today), isTrue);

    final undo = await s.clear(today, dose());
    expect((dose().pending, stock(), s.data.allTaken(today)), (true, 10, false));

    await undo();
    expect((dose().taken, dose().log!.time, stock()), (true, '09:12', 9));
  });

  test('남은 양은 0 아래로 안 가고, 지우면 뺀 만큼만 돌아온다', () async {
    final s = await storeWith(await memoryRepo(), stock: 1, dose: 2);
    await s.take(today, s.data.doses(today).single);
    expect(s.data.meds.single.stock, 0);
    await s.clear(today, s.data.doses(today).single);
    expect(s.data.meds.single.stock, 1);
  });

  test('건너뛰기는 남은 양을 줄이지 않는다', () async {
    final s = await storeWith(await memoryRepo());
    final undo = await s.skip(today, s.data.doses(today).single);
    expect(s.data.doses(today).single.log!.taken, isFalse);
    expect(s.data.meds.single.stock, 10);
    await undo();
    expect(s.data.doses(today).single.pending, isTrue);
  });

  test('저장한 뒤 닫았다가 다시 열어도 그대로', () async {
    final dir = await Directory.systemTemp.createTemp('meditory');
    addTearDown(() => dir.delete(recursive: true));
    final path = '${dir.path}/t.db';
    final repo = await Repo.open(path: path, factory: databaseFactoryFfiNoIsolate);
    final s = await storeWith(repo, slots: [Slot.morning, Slot.evening]);
    await s.take(today, s.data.doses(today).first);
    await s.setBig(true);
    await s.setHideNames(true);
    await s.setAlarm(false);
    await s.setTime(Slot.evening, const TimeRange('19:00', '22:30'));
    await repo.close();

    final d = await (await Repo.open(path: path, factory: databaseFactoryFfiNoIsolate)).load();
    expect(d.activeMeds.single.name, '혈압약');
    expect(d.activeMeds.single.stock, 9);
    expect(d.doses(today).map((x) => (x.slot, x.log?.time)), [(Slot.morning, '09:12'), (Slot.evening, null)]);
    expect((d.big, d.hideNames, d.alarm), (true, true, false));
    expect(d.times[Slot.evening]!.text, '19:00~22:30');
  });

  test('끝이 시작보다 빠른 시간대는 저장하지 않는다', () async {
    final repo = await memoryRepo();
    expect(() => repo.setTime(Slot.lunch, const TimeRange('15:00', '12:00')), throwsArgumentError);
    expect((await repo.load()).times[Slot.lunch]!.text, '12:00~15:00');
  });

  test('먹는 때를 바꿔도 오늘 이미 먹은 기록은 남는다', () async {
    final s = await storeWith(await memoryRepo());
    await s.take(today, s.data.doses(today).single);
    final m = s.data.meds.single;
    await s.saveMed(m, name: m.name, dose: 1, unit: '정', meal: '식후', stock: m.stock, slots: [Slot.evening]);
    expect(s.data.doses(today).map((d) => (d.slot, d.taken)), [(Slot.morning, true), (Slot.evening, false)]);
    expect(s.data.doses('2026-12-23').map((d) => d.slot), [Slot.evening]);
  });

  test('약 삭제와 되돌리기', () async {
    final s = await storeWith(await memoryRepo());
    final undo = await s.deleteMed(s.data.meds.single);
    expect(s.data.activeMeds, isEmpty);
    expect(s.data.doses(today), isEmpty);
    await undo();
    expect(s.data.doses(today), hasLength(1));
  });

  test('알림의 [모두 먹었어요]는 앱 없이 저장하고, 두 번 눌러도 한 번만 센다', () async {
    final repo = await memoryRepo();
    final s = await storeWith(repo);
    const t = (day: today, slot: Slot.morning);
    for (var i = 0; i < 2; i++) {
      await applyAlarmAction(repo, actionTakeAll, t, at(today, '09:20'));
    }
    await s.refresh();
    expect((s.data.doses(today).single.log!.time, s.data.meds.single.stock), ('09:20', 9));
  });

  test('30분 미루기는 두 번까지', () async {
    final repo = await memoryRepo();
    final now = at(today, '09:20');
    expect(await repo.snooze(today, Slot.morning, now), isTrue);
    expect((await repo.load()).snoozes[(today, Slot.morning)]!.until, at(today, '09:50'));
    expect(await repo.snooze(today, Slot.morning, now), isTrue);
    expect(await repo.snooze(today, Slot.morning, now), isFalse);
  });

  test('초기화하면 글씨 크기만 남고 온보딩부터 다시 나온다', () async {
    final repo = await memoryRepo();
    final s = await storeWith(repo);
    await s.setBig(true);
    await s.finishOnboarding();
    await s.setHideNames(true);
    expect(s.data.needsOnboarding, isFalse);
    await s.reset();
    expect(s.data.meds, isEmpty);
    expect(s.data.logs, isEmpty);
    expect((s.data.big, s.data.onboarded, s.data.hideNames), (true, false, false));
    expect(s.data.needsOnboarding, isTrue);
  });

  test('제시간에 알림은 한 번만 권하고, 권한이 바뀌면 알림을 다시 맞춘다', () async {
    final s = await storeWith(await memoryRepo());
    final alarms = s.alarms as FakeAlarms..exact = false;
    await s.refresh();
    await pumpEventQueue();
    expect((s.exactAllowed, s.shouldOfferExact), (false, true));

    await s.answerExactOffer(accept: false);
    await pumpEventQueue();
    expect((s.shouldOfferExact, alarms.exactAsked), (false, 0));

    // 설정 화면에서 켜고 돌아왔다.
    final before = alarms.synced.length;
    alarms.onRequestExact = () => alarms.exact = true;
    await s.openExactSettings();
    await pumpEventQueue();
    expect((alarms.exactAsked, s.exactAllowed), (1, true));
    expect(alarms.synced.length, greaterThan(before));

    await s.reset();
    expect(s.data.askedExact, isTrue);
  });

  test('이미 약이 있는 사람에게는 온보딩이 나오지 않는다', () async {
    final repo = await memoryRepo();
    expect((await repo.load()).needsOnboarding, isTrue);
    final s = await storeWith(repo);
    expect((s.data.onboarded, s.data.needsOnboarding), (false, false));
    // 약을 지워도 다시 나오지 않는다.
    await s.deleteMed(s.data.meds.single);
    expect(s.data.needsOnboarding, isFalse);
  });
}
