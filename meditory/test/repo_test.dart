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
    await s.deleteMed(s.data.meds.single);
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
    expect(s.data.supply(s.data.meds.single, today).text, '약 6일 남았어요 · 12월 27일까지');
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
      await s.deleteMed(s.data.rescueMeds.single);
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
}
