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

  /// [stock]과 [dose]는 정 단위로 적는다(저장은 10배 한 정수).
  Future<Store> storeWith(Repo repo, {num stock = 10, num dose = 1, List<Slot> slots = const [Slot.morning]}) async {
    final s = await Store.open(repo, FakeAlarms(), clock: () => at(today, '09:12'));
    await s.saveMed(
      null,
      name: '혈압약',
      dose: (dose * 10).round(),
      unit: '정',
      meal: '식후',
      stock: (stock * 10).round(),
      slots: slots,
    );
    return s;
  }

  test('먹은 기록 지우기와 되돌리기: 기록, 시간, 남은 양이 모두 돌아온다', () async {
    final s = await storeWith(await memoryRepo());
    Dose dose() => s.data.doses(today).single;
    int stock() => s.data.meds.single.stock;

    await s.take(today, dose());
    expect((dose().taken, dose().log!.time, stock()), (true, '09:12', 90));
    expect(s.data.allTaken(today), isTrue);

    final undo = await s.clear(today, dose());
    expect((dose().pending, stock(), s.data.allTaken(today)), (true, 100, false));

    await undo();
    expect((dose().taken, dose().log!.time, stock()), (true, '09:12', 90));
  });

  test('남은 양은 0 아래로 안 가고, 지우면 뺀 만큼만 돌아온다', () async {
    final s = await storeWith(await memoryRepo(), stock: 1, dose: 2);
    await s.take(today, s.data.doses(today).single);
    expect(s.data.meds.single.stock, 0);
    expect(s.data.doses(today).single.log!.used, 10); // 2정을 먹었다고 적었지만 뺀 것은 남아 있던 1정
    await s.clear(today, s.data.doses(today).single);
    expect(s.data.meds.single.stock, 10);
  });

  test('건너뛰기는 남은 양을 줄이지 않는다', () async {
    final s = await storeWith(await memoryRepo());
    final undo = await s.skip(today, s.data.doses(today).single);
    expect(s.data.doses(today).single.log!.taken, isFalse);
    expect(s.data.meds.single.stock, 100);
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
    expect(d.activeMeds.single.stock, 90);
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
    await s.saveMed(m, name: m.name, dose: 10, unit: '정', meal: '식후', stock: m.stock, slots: [Slot.evening]);
    expect(s.data.doses(today).map((d) => (d.slot, d.taken)), [(Slot.morning, true), (Slot.evening, false)]);
    expect(s.data.doses('2026-12-23').map((d) => d.slot), [Slot.evening]);
  });

  test('약 삭제와 되돌리기', () async {
    final s = await storeWith(await memoryRepo());
    final undo = await s.stopMed(s.data.meds.single);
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
    expect((s.data.doses(today).single.log!.time, s.data.meds.single.stock), ('09:20', 90));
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
    await s.stopMed(s.data.meds.single);
    expect(s.data.needsOnboarding, isFalse);
  });

  test('반 알을 여러 번 먹고 지워도 남은 양이 정확히 돌아온다', () async {
    final s = await storeWith(await memoryRepo(), stock: 14.5, dose: 0.5, slots: Slot.timedSlots);
    final undos = <Undo>[];
    for (final d in s.data.doses(today)) {
      undos.add(await s.take(today, d));
    }
    expect(s.data.meds.single.stockText, '13정');
    expect(s.data.doses(today).map((d) => (d.log!.dose, d.log!.used)), everyElement((5, 5)));
    await s.clear(today, s.data.doses(today).first);
    expect(s.data.meds.single.stockText, '13.5정');
    await undos[1](); // 점심 것 되돌리기
    await s.clear(today, s.data.doses(today).last);
    expect(s.data.meds.single.stock, 145);
  });

  test('약의 단위와 양을 나중에 바꿔도 지난 기록은 먹었던 때 그대로다', () async {
    final s = await storeWith(await memoryRepo(), stock: 10, dose: 1.5);
    await s.take(today, s.data.doses(today).single);
    final m = s.data.meds.single;
    await s.saveMed(m, name: m.name, dose: 75, unit: 'mL', meal: m.meal, stock: 1000, slots: m.slots);
    final log = s.data.doses(today).single.log!;
    expect((doseLabel(log.dose, log.unit), s.data.meds.single.doseText), ('1알 반', '7.5mL'));
    // 지우면 그때 뺀 만큼(1.5)만 돌아온다.
    await s.clear(today, s.data.doses(today).single);
    expect(s.data.meds.single.stockText, '101.5mL');
  });

  test('옛 버전(DB 1)으로 만든 파일을 열면 약과 기록이 그대로 남는다', () async {
    final dir = await Directory.systemTemp.createTemp('meditory');
    addTearDown(() => dir.delete(recursive: true));
    final path = '${dir.path}/old.db';
    await File('test/fixtures/meditory_v1.db').copy(path);

    final repo = await Repo.open(path: path, factory: databaseFactoryFfiNoIsolate);
    final s = await Store.open(repo, FakeAlarms(), clock: () => at(today, '10:00'));
    expect(s.data.meds.map((m) => (m.name, m.doseText, m.stockText)), [
      ('혈압약', '1정', '29정'),
      ('유산균', '2포', '1포'),
      ('시럽', '2병', '0병'),
    ]);
    final logs = {for (final d in s.data.doses(today)) (d.med.name, d.slot): d.log};
    expect(logs[('혈압약', Slot.morning)]!.used, 10);
    expect((logs[('혈압약', Slot.evening)]!.taken, logs[('혈압약', Slot.evening)]!.used), (false, 0));
    expect((logs[('시럽', Slot.lunch)]!.dose, logs[('시럽', Slot.lunch)]!.used), (20, 10)); // 1병만 남아 있었다
    expect((s.data.big, s.data.onboarded, s.data.times[Slot.evening]!.text), (true, true, '19:00~22:30'));

    // 옮긴 뒤에도 지우면 그때 뺀 만큼 돌아오고, 반 알로 바꿔 먹을 수 있다.
    await s.clear(today, s.data.doses(today).firstWhere((d) => d.med.name == '시럽'));
    expect(s.data.meds.last.stockText, '1병');
    final m = s.data.meds.first;
    await s.saveMed(m, name: m.name, dose: 5, unit: '정', meal: m.meal, stock: m.stock, slots: m.slots);
    await s.clear(today, s.data.doses(today).firstWhere((d) => d.med.name == '혈압약' && d.slot == Slot.evening));
    await s.take(today, s.data.doses(today).firstWhere((d) => d.med.name == '혈압약' && d.slot == Slot.evening));
    expect(s.data.meds.first.stockText, '28.5정');
    await repo.close();

    // 한 번 옮긴 파일을 다시 열어도 또 곱해지지 않는다.
    final again = await (await Repo.open(path: path, factory: databaseFactoryFfiNoIsolate)).load();
    expect(again.meds.first.stockText, '28.5정');
  });

  test('먹는 요일을 바꾸면 바꾼 날부터 적용되고 지난 기록은 그대로다', () async {
    var now = at('2026-12-14', '09:12'); // 월요일
    final dir = await Directory.systemTemp.createTemp('meditory');
    addTearDown(() => dir.delete(recursive: true));
    final path = '${dir.path}/t.db';
    final repo = await Repo.open(path: path, factory: databaseFactoryFfiNoIsolate);
    final s = await Store.open(repo, FakeAlarms(), clock: () => now);
    await s.saveMed(null, name: '혈압약', dose: 10, unit: '정', meal: '식후', stock: 300, slots: [Slot.morning]);
    await s.take('2026-12-14', s.data.doses('2026-12-14').single);
    now = at('2026-12-15', '09:12'); // 화요일
    await s.take('2026-12-15', s.data.doses('2026-12-15').single);

    now = at('2026-12-16', '09:12'); // 수요일에 월·수·금으로 바꾼다
    final m = s.data.meds.single;
    await s.saveMed(
      m,
      name: m.name,
      dose: m.dose,
      unit: m.unit,
      meal: m.meal,
      stock: m.stock,
      slots: m.slots,
      days: mwf,
    );
    await repo.close();

    final d = await (await Repo.open(path: path, factory: databaseFactoryFfiNoIsolate)).load();
    expect(d.meds.single.perDayText, '월·수·금 · 하루 1번');
    // 화요일(15일)은 바꾸기 전이라 먹을 날로 남아 있고 기록도 그대로다.
    expect(d.doses('2026-12-15').single.taken, isTrue);
    expect(d.mark('2026-12-15', '2026-12-18'), DayMark.full);
    // 바꾼 뒤의 목요일은 쉬는 날, 금요일은 먹는 날.
    expect(d.doses('2026-12-17'), isEmpty);
    expect(d.doses('2026-12-18'), hasLength(1));
    expect(d.mark('2026-12-17', '2026-12-18'), DayMark.none);
  });

  test('먹기 시작하는 날 전에는 먹을 약에 나오지 않는다', () async {
    final s = await Store.open(await memoryRepo(), FakeAlarms(), clock: () => at(today, '09:12'));
    await s.saveMed(
      null,
      name: '감기약',
      dose: 10,
      unit: '정',
      meal: '식후',
      stock: 30,
      slots: [Slot.morning],
      start: '2026-12-25',
    );
    expect(s.data.doses(today), isEmpty);
    expect(s.data.doses('2026-12-25'), hasLength(1));
    expect(s.data.supply(s.data.meds.single, today).text, '12월 27일까지 먹을 수 있어요 (3일분)');
    // 시작 전에 먹는 때를 고쳐도 시작하는 날은 당겨지지 않는다.
    final m = s.data.meds.single;
    await s.saveMed(m, name: m.name, dose: 10, unit: '정', meal: '식후', stock: 30, slots: [Slot.evening]);
    expect(s.data.meds.single.startDay, '2026-12-25');
    expect(s.data.doses(today), isEmpty);
  });

  test('먹고 지우면 언제까지 남는지도 따라 바뀐다', () async {
    final s = await storeWith(await memoryRepo(), stock: 3, slots: [Slot.morning, Slot.evening]);
    String until() => s.data.supply(s.data.meds.single, today).lastDay!;
    expect(until(), '2026-12-23'); // 오늘 2번, 내일 1번
    await s.take(today, s.data.doses(today).first);
    expect(until(), '2026-12-23'); // 2정 남음: 오늘 저녁, 내일 아침
    await s.skip(today, s.data.doses(today).last);
    expect(until(), '2026-12-23'); // 오늘 저녁을 건너뛰면 내일 아침·저녁
    await s.clear(today, s.data.doses(today).first);
    expect(s.data.meds.single.stockText, '3정');
  });

  test('영양제: 평소 먹는 약처럼 담고 먹는다. 약과 서로 바꿔도 기록과 남은 양은 그대로', () async {
    final repo = await memoryRepo();
    final s = await Store.open(repo, FakeAlarms(), clock: () => at(today, '09:12'));
    await s.saveMed(
      null,
      kind: MedKind.supplement,
      name: '비타민D',
      dose: 10,
      unit: '정',
      meal: '식후',
      stock: 300,
      slots: [Slot.morning],
    );
    Med m() => s.data.meds.single;
    expect(
      (m().kind, m().supplement, s.data.supplements.length, s.data.dailyMeds.length),
      (MedKind.supplement, true, 1, 0),
    );
    await s.take(today, s.data.doses(today).single);
    expect((m().stock, s.data.allTaken(today)), (290, true));
    await s.refill(m(), 100);

    // 약으로 바꾼다(이미 비타민을 약으로 담아 둔 사람의 반대 경우도 같다).
    await s.saveMed(
      m(),
      kind: MedKind.daily,
      name: m().name,
      dose: 10,
      unit: '정',
      meal: '식후',
      stock: m().stock,
      slots: m().slots,
    );
    expect((m().kind, m().stock, m().startDay, s.data.doses(today).single.taken), (MedKind.daily, 390, today, true));
    await s.saveMed(
      m(),
      kind: MedKind.supplement,
      name: m().name,
      dose: 10,
      unit: '정',
      meal: '식후',
      stock: m().stock,
      slots: m().slots,
    );
    final again = await Store.open(repo, FakeAlarms(), clock: () => at(today, '09:12'));
    final kept = again.data.meds.single;
    expect((kept.kind, kept.stock, again.data.doses(today).single.log!.time), (MedKind.supplement, 390, '09:12'));
  });

  group('지난 약', () {
    late DateTime now;
    Future<String> tempPath() async {
      final dir = await Directory.systemTemp.createTemp('meditory');
      addTearDown(() => dir.delete(recursive: true));
      return '${dir.path}/past.db';
    }

    test('그만 먹기와 되돌리기: 알림이 멈추고 기록은 남는다. 그날 안 먹은 것은 놓침으로 세지 않는다', () async {
      now = at(today, '08:00');
      final s = await Store.open(await memoryRepo(), FakeAlarms(), clock: () => now);
      await s.saveMed(
        null,
        name: '혈압약',
        dose: 10,
        unit: '정',
        meal: '식후',
        stock: 100,
        slots: [Slot.morning, Slot.evening],
        start: '2026-12-20',
      );
      await s.saveMed(
        null,
        name: '비타민D',
        dose: 10,
        unit: '정',
        meal: '식후',
        stock: 100,
        slots: [Slot.morning],
        kind: MedKind.supplement,
      );
      final m = s.data.meds.first;
      await s.take(today, s.data.doses(today).first); // 혈압약 아침
      expect(planAlarms(s.data, now).any((a) => a.body?.contains('혈압약') ?? false), isTrue);

      final undo = await s.stopMed(m);
      expect(s.data.pastMeds.single.name, '혈압약');
      expect(s.data.activeMeds.single.name, '비타민D');
      // 예약된 알림에서 빠진다.
      expect(planAlarms(s.data, now).any((a) => a.body?.contains('혈압약') ?? false), isFalse);
      expect(planAlarms(s.data, now), isNotEmpty);
      // 오늘: 먹은 아침 기록은 남고, 안 먹은 저녁은 사라진다. 앞날에도 안 나온다.
      expect(s.data.doses(today).map((d) => (d.med.name, d.slot, d.taken)), [
        ('혈압약', Slot.morning, true),
        ('비타민D', Slot.morning, false),
      ]);
      expect(s.data.doses('2026-12-23').map((d) => d.med.name), ['비타민D']);
      // 지난 날 기록에는 예전처럼 보인다.
      expect(s.data.doses('2026-12-21').map((d) => d.med.name), ['혈압약', '혈압약']);
      final use = s.data.pastUse(s.data.pastMeds.single);
      expect((use.count, use.last), (1, at(today, '08:00')));

      await undo();
      expect((s.data.pastMeds.length, s.data.activeMeds.length, s.data.doses(today).length), (0, 2, 3));
    });

    test('다시 먹기: 그만두었던 기간은 놓침으로 세지 않고 예전 기록은 이어진다', () async {
      now = at('2026-12-10', '09:00');
      final repo = await memoryRepo();
      final s = await Store.open(repo, FakeAlarms(), clock: () => now);
      await s.saveMed(
        null,
        name: '혈압약',
        dose: 10,
        unit: '정',
        meal: '식후',
        stock: 100,
        slots: [Slot.morning],
        start: '2026-12-08',
      );
      for (final day in ['2026-12-08', '2026-12-09', '2026-12-10']) {
        await s.take(day, s.data.doses(day).single, time: '09:00');
      }
      now = at('2026-12-12', '09:00');
      await s.refresh();
      await s.stopMed(s.data.meds.single); // 11일은 안 먹었고 12일에 그만뒀다
      now = at(today, '09:00');
      await s.refresh();
      final old = s.data.pastMeds.single;
      expect((old.endedOn, s.data.doses(today).length), ('2026-12-12', 0));

      await s.reviveMed(
        old,
        kind: old.kind,
        name: old.name,
        dose: 10,
        unit: '정',
        meal: '식후',
        stock: 300,
        slots: [Slot.evening],
        days: everyDay,
        gap: 0,
      );
      final m = s.data.meds.single;
      expect((m.id, m.active, m.stock, m.startDay, s.data.pastMeds.length), (old.id, true, 300, '2026-12-08', 0));
      expect(m.slots, [Slot.evening]);
      // 오늘부터 다시 나온다(바꾼 때로).
      expect(s.data.doses(today).single.slot, Slot.evening);
      expect(s.data.doses('2026-12-23').single.slot, Slot.evening);
      // 예전 기록은 그대로, 그만두기 전에 안 먹은 날은 그대로 놓침.
      expect(s.data.mark('2026-12-09', today), DayMark.full);
      expect(s.data.mark('2026-12-11', today), DayMark.missed);
      // 그만두었던 기간(12일~21일)은 먹을 약이 없는 날이다.
      for (final day in ['2026-12-12', '2026-12-15', '2026-12-21']) {
        expect((s.data.doses(day).length, s.data.mark(day, today)), (0, DayMark.none), reason: day);
      }
      final month = s.data.month(2026, 12, today);
      expect((month.total, month.taken), (5, 3)); // 8, 9, 10, 11일과 오늘
      // 앱을 다시 열어도 같다.
      final again = await Store.open(repo, FakeAlarms(), clock: () => now);
      expect(again.data.doses('2026-12-15'), isEmpty);
      expect(again.data.doses(today).single.slot, Slot.evening);
      expect(planAlarms(again.data, now).map((a) => a.slot).toSet(), {Slot.evening});

      // 그만둔 날에 바로 다시 먹어도 된다.
      await again.stopMed(again.data.meds.single);
      final same = again.data.pastMeds.single;
      await again.reviveMed(
        same,
        kind: same.kind,
        name: same.name,
        dose: 10,
        unit: '정',
        meal: '식후',
        stock: 300,
        slots: [Slot.morning],
        days: everyDay,
        gap: 0,
      );
      expect(again.data.doses(today).single.slot, Slot.morning);
      expect(again.data.doses('2026-12-15'), isEmpty);
    });

    test('완전히 지우기: 약, 일정, 복용 기록, 비상약 기록이 DB에서 사라진다. 다른 약은 그대로', () async {
      now = at(today, '09:00');
      final path = await tempPath();
      final repo = await Repo.open(path: path, factory: databaseFactoryFfiNoIsolate);
      final s = await Store.open(repo, FakeAlarms(), clock: () => now);
      await s.saveMed(
        null,
        name: '혈압약',
        dose: 10,
        unit: '정',
        meal: '식후',
        stock: 100,
        slots: [Slot.morning],
        start: '2026-12-20',
      );
      await s.saveMed(null, name: '비타민D', dose: 10, unit: '정', meal: '식후', stock: 100, slots: [Slot.morning]);
      await s.saveRescueMed(null, name: '두통약', dose: 10, unit: '정', stock: 80, gap: 4);
      for (final d in s.data.doses(today)) {
        await s.take(today, d);
      }
      await s.takeRescue(s.data.rescueMeds.single, '두통');
      expect(s.data.allTaken(today), isTrue);

      final pill = s.data.meds.first, rescue = s.data.rescueMeds.single;
      // 약통에 있는 약은 완전히 지우기 전에 지난 약으로 옮긴다.
      await s.stopMed(pill);
      await s.stopMed(rescue);
      expect(s.data.pastMeds.map((m) => m.name), ['두통약', '혈압약']);
      expect(s.data.pastUse(s.data.pastMeds.first).reasons, ['두통']);
      await s.purgeMed(pill);
      await s.purgeMed(rescue);
      expect((s.data.meds.single.name, s.data.pastMeds.length, s.data.rescues.length), ('비타민D', 0, 0));
      // 달력과 복용률도 그에 맞게: 지운 약만 먹던 날은 먹을 약이 없던 날이 된다.
      expect(s.data.mark('2026-12-20', today), DayMark.none);
      expect((s.data.doses(today).single.med.name, s.data.allTaken(today)), ('비타민D', true));
      await repo.close();

      final db = await databaseFactoryFfiNoIsolate.openDatabase(path);
      Future<int> count(String table, String column, int id) async =>
          (await db.rawQuery('SELECT COUNT(*) AS n FROM $table WHERE $column = ?', [id])).single['n']! as int;
      for (final id in [pill.id, rescue.id]) {
        expect(
          [
            await count('meds', 'id', id),
            await count('schedules', 'med_id', id),
            await count('dose_logs', 'med_id', id),
            await count('rescue_logs', 'med_id', id),
          ],
          [0, 0, 0, 0],
        );
      }
      expect(await count('dose_logs', 'med_id', s.data.meds.single.id), 1);
      await db.close();
    });

    test('옛 파일에서 전에 삭제한 약은 지난 약에 나타난다', () async {
      now = at(today, '10:00');
      final path = await tempPath();
      await File('test/fixtures/meditory_v3.db').copy(path);
      // 옛 버전의 "삭제"는 끝난 날만 적었다.
      final raw = await databaseFactoryFfiNoIsolate.openDatabase(path);
      await raw.update('meds', {'ended_on': '2026-12-21'}, where: 'name = ?', whereArgs: ['시럽']);
      await raw.close();
      final s = await Store.open(
        await Repo.open(path: path, factory: databaseFactoryFfiNoIsolate),
        FakeAlarms(),
        clock: () => now,
      );
      expect(s.data.pastMeds.map((m) => (m.name, m.endedOn, m.kind)), [('시럽', '2026-12-21', MedKind.daily)]);
      expect(s.data.activeMeds.map((m) => m.name), ['혈압약', '주사']);
    });
  });

  test('종류 바꾸기는 한 번에 저장된다: 앱을 다시 열어도 그대로이고, 되돌리면 전부 전으로', () async {
    final repo = await memoryRepo();
    final s = await Store.open(repo, FakeAlarms(), clock: () => at(today, '09:12'));
    await s.saveMed(null, name: '진통제', dose: 5, unit: '정', meal: '식후', stock: 105, slots: [Slot.morning]);
    final old = s.data.meds.single;
    final undo = await s.convertMed(
      old,
      kind: MedKind.asNeeded,
      name: '진통제',
      dose: 5,
      unit: '정',
      meal: '식후',
      stock: 105,
      gap: 6,
    );
    final again = await Store.open(repo, FakeAlarms(), clock: () => at(today, '09:12'));
    final rescue = again.data.rescueMeds.single;
    expect((rescue.doseText, rescue.stockText, rescue.gap, rescue.meal), ('반 알', '10.5정', 6, ''));
    expect((again.data.pastMeds.single.id, again.data.pastMeds.single.stock, again.data.meds.length), (old.id, 0, 2));
    // 새 비상약을 먹은 뒤 되돌려도, 앞의 약은 바꾸기 전 남은 양으로 돌아온다.
    await s.takeRescue(s.data.rescueMeds.single, null);
    await undo();
    expect(
      (s.data.meds.single.id, s.data.meds.single.stock, s.data.meds.single.active, s.data.rescues.length),
      (old.id, 105, true, 0),
    );

    // 비상약 → 약: 시작하는 날은 빨라도 오늘이다.
    await s.saveRescueMed(null, name: '소화제', dose: 10, unit: '정', stock: 50, gap: 0);
    await s.convertMed(
      s.data.rescueMeds.single,
      kind: MedKind.daily,
      name: '소화제',
      dose: 10,
      unit: '정',
      meal: '식전',
      stock: 50,
      slots: [Slot.lunch],
      start: '2026-12-01',
    );
    final pill = s.data.dailyMeds.last;
    expect(
      (pill.name, pill.startDay, pill.meal, pill.gap, s.data.mark('2026-12-10', today)),
      ('소화제', today, '식전', 0, DayMark.none),
    );
  });

  group('처방받은 곳', () {
    test('버전 4 파일을 열면 약, 종류, 기록, 지난 약이 그대로이고 처방받은 곳은 비어 있다', () async {
      final dir = await Directory.systemTemp.createTemp('meditory');
      addTearDown(() => dir.delete(recursive: true));
      final path = '${dir.path}/old.db';
      await File('test/fixtures/meditory_v4.db').copy(path);
      final repo = await Repo.open(path: path, factory: databaseFactoryFfiNoIsolate);
      final s = await Store.open(repo, FakeAlarms(), clock: () => at(today, '10:00'));
      expect(s.data.meds.map((m) => '${m.kind.name} ${m.name} ${m.stockText} ${m.gap} ${m.endedOn}'), [
        'daily 혈압약 14정 0 null',
        'daily 시럽 92.5mL 0 null',
        'daily 주사 4번 0 null',
        'supplement 비타민D 30정 0 null',
        'asNeeded 두통약 7정 4 null',
        'daily 감기약 0정 0 2026-12-15',
      ]);
      expect(s.data.meds.every((m) => m.place.isEmpty), isTrue);
      expect((s.data.rescues.single.reason, s.data.pastMeds.single.name), ('두통', '감기약'));
      expect(s.data.doses('2026-12-10').any((d) => d.med.name == '감기약' && d.taken), isTrue);
      expect(s.data.doses(today).where((d) => d.taken), isNotEmpty);

      // 옮긴 뒤 적을 수 있고, 다시 열어도 남는다.
      final m = s.data.meds.first;
      await s.saveMed(
        m,
        name: m.name,
        dose: m.dose,
        unit: m.unit,
        meal: m.meal,
        stock: m.stock,
        slots: m.slots,
        place: '튼튼내과',
      );
      await repo.close();
      final again = await Store.open(
        await Repo.open(path: path, factory: databaseFactoryFfiNoIsolate),
        FakeAlarms(),
        clock: () => at(today, '10:00'),
      );
      expect((again.data.meds.first.place, again.data.meds.first.stock, again.data.meds.length), ('튼튼내과', 140, 6));
    });

    test('종류 바꾸기와 다시 먹기에서 이어지고, 완전히 지우기와 초기화 때 함께 지워진다', () async {
      final dir = await Directory.systemTemp.createTemp('meditory');
      addTearDown(() => dir.delete(recursive: true));
      final path = '${dir.path}/place.db';
      final repo = await Repo.open(path: path, factory: databaseFactoryFfiNoIsolate);
      final s = await Store.open(repo, FakeAlarms(), clock: () => at(today, '09:12'));
      await s.saveMed(
        null,
        name: '혈압약',
        dose: 10,
        unit: '정',
        meal: '식후',
        stock: 100,
        slots: [Slot.morning],
        place: '튼튼내과',
      );
      await s.saveRescueMed(null, name: '두통약', dose: 10, unit: '정', stock: 80, gap: 0, place: '바른약국');
      await s.saveMed(null, name: '비타민D', dose: 10, unit: '정', meal: '식후', stock: 100, slots: [Slot.morning]);
      expect(s.data.meds.map((m) => m.place), ['튼튼내과', '바른약국', '']);

      // 종류 바꾸기: 새 약과 지난 약 모두에 남는다.
      final pill = s.data.meds.first;
      await s.convertMed(
        pill,
        kind: MedKind.asNeeded,
        name: pill.name,
        dose: 10,
        unit: '정',
        meal: '',
        stock: 100,
        place: pill.place,
      );
      expect(s.data.meds.where((m) => m.name == '혈압약').map((m) => m.place), ['튼튼내과', '튼튼내과']);
      // 다시 먹기: 고쳐 적은 값으로 이어진다.
      final past = s.data.pastMeds.single;
      await s.reviveMed(
        past,
        kind: past.kind,
        name: past.name,
        dose: 10,
        unit: '정',
        meal: '식후',
        stock: 30,
        slots: [Slot.morning],
        days: everyDay,
        gap: 0,
        place: '튼튼내과 2층',
      );
      expect(s.data.meds.first.place, '튼튼내과 2층');

      // 완전히 지우기: 그 약의 줄이 사라지니 처방받은 곳도 남지 않는다.
      await s.stopMed(s.data.meds.first);
      await s.purgeMed(s.data.pastMeds.single);
      Future<List<Object?>> places() async {
        final db = await databaseFactoryFfiNoIsolate.openDatabase(path);
        final rows = await db.rawQuery('SELECT place FROM meds ORDER BY id');
        return [for (final r in rows) r['place']];
      }

      expect(await places(), ['바른약국', '', '튼튼내과']);
      // 초기화: 모두 지워진다.
      await s.reset();
      expect(s.data.meds, isEmpty);
      expect(await places(), isEmpty);
    });
  });

  group('넘긴 만큼 언제까지 먹을 수 있는지가 뒤로 간다', () {
    late DateTime now;
    Future<Store> open({List<Slot> slots = Slot.timedSlots, num stock = 8}) async {
      final s = await Store.open(await memoryRepo(), FakeAlarms(), clock: () => now);
      await s.saveMed(null, name: '감기약', dose: 10, unit: '포', meal: '식후', stock: (stock * 10).round(), slots: slots);
      return s;
    }

    String until(Store s) => s.data.supply(s.data.meds.single, s.today).text;
    Dose dose(Store s, String day, Slot slot) => s.data.doses(day).firstWhere((d) => d.slot == slot);

    test('하루 3번 8포: 건너뛰면 바로 한 번만큼 뒤로, 취소하면 다시 앞으로', () async {
      now = at(today, '08:00');
      final s = await open();
      expect(until(s), '12월 24일 점심까지 먹을 수 있어요'); // 3 + 3 + 2
      final undo = await s.skip(today, dose(s, today, Slot.morning));
      expect(until(s), '12월 24일 저녁까지 먹을 수 있어요 (3일분)'); // 2 + 3 + 3
      await undo();
      expect(until(s), '12월 24일 점심까지 먹을 수 있어요');
    });

    test('아무것도 안 눌러도 그 때의 시간대가 끝나면 넘긴 것으로 본다. 늦게 먹으면 다시 앞으로', () async {
      now = at(today, '11:59');
      final s = await open();
      expect(until(s), '12월 24일 점심까지 먹을 수 있어요');
      // 아침 시간대(09:00~12:00)가 끝났다. 앱을 켜 둔 채 시간이 지나도 새로 계산된다.
      now = at(today, '12:00');
      s.tick();
      await pumpEventQueue();
      expect(until(s), '12월 24일 저녁까지 먹을 수 있어요 (3일분)');
      // 지난 때의 줄은 오늘 안에는 그대로 보이고 누를 수 있다.
      expect(dose(s, today, Slot.morning).pending, isTrue);
      // 늦게 먹으면 남은 양이 줄고 날짜는 다시 앞으로 온다.
      await s.take(today, dose(s, today, Slot.morning));
      expect((s.data.meds.single.stock, until(s)), (70, '12월 24일 점심까지 먹을 수 있어요'));
      // 점심, 저녁 시간대도 지나면 그만큼 더 뒤로.
      now = at(today, '21:00');
      s.tick();
      await pumpEventQueue();
      expect(until(s), '12월 25일 아침까지 먹을 수 있어요'); // 내일부터 3 + 3 + 1
      // 사용자가 시간대를 바꾸면 바꾼 시간으로 본다.
      await s.setTime(Slot.evening, const TimeRange('18:00', '22:00'));
      expect(until(s), '12월 24일 저녁까지 먹을 수 있어요 (3일분)'); // 오늘 저녁 + 3 + 3
    });

    test('자정이 지나면 어제 안 먹은 것은 세지 않고, 지난 날을 나중에 체크하면 앞으로 온다', () async {
      now = at(today, '08:00');
      final s = await open();
      now = at('2026-12-23', '00:05');
      s.tick();
      await pumpEventQueue();
      expect(until(s), '12월 25일 점심까지 먹을 수 있어요'); // 23일부터 3 + 3 + 2
      await s.take(today, dose(s, today, Slot.morning), time: '09:00');
      expect(until(s), '12월 25일 아침까지 먹을 수 있어요');
      // 놓침 표시 기준은 그대로다: 어제는 3번 가운데 1번만 먹었다.
      expect(s.data.mark(today, s.today), DayMark.missed);
    });

    test('"편할 때"는 하루가 끝나야 넘긴 것으로 본다', () async {
      now = at(today, '08:00');
      final s = await open(slots: [Slot.anytime], stock: 2);
      expect(until(s), '12월 23일까지 먹을 수 있어요 (2일분)');
      now = at(today, '23:50');
      s.tick();
      await pumpEventQueue();
      expect(until(s), '12월 23일까지 먹을 수 있어요 (2일분)');
      now = at('2026-12-23', '00:01');
      s.tick();
      await pumpEventQueue();
      expect(until(s), '12월 24일까지 먹을 수 있어요 (2일분)');
    });

    test('앞날 목록과 모자람 표시도 같은 계산을 쓴다', () async {
      now = at(today, '12:30'); // 아침은 지났다
      final s = await open(stock: 4);
      final supply = s.data.supply(s.data.meds.single, today);
      expect(supply.text, '12월 23일 점심까지 먹을 수 있어요'); // 오늘 점심·저녁 + 내일 아침·점심
      expect((supply.covers('2026-12-23', Slot.lunch), supply.covers('2026-12-23', Slot.evening)), (true, false));
    });
  });

  group('남은 약까지만 먹는 약', () {
    late DateTime now;
    late Repo repo;
    Future<Store> open({
      List<Slot> slots = Slot.timedSlots,
      num stock = 5,
      List<int> days = everyDay,
      String? start,
    }) async {
      repo = await memoryRepo();
      final s = await Store.open(repo, FakeAlarms(), clock: () => now);
      await s.saveMed(
        null,
        name: '감기약',
        dose: 10,
        unit: '포',
        meal: '식후',
        stock: (stock * 10).round(),
        slots: slots,
        days: days,
        start: start,
        finite: true,
      );
      return s;
    }

    Future<void> go(Store s, String day, String time) async {
      now = at(day, time);
      await s.refresh();
    }

    Med m(Store s) => s.data.meds.firstWhere((x) => x.name == '감기약');
    List<String> slotsOn(Store s, String day) => [for (final d in s.data.doses(day)) d.slot.label];
    Future<void> take(Store s, String day, Slot slot) =>
        s.take(day, s.data.doses(day).firstWhere((d) => d.slot == slot));

    test('하루 3번에 5포: 약이 떨어지는 때까지만 나오고 그 뒤에는 나오지 않는다', () async {
      now = at(today, '08:00');
      final s = await open();
      expect(m(s).finite, isTrue);
      expect(s.data.supply(m(s), today).textFor(finite: true), '12월 23일 점심까지 먹고 끝나요');
      expect(slotsOn(s, today), ['아침', '점심', '저녁']);
      expect(slotsOn(s, '2026-12-23'), ['아침', '점심']); // 마지막 날은 일부만
      expect([slotsOn(s, '2026-12-24'), slotsOn(s, '2027-01-10')], [isEmpty, isEmpty]);
      // 알림도 그때까지만 예약한다(반복 알림으로 두지 않는다).
      final alarms = planAlarms(s.data, now);
      expect(alarms.map((a) => (a.day, a.slot)).toSet(), {
        (today, Slot.morning),
        (today, Slot.lunch),
        (today, Slot.evening),
        ('2026-12-23', Slot.morning),
        ('2026-12-23', Slot.lunch),
      });
      expect(alarms.any((a) => a.weekly), isFalse);
      // 계속 먹는 약은 지금처럼 떨어진 뒤에도 나온다.
      await s.saveMed(null, name: '혈압약', dose: 10, unit: '정', meal: '식후', stock: 10, slots: [Slot.morning]);
      expect(s.data.doses('2026-12-30').map((d) => d.med.name), ['혈압약']);
    });

    test('건너뛰면 끝이 뒤로 밀리고, 다 먹으면 남은 때는 사라지며 도토리를 받는다. 되돌리면 원래대로', () async {
      now = at(today, '08:00');
      final s = await open(stock: 3);
      expect(slotsOn(s, '2026-12-23'), isEmpty);
      await s.skip(today, s.data.doses(today).first);
      expect(s.data.supply(m(s), today).textFor(finite: true), '12월 23일 아침까지 먹고 끝나요');
      expect(slotsOn(s, '2026-12-23'), ['아침']);
      await take(s, today, Slot.lunch);
      await take(s, today, Slot.evening);
      expect([s.data.allTaken(today), s.data.mark(today, today)], [false, DayMark.part]); // 건너뛴 것이 있다

      await go(s, '2026-12-23', '08:00');
      expect(slotsOn(s, '2026-12-23'), ['아침']);
      expect(planAlarms(s.data, now).map((a) => (a.day, a.slot)).toList(), [('2026-12-23', Slot.morning)]);
      final undo = await s.take('2026-12-23', s.data.doses('2026-12-23').single);
      // 0개: 오늘 먹은 줄은 그대로, 남은 때(점심, 저녁)는 나오지 않고 알림도 없다.
      expect(
        [m(s).stock, slotsOn(s, '2026-12-23'), s.data.finishedMeds.single.name],
        [
          0,
          ['아침'],
          '감기약',
        ],
      );
      expect(planAlarms(s.data, now), isEmpty);
      // 그날 먹을 것을 다 먹었으니 도토리.
      expect([s.data.allTaken('2026-12-23'), s.data.mark('2026-12-23', '2026-12-23')], [true, DayMark.full]);
      // 마지막 복용을 되돌리면 원래대로.
      await undo();
      expect(
        [m(s).stock, slotsOn(s, '2026-12-23'), s.data.finishedMeds],
        [
          10,
          ['아침'],
          isEmpty,
        ],
      );
      expect(s.data.doses('2026-12-23').single.pending, isTrue);
    });

    test('약이 남았는데 안 먹은 날은 놓침이고 끝이 밀린다. 다 떨어진 뒤의 날들은 며칠 뒤에 열어도 놓침이 아니다', () async {
      now = at(today, '08:00');
      final s = await open(slots: [Slot.morning], stock: 2);
      await take(s, today, Slot.morning);
      // 23일은 안 먹고 지나갔다: 약이 남아 있었으니 놓침이고, 끝은 24일로 밀린다.
      await go(s, '2026-12-24', '08:00');
      expect(s.data.mark('2026-12-23', s.today), DayMark.missed);
      expect(
        [slotsOn(s, '2026-12-24'), slotsOn(s, '2026-12-25')],
        [
          ['아침'],
          isEmpty,
        ],
      );
      await take(s, '2026-12-24', Slot.morning);
      expect(m(s).out, isTrue);

      // 앱을 일주일 안 열었다: 다 떨어진 뒤의 날들은 먹을 약이 없던 날이다.
      await go(s, '2026-12-31', '08:00');
      for (final day in ['2026-12-25', '2026-12-28', '2026-12-30', '2026-12-31']) {
        expect([s.data.doses(day), s.data.mark(day, s.today)], [isEmpty, DayMark.none], reason: day);
      }
      expect(s.data.mark('2026-12-23', s.today), DayMark.missed); // 그 전의 놓침은 그대로
      final month = s.data.month(2026, 12, s.today);
      expect([month.total, month.taken, month.acorns], [3, 2, 2]); // 22, 23, 24일만 센다
      expect(planAlarms(s.data, now), isEmpty);

      // 며칠 뒤에 채우면 그날부터 다시 시작하고, 그 사이는 세지 않는다.
      final undo = await s.refill(m(s), 20);
      expect(
        [slotsOn(s, '2026-12-31'), slotsOn(s, '2027-01-01'), slotsOn(s, '2027-01-02')],
        [
          ['아침'],
          ['아침'],
          isEmpty,
        ],
      );
      for (final day in ['2026-12-25', '2026-12-28', '2026-12-30']) {
        expect([s.data.doses(day), s.data.mark(day, s.today)], [isEmpty, DayMark.none], reason: day);
      }
      expect(s.data.mark('2026-12-23', s.today), DayMark.missed);
      expect(s.data.doses('2026-12-24').single.taken, isTrue);
      expect(planAlarms(s.data, now).map((a) => a.day).toSet(), {'2026-12-31', '2027-01-01'});
      // 앱을 다시 열어도 같다.
      final again = await Store.open(repo, FakeAlarms(), clock: () => now);
      expect(again.data.doses('2026-12-28'), isEmpty);
      expect(again.data.doses('2026-12-31'), hasLength(1));
      // 채우기를 되돌리면 다시 다 먹은 상태로.
      await undo();
      expect([m(s).stock, s.data.doses('2026-12-31'), s.data.doses('2026-12-28')], [0, isEmpty, isEmpty]);
      expect(s.data.finishedMeds, hasLength(1));
    });

    test('월·수·금 약과 내일 시작하는 약', () async {
      now = at(today, '08:00'); // 화요일
      final mwfMed = await open(slots: [Slot.morning], stock: 3, days: mwf);
      // 수, 금, 다음 월.
      expect(mwfMed.data.supply(m(mwfMed), today).textFor(finite: true), '12월 28일까지 먹고 끝나요 (3일분)');
      for (final (day, n) in [
        (today, 0),
        ('2026-12-23', 1),
        ('2026-12-24', 0),
        ('2026-12-25', 1),
        ('2026-12-28', 1),
        ('2026-12-30', 0),
      ]) {
        expect(mwfMed.data.doses(day), hasLength(n), reason: day);
      }
      final later = await open(slots: [Slot.morning, Slot.evening], stock: 3, start: '2026-12-23');
      expect(later.data.supply(m(later), today).textFor(finite: true), '12월 24일 아침까지 먹고 끝나요');
      expect(
        [slotsOn(later, today), slotsOn(later, '2026-12-23'), slotsOn(later, '2026-12-24')],
        [
          isEmpty,
          ['아침', '저녁'],
          ['아침'],
        ],
      );
      expect(slotsOn(later, '2026-12-25'), isEmpty);
    });

    test('알림의 "모두 먹었어요"로 마지막을 먹어도 같다. 다 먹었다는 안내는 한 번만 적어 둔다', () async {
      now = at(today, '08:00');
      final s = await open(slots: [Slot.morning], stock: 1);
      await applyAlarmAction(repo, actionTakeAll, (day: today, slot: Slot.morning), at(today, '09:01'));
      await go(s, today, '09:02');
      expect([m(s).stock, s.data.finishedMeds.single.id, s.data.doneAsked], [0, m(s).id, isEmpty]);
      await s.markDoneAsked(m(s).id);
      final again = await Store.open(repo, FakeAlarms(), clock: () => now);
      expect(again.data.doneAsked, {m(s).id});
      // 채우면 다음에 다 먹었을 때 다시 안내할 수 있게 지운다.
      await s.refill(m(s), 10);
      expect([s.data.doneAsked, s.data.finishedMeds], [isEmpty, isEmpty]);
    });

    test('계속 먹기와 서로 바꿀 수 있고, 종류를 바꾸거나 다시 먹을 때 이어진다', () async {
      now = at(today, '08:00');
      final s = await open(slots: [Slot.morning], stock: 2);
      final old = m(s);
      await s.saveMed(
        old,
        name: old.name,
        dose: 10,
        unit: '포',
        meal: '식후',
        stock: 20,
        slots: old.slots,
        kind: MedKind.supplement,
        finite: true,
      );
      expect([m(s).finite, m(s).kind], [true, MedKind.supplement]);
      await s.saveMed(m(s), name: old.name, dose: 10, unit: '포', meal: '식후', stock: 20, slots: old.slots);
      expect([m(s).finite, s.data.doses('2026-12-30')], [false, hasLength(1)]);
      await s.saveMed(m(s), name: old.name, dose: 10, unit: '포', meal: '식후', stock: 20, slots: old.slots, finite: true);
      await s.stopMed(m(s));
      final past = s.data.pastMeds.single;
      await s.reviveMed(
        past,
        kind: past.kind,
        name: past.name,
        dose: 10,
        unit: '포',
        meal: '식후',
        stock: 10,
        slots: past.slots,
        days: everyDay,
        gap: 0,
        finite: past.finite,
      );
      expect([m(s).finite, s.data.doses('2026-12-23')], [true, isEmpty]);
    });

    test('버전 4 파일을 열면 전에 담은 약은 모두 계속 먹는 약이다', () async {
      final dir = await Directory.systemTemp.createTemp('meditory');
      addTearDown(() => dir.delete(recursive: true));
      final path = '${dir.path}/old.db';
      await File('test/fixtures/meditory_v4.db').copy(path);
      now = at(today, '10:00');
      final s = await Store.open(
        await Repo.open(path: path, factory: databaseFactoryFfiNoIsolate),
        FakeAlarms(),
        clock: () => now,
      );
      expect([s.data.meds.length, s.data.meds.any((x) => x.finite), s.data.doneAsked], [6, false, isEmpty]);
      expect(s.data.doses('2027-06-01'), isNotEmpty);
      final first = s.data.meds.first;
      await s.saveMed(
        first,
        name: first.name,
        dose: first.dose,
        unit: first.unit,
        meal: first.meal,
        stock: first.stock,
        slots: first.slots,
        finite: true,
      );
      expect(s.data.meds.first.finite, isTrue);
    });
  });

  group('약 채우기', () {
    test('0개에서 채우면 같은 약을 그대로 이어서 쓴다. 지난 기록과 먹는 때는 그대로', () async {
      var now = at(today, '09:12');
      final repo = await memoryRepo();
      final s = await Store.open(repo, FakeAlarms(), clock: () => now);
      await s.saveMed(null, name: '혈압약', dose: 10, unit: '정', meal: '식후', stock: 10, slots: [Slot.morning]);
      Med m() => s.data.meds.single;
      await s.take(today, s.data.doses(today).single);
      expect((m().stock, m().out, s.data.supply(m(), today).text), (0, true, '남은 약이 모자라요'));

      // 다음 날, 0개. 알림과 체크는 그대로 되고 양은 음수가 되지 않는다.
      now = at('2026-12-23', '09:30');
      await s.refresh();
      expect(s.data.doses('2026-12-23').single.pending, isTrue);
      await s.take('2026-12-23', s.data.doses('2026-12-23').single);
      expect((m().stock, s.data.doses('2026-12-23').single.log!.used), (0, 0));

      final id = m().id;
      final undo = await s.refill(m(), 300);
      expect((m().id, m().stock, m().name, m().startDay), (id, 300, '혈압약', today));
      expect(m().slots, [Slot.morning]);
      expect(s.data.doses(today).single.taken, isTrue); // 지난 기록
      // 오늘 것은 이미 체크했으니 내일(24일)부터 30일분. 부족 경고가 사라진다.
      final supply = s.data.supply(m(), '2026-12-23');
      expect((supply.text, supply.low, m().out), ('1월 22일까지 먹을 수 있어요 (30일분)', false, false));

      // 0개일 때 먹었다고 한 기록을 채운 뒤에 취소해도, 그때 빼지 않은 양을 더하지 않는다.
      await s.clear('2026-12-23', s.data.doses('2026-12-23').single);
      expect(m().stock, 300);
      // 다시 먹으면 이제는 줄어든다.
      await s.take('2026-12-23', s.data.doses('2026-12-23').single);
      expect(m().stock, 290);

      // 되돌리기는 채운 양만 뺀다. 그사이 먹은 것은 그대로다(0 아래로는 안 간다).
      await undo();
      expect((m().stock, s.data.doses('2026-12-23').single.taken), (0, true));

      // 앱을 다시 열어도 그대로.
      await s.refill(m(), 55);
      final again = await Store.open(repo, FakeAlarms(), clock: () => now);
      expect(again.data.meds.single.stock, 55);
    });

    test('남은 것에 더하기, 반 알, mL', () async {
      final s = await storeWith(await memoryRepo(), stock: 2.5, dose: 0.5);
      Med m() => s.data.meds.single;
      final undo = await s.refill(m(), 105); // 10.5정
      expect((m().stockText, s.data.supply(m(), today).text), ('13정', '1월 16일까지 먹을 수 있어요 (26일분)'));
      await s.take(today, s.data.doses(today).single);
      await undo();
      expect(m().stockText, '2정'); // 2.5 - 0.5(먹은 것)
      await s.saveMed(m(), name: '시럽', dose: 75, unit: 'mL', meal: '식후', stock: 0, slots: [Slot.morning]);
      await s.refill(m(), 1205);
      expect(m().stockText, '120.5mL');
    });

    test('비상약도 채운다', () async {
      final s = await Store.open(await memoryRepo(), FakeAlarms(), clock: () => at(today, '09:12'));
      await s.saveRescueMed(null, name: '두통약', dose: 10, unit: '정', stock: 10, gap: 0);
      Med m() => s.data.rescueMeds.single;
      await s.takeRescue(m(), null);
      expect((m().stock, m().rescueLow), (0, true));
      final undo = await s.refill(m(), 100);
      expect((m().stock, m().rescueLow, s.data.rescues.length, s.data.rescueMeds.length), (100, false, 1, 1));
      await undo();
      expect(m().stock, 0);
    });
  });

  group('비상약', () {
    late DateTime now;
    Future<Store> open(Repo repo) => Store.open(repo, FakeAlarms(), clock: () => now);
    Future<Store> withPill(Repo repo, {int dose = 10, int stock = 80, int gap = 4}) async {
      now = at(today, '08:00');
      final s = await open(repo);
      await s.saveRescueMed(null, name: '두통약', dose: dose, unit: '정', stock: stock, gap: gap);
      return s;
    }

    test('하루에 여러 번 적을 수 있고, 취소하면 남은 양이 정확히 돌아오고, 되돌릴 수 있다', () async {
      final s = await withPill(await memoryRepo(), dose: 5, stock: 145);
      Med pill() => s.data.rescueMeds.single;
      await s.takeRescue(pill(), '두통');
      now = at(today, '13:30');
      final undoSecond = await s.takeRescue(pill(), null);
      expect(s.data.rescuesOn(today).map((r) => (r.time, r.reason, r.dose, r.used)), [
        ('08:00', '두통', 5, 5),
        ('13:30', null, 5, 5),
      ]);
      expect(pill().stockText, '13.5정');
      expect(s.data.lastRescue(pill().id), at(today, '13:30'));

      // 방금 적은 것 되돌리기.
      await undoSecond();
      expect((s.data.rescuesOn(today).length, pill().stockText), (1, '14정'));

      // 취소: 남은 양과 마지막으로 먹은 때가 돌아간다.
      final first = s.data.rescuesOn(today).single;
      final undoCancel = await s.cancelRescue(first);
      expect(s.data.rescues, isEmpty);
      expect((pill().stock, s.data.lastRescue(pill().id)), (145, null));
      await undoCancel();
      expect(s.data.rescuesOn(today).single.time, '08:00');
      expect((s.data.rescuesOn(today).single.reason, pill().stock), ('두통', 140));
    });

    test('남은 양이 한 번 먹을 양보다 적으면 있는 만큼만 빼고, 취소하면 그만큼만 돌아온다', () async {
      final s = await withPill(await memoryRepo(), dose: 20, stock: 10);
      await s.takeRescue(s.data.rescueMeds.single, null);
      expect((s.data.rescues.single.used, s.data.rescueMeds.single.stock), (10, 0));
      await s.cancelRescue(s.data.rescues.single);
      expect(s.data.rescueMeds.single.stock, 10);
    });

    test('약을 고치거나 지워도 지난 기록은 먹은 때의 이름, 양, 단위로 남는다', () async {
      final dir = await Directory.systemTemp.createTemp('meditory');
      addTearDown(() => dir.delete(recursive: true));
      final path = '${dir.path}/t.db';
      final repo = await Repo.open(path: path, factory: databaseFactoryFfiNoIsolate);
      final s = await withPill(repo);
      await s.takeRescue(s.data.rescueMeds.single, '몸살·열');
      await s.saveRescueMed(s.data.rescueMeds.single, name: '진통제', dose: 75, unit: 'mL', stock: 1000, gap: 6);
      expect((s.data.rescueMeds.single.doseText, s.data.rescueMeds.single.gap), ('7.5mL', 6));
      await s.stopMed(s.data.rescueMeds.single);
      expect(s.data.rescueMeds, isEmpty);
      await repo.close();

      // 다시 열어도 그대로.
      final again = await Repo.open(path: path, factory: databaseFactoryFfiNoIsolate);
      final d = await again.load();
      final log = d.rescues.single;
      expect((log.name, doseLabel(log.dose, log.unit), log.reason, log.time), ('두통약', '1정', '몸살·열', '08:00'));
      expect(d.rescueMeds, isEmpty);
      expect(d.needsOnboarding, isFalse);
      await again.close();
    });

    test('처음 상태로 되돌리면 비상약과 기록, 이유가 모두 사라진다', () async {
      final repo = await memoryRepo();
      final s = await withPill(repo);
      await s.takeRescue(s.data.rescueMeds.single, '두통');
      await s.finishOnboarding();
      await s.reset();
      expect(s.data.meds, isEmpty);
      expect(s.data.rescues, isEmpty);
      expect(s.data.needsOnboarding, isTrue);
    });

    for (final (file, meds) in [
      ('meditory_v1.db', ['혈압약 1정 29정', '유산균 2포 1포', '시럽 2병 0병']),
      ('meditory_v3.db', ['혈압약 반 알 14정', '시럽 7.5mL 92.5mL', '주사 1번 4번']),
    ]) {
      test('옛 파일($file)을 열면 약이 그대로 있고 비상약을 쓸 수 있다', () async {
        final dir = await Directory.systemTemp.createTemp('meditory');
        addTearDown(() => dir.delete(recursive: true));
        final path = '${dir.path}/old.db';
        await File('test/fixtures/$file').copy(path);
        final repo = await Repo.open(path: path, factory: databaseFactoryFfiNoIsolate);
        now = at(today, '10:00');
        final s = await open(repo);
        expect(s.data.meds.map((m) => '${m.name} ${m.doseText} ${m.stockText}'), meds);
        expect(s.data.meds.every((m) => !m.rescue && m.gap == 0), isTrue);
        // 영양제 종류가 생기기 전의 약은 모두 평소 먹는 약 그대로다.
        expect(s.data.meds.every((m) => m.kind == MedKind.daily), isTrue);
        // 처방받은 곳 칸이 생기기 전의 약은 비어 있다.
        expect(s.data.meds.every((m) => m.place.isEmpty), isTrue);
        expect((s.data.dailyMeds.length, s.data.supplements.length), (meds.length, 0));
        expect(s.data.doses(today).where((d) => d.taken), isNotEmpty);
        expect(s.data.rescues, isEmpty);
        expect(s.data.rescueMeds, isEmpty);

        await s.saveRescueMed(null, name: '두통약', dose: 10, unit: '정', stock: 80, gap: 4);
        await s.takeRescue(s.data.rescueMeds.single, '두통');
        await repo.close();
        final d = await (await Repo.open(path: path, factory: databaseFactoryFfiNoIsolate)).load();
        expect((d.rescues.single.name, d.rescueMeds.single.stockText, d.activeMeds.length), ('두통약', '7정', 3));
      });
    }
  });

  group('먹은 시간 고치기', () {
    test('시간만 바뀌고 남은 양, 복용률, 도토리는 그대로다. 되돌릴 수 있고 다시 열어도 남는다', () async {
      final dir = await Directory.systemTemp.createTemp('meditory');
      addTearDown(() => dir.delete(recursive: true));
      final path = '${dir.path}/t.db';
      final repo = await Repo.open(path: path, factory: databaseFactoryFfiNoIsolate);
      final s = await storeWith(repo, stock: 10); // 지금은 09:12
      await s.take(today, s.data.doses(today).single);
      ({int stock, bool full, int? percent, String time}) state() => (
        stock: s.data.meds.single.stock,
        full: s.data.allTaken(today),
        percent: s.data.month(2026, 12, today).percent,
        time: s.data.doses(today).single.log!.time,
      );
      final before = state();
      // 시간대(아침 09:00~12:00) 밖의 시간도 된다. 약은 원래 시간대에 그대로 있다.
      final undo = await s.setTakenTime(today, s.data.doses(today).single, '07:40');
      expect(state(), (stock: before.stock, full: true, percent: before.percent, time: '07:40'));
      expect(s.data.doses(today).single.slot, Slot.morning);
      await undo();
      expect(state(), before);
      await s.setTakenTime(today, s.data.doses(today).single, '08:05');
      await repo.close();
      final d = await (await Repo.open(path: path, factory: databaseFactoryFfiNoIsolate)).load();
      expect((d.doses(today).single.log!.time, d.meds.single.stock), ('08:05', 90));
    });

    test('오늘은 지금보다 늦은 시간을 적을 수 없다. 지난 날은 아무 시간이나 된다', () async {
      final s = await storeWith(await memoryRepo()); // 지금은 12월 22일 09:12
      expect(s.takenTimeError(today, '09:13'), '지금보다 늦은 시간은 저장할 수 없어요');
      expect(s.takenTimeError(today, '23:59'), isNotNull);
      expect([s.takenTimeError(today, '09:12'), s.takenTimeError(today, '00:00')], everyElement(isNull));
      expect(s.takenTimeError('2026-12-21', '23:59'), isNull);
      expect(s.takenTimeError('2026-12-23', '00:00'), isNotNull);
    });

    test('지난 날을 나중에 체크하면 고른 시간으로 적힌다. 처음 값은 시간대의 시작, 편할 때는 12:00', () async {
      final s = await storeWith(await memoryRepo(), slots: [Slot.evening]);
      expect((s.defaultTakenTime(Slot.evening), s.defaultTakenTime(Slot.anytime)), ('18:00', '12:00'));
      await s.setTime(Slot.evening, const TimeRange('19:30', '22:00'));
      expect(s.defaultTakenTime(Slot.evening), '19:30');
    });

    test('비상약도 날짜는 그대로 두고 시간만 고친다. 간격은 고친 시간으로 다시 본다', () async {
      var now = at(today, '12:00');
      final s = await Store.open(await memoryRepo(), FakeAlarms(), clock: () => now);
      await s.saveRescueMed(null, name: '두통약', dose: 10, unit: '정', stock: 80, gap: 4);
      Med pill() => s.data.rescueMeds.single;
      // 07:00에 먹은 것을 나중에 적는다.
      await s.takeRescue(pill(), '두통', at: at(today, '07:00'));
      expect((s.data.rescues.single.time, pill().stockText), ('07:00', '7정'));
      expect(s.data.gapNotice(pill(), now), isNull); // 5시간 지남

      // 08:30에 또 먹었다고 적으려 하면 그 시간 기준으로 알린다.
      expect(
        s.data.gapNotice(pill(), at(today, '08:30'), isNow: false),
        '그 전에 먹은 때(07:00)와 1시간 30분 차이예요. 정한 간격은 4시간이에요',
      );
      // 06:00처럼 그보다 앞 시간이면 그 전에 먹은 것이 없다.
      expect(s.data.gapNotice(pill(), at(today, '06:00'), isNow: false), isNull);

      // 07:00을 09:30으로 고치면 지금(12:00) 기준 2시간 30분.
      final undo = await s.setRescueTime(s.data.rescues.single, '09:30');
      expect((s.data.rescues.single.day, s.data.rescues.single.time, pill().stockText), (today, '09:30', '7정'));
      expect(s.data.gapNotice(pill(), now), '마지막으로 먹은 지 2시간 30분 됐어요. 정한 간격은 4시간이에요');
      await undo();
      expect((s.data.rescues.single.time, s.data.rescues.single.reason), ('07:00', '두통'));
    });
  });

  group('먹기 시작하는 날 고치기와 지난 날 채우기', () {
    // 오늘은 12월 22일 화요일 09:12
    Future<Store> open() async => Store.open(await memoryRepo(), FakeAlarms(), clock: () => at(today, '09:12'));
    Future<Undo?> add(
      Store s, {
      String? start,
      List<Slot> slots = const [Slot.morning],
      List<int> days = everyDay,
      bool fill = false,
    }) => s.saveMed(
      null,
      name: '혈압약',
      dose: 10,
      unit: '정',
      meal: '식후',
      stock: 300,
      slots: slots,
      days: days,
      start: start,
      fillPast: fill,
    );
    Future<Undo?> edit(Store s, {String? start, List<int>? days, bool fill = false}) {
      final m = s.data.meds.single;
      return s.saveMed(
        m,
        name: m.name,
        dose: m.dose,
        unit: m.unit,
        meal: m.meal,
        stock: m.stock,
        slots: m.slots,
        days: days ?? m.days,
        start: start,
        fillPast: fill,
      );
    }

    test('이력 옮기기: 당기면 처음 설정을 늘리고, 미루면 그날 쓰던 설정이 처음이 된다', () {
      const history = [
        Schedule('2026-12-10', [Slot.morning]),
        Schedule('2026-12-16', [Slot.evening], days: mwf),
      ];
      List<(String, int)> shape(List<Schedule> s) => [for (final x in s) (x.from, x.days.length)];
      expect(shape(moveStart(history, '2026-12-05')), [('2026-12-05', 7), ('2026-12-16', 3)]);
      expect(shape(moveStart(history, '2026-12-12')), [('2026-12-12', 7), ('2026-12-16', 3)]);
      expect(shape(moveStart(history, '2026-12-16')), [('2026-12-16', 3)]);
      expect(shape(moveStart(history, '2026-12-20')), [('2026-12-20', 3)]);
    });

    test('지난 날로 시작하는 새 약: 채우지 않으면 놓침으로 보이고, 남은 양은 그대로다', () async {
      final s = await open();
      expect(s.newPastDoses(null, s.plannedSchedules(null, [Slot.morning], everyDay, '2026-12-15')), hasLength(7));
      await add(s, start: '2026-12-15');
      expect(s.data.meds.single.stock, 300);
      expect(s.data.doses('2026-12-14'), isEmpty);
      expect(s.data.mark('2026-12-15', today), DayMark.missed);
      final m = s.data.month(2026, 12, today);
      expect((m.total, m.taken, m.percent, m.acorns, s.data.streak(today)), (8, 0, 0, 0, 0));
      // 알림은 지난 날과 상관없이 앞으로의 것만, 매주 반복으로.
      final plan = planAlarms(s.data, at(today, '09:12'));
      expect((plan.length, plan.every((a) => a.weekly && a.at.isAfter(at(today, '09:12')))), (7, true));
    });

    test('모두 먹었어요: 먹는 요일의 모든 시간대를 채우고 남은 양은 줄지 않는다. 지워도 늘지 않고, 되돌리면 채운 것만 사라진다', () async {
      final s = await open();
      // 월·수·금, 아침과 편할 때. 12월 7일(월)부터: 7 9 11 14 16 18 21 = 7일 × 2번.
      final undo = await add(s, start: '2026-12-07', slots: [Slot.morning, Slot.anytime], days: mwf, fill: true);
      final logs = [
        for (final e in s.data.logs.entries)
          for (final l in e.value.entries) (e.key, l.key.$2, l.value),
      ];
      expect(logs, hasLength(14));
      expect(logs.every((l) => l.$3.taken && l.$3.used == 0 && l.$3.dose == 10), isTrue);
      expect(logs.map((l) => (l.$2, l.$3.time)).toSet(), {(Slot.morning, '09:00'), (Slot.anytime, '12:00')});
      expect(s.data.logs.keys.any((d) => d == today || dayDate(d).weekday == DateTime.tuesday), isFalse);
      expect(s.data.meds.single.stock, 300);
      final m = s.data.month(2026, 12, today);
      expect((m.total, m.taken, m.acorns, s.data.streak(today)), (14, 14, 7, 7));

      // 채운 기록을 지워도 남은 양은 늘지 않는다. 다시 체크하면 지금 규칙대로 줄어든다.
      final first = s.data.doses('2026-12-07').first;
      await s.clear('2026-12-07', first);
      expect(s.data.meds.single.stock, 300);
      await s.take('2026-12-07', s.data.doses('2026-12-07').first, time: '08:00');
      expect(s.data.meds.single.stock, 290);

      // 되돌리기는 채운 것만 지운다. 손으로 다시 체크한 것과 약은 남는다.
      await undo!();
      expect(s.data.meds.single.name, '혈압약');
      expect(s.data.logs.values.expand((m) => m.values).map((l) => l.time), ['08:00']);
    });

    test('미루기: 기록은 남아서 보이고 세며, 기록 없는 날은 먹을 약에서 빠진다', () async {
      final s = await open();
      await add(s, start: '2026-12-10');
      await s.take('2026-12-12', s.data.doses('2026-12-12').single, time: '09:30');
      await s.skip('2026-12-14', s.data.doses('2026-12-14').single);
      final stock = s.data.meds.single.stock;
      expect(await edit(s, start: '2026-12-20'), isNull);
      expect((s.data.meds.single.startDay, s.data.meds.single.stock), ('2026-12-20', stock));
      expect(s.data.doses('2026-12-11'), isEmpty);
      expect(s.data.mark('2026-12-11', today), DayMark.none);
      expect(s.data.doses('2026-12-12').single.log!.time, '09:30');
      expect((s.data.mark('2026-12-12', today), s.data.mark('2026-12-14', today)), (DayMark.full, DayMark.missed));
      // 12·14일의 기록 2번 + 20·21·22일 3번.
      final m = s.data.month(2026, 12, today);
      expect((m.total, m.taken), (5, 1));

      // 앞날로 미루면 그날까지 알림이 없고 오늘 먹을 약도 없다.
      await edit(s, start: '2026-12-28');
      expect(s.data.doses(today), isEmpty);
      final plan = planAlarms(s.data, at(today, '09:12'));
      expect(plan.map((a) => a.at).reduce((a, b) => a.isBefore(b) ? a : b), at('2026-12-28', '09:00'));
      expect(s.data.supply(s.data.meds.single, today).text, contains('먹을 수 있어요'));
    });

    test('당기기: 새로 생긴 날만 채우고 이미 있는 기록은 덮어쓰지 않는다', () async {
      final s = await open();
      await add(s, start: '2026-12-10');
      await s.take('2026-12-12', s.data.doses('2026-12-12').single, time: '09:30');
      await s.skip('2026-12-14', s.data.doses('2026-12-14').single);
      await edit(s, start: '2026-12-18'); // 미뤘다가
      // 다시 10일로 당긴다: 10~17일 가운데 기록 없는 6일이 새로 생긴다.
      final past = s.newPastDoses(
        s.data.meds.single,
        s.plannedSchedules(s.data.meds.single, [Slot.morning], everyDay, '2026-12-10'),
      );
      expect(past.map((p) => p.$1.substring(8)), ['10', '11', '13', '15', '16', '17']);
      final stock = s.data.meds.single.stock;
      await edit(s, start: '2026-12-10', fill: true);
      expect(s.data.meds.single.stock, stock);
      expect((s.data.doses('2026-12-12').single.log!.time, s.data.doses('2026-12-12').single.log!.used), ('09:30', 10));
      expect(s.data.doses('2026-12-14').single.log!.taken, isFalse);
      expect(s.data.doses('2026-12-13').single.log!.used, 0);
      // 18일부터는 전부터 먹을 날이었으니 채우지 않는다.
      expect(s.data.doses('2026-12-18').single.pending, isTrue);
    });

    test('요일을 바꾼 적 있는 약을 당기면 처음 요일을 앞으로 늘리고 바꾼 뒤의 요일은 그대로다', () async {
      var now = at('2026-12-10', '09:12');
      final s = await Store.open(await memoryRepo(), FakeAlarms(), clock: () => now);
      await add(s); // 10일부터 매일
      now = at('2026-12-16', '09:12');
      await edit(s, days: mwf); // 16일부터 월·수·금
      now = at(today, '09:12');
      await edit(s, start: '2026-12-05');
      expect(s.data.meds.single.schedules.map((x) => (x.from, x.days.length)), [('2026-12-05', 7), ('2026-12-16', 3)]);
      expect(s.data.doses('2026-12-06'), hasLength(1)); // 일요일도 먹는 날(처음 설정은 매일)
      expect(s.data.doses('2026-12-15'), hasLength(1));
      expect(s.data.doses('2026-12-17'), isEmpty); // 목요일
      expect(s.data.meds.single.perDayText, '월·수·금 · 하루 1번');
    });

    test('1년치를 채워도 금방 끝나고 한 번에 되돌린다', () async {
      final s = await open();
      final watch = Stopwatch()..start();
      final undo = await add(s, start: '2025-12-22', slots: Slot.timedSlots, fill: true);
      final count = s.data.logs.values.fold(0, (n, m) => n + m.length);
      expect(count, 365 * 3);
      expect(watch.elapsed, lessThan(const Duration(seconds: 5)));
      expect((s.data.meds.single.stock, s.data.streak(today)), (300, 365));
      await undo!();
      expect(s.data.logs, isEmpty);
      expect(s.data.meds, hasLength(1));
    });
  });
}
