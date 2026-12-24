import 'package:flutter_test/flutter_test.dart';
import 'package:meditory/alarms.dart';
import 'package:meditory/model.dart';

import 'helpers.dart';

void main() {
  group('달력 표시 (하루 7번)', () {
    DayMark mark(int taken, {int skipped = 0}) =>
        sevenADay({'2026-12-19': taken}, skipped: skipped).mark('2026-12-19', today);

    test('7번이면 모두 복용', () => expect(mark(7), DayMark.full));
    test('4~6번이면 일부', () => expect([mark(4), mark(5), mark(6)], everyElement(DayMark.part)));
    test('0~3번이면 놓침', () => expect([mark(0), mark(1), mark(2), mark(3)], everyElement(DayMark.missed)));
    test('건너뛴 약은 안 먹은 걸로 센다', () {
      expect(mark(6, skipped: 1), DayMark.part);
      expect(mark(3, skipped: 4), DayMark.missed);
    });
  });

  test('딱 절반을 먹은 날은 일부', () {
    final d = AppData(
      meds: [
        med(1, [Slot.morning, Slot.evening]),
      ],
      logs: {
        '2026-12-19': {(1, Slot.morning): tookIt},
      },
    );
    expect(d.mark('2026-12-19', today), DayMark.part);
  });

  test('오늘은 하나도 안 먹어도 놓침이 아니다', () {
    expect(sevenADay({}).mark(today, today), DayMark.part);
    expect(sevenADay({today: 7}).mark(today, today), DayMark.full);
  });

  test('먹을 약이 없던 날과 오지 않은 날은 표시가 없다', () {
    expect(sevenADay({}).mark('2026-11-30', today), DayMark.none);
    expect(sevenADay({}).mark('2026-12-23', today), DayMark.none);
  });

  test('복용률은 1일부터 오늘까지, 건너뛰기는 분모에만', () {
    final d = AppData(
      meds: [
        med(1, [Slot.morning, Slot.evening], from: '2026-12-21'),
      ],
      logs: {
        '2026-12-21': {(1, Slot.morning): tookIt, (1, Slot.evening): skippedIt},
        today: {(1, Slot.morning): tookIt, (1, Slot.evening): tookIt},
      },
    );
    final m = d.month(2026, 12, today);
    expect((m.taken, m.total, m.percent, m.acorns), (3, 4, 75, 1));
    expect(d.month(2026, 11, today).percent, isNull);
  });

  test('이어 모은 날은 오늘을 다 먹으면 하나 늘어난다', () {
    expect(sevenADay({'2026-12-20': 7, '2026-12-21': 7}).streak(today), 2);
    expect(sevenADay({'2026-12-20': 7, '2026-12-21': 7, today: 7}).streak(today), 3);
    expect(sevenADay({'2026-12-20': 7, '2026-12-21': 6, today: 7}).streak(today), 1);
  });

  test('약을 더하거나 바꾸거나 지워도 지난 기록의 기준은 그대로', () {
    const m = Med(
      id: 1,
      name: '약',
      dose: 10,
      unit: '정',
      meal: '식후',
      stock: 300,
      endedOn: '2026-12-15',
      schedules: [
        Schedule('2026-12-05', [Slot.morning]),
        Schedule('2026-12-10', [Slot.lunch, Slot.evening]),
      ],
    );
    expect(m.slotsOn('2026-12-04'), isEmpty);
    expect(m.slotsOn('2026-12-09'), [Slot.morning]);
    expect(m.slotsOn('2026-12-10'), [Slot.lunch, Slot.evening]);
    expect(m.slotsOn('2026-12-15'), isEmpty);
  });

  test('영양제는 평소 먹는 약과 똑같이 센다: 먹을 약, 발자국, 도토리. 같은 때 안에서는 약이 먼저', () {
    final extra = med(1, [Slot.morning], kind: MedKind.supplement), pill = med(2, [Slot.morning]);
    final rescue = med(3, [], kind: MedKind.asNeeded);
    final d = AppData(
      meds: [extra, pill, rescue],
      logs: {
        today: {(2, Slot.morning): tookIt},
      },
    );
    expect(d.doses(today).map((x) => x.med.id), [2, 1]);
    expect((d.activeMeds.length, d.dailyMeds.single.id, d.supplements.single.id, d.rescueMeds.single.id), (2, 2, 1, 3));
    // 영양제를 안 먹었으면 그날은 다 먹은 날이 아니다.
    expect((d.allTaken(today), d.mark(today, today)), (false, DayMark.part));
    final all = AppData(
      meds: [extra, pill],
      logs: {
        today: {(1, Slot.morning): tookIt, (2, Slot.morning): tookIt},
      },
    );
    expect((all.allTaken(today), all.mark(today, today)), (true, DayMark.full));
    expect(extra.supply(today).text, '1월 20일까지 먹을 수 있어요 (30일분)');
  });

  group('언제까지 먹을 수 있는지', () {
    // today = 12월 22일 화요일
    test('마지막 날과, 하루치를 다 먹는 날의 수(일분)를 적는다', () {
      // 2정, 하루 1번: 오늘과 내일.
      final small = med(1, [Slot.morning], stock: 2).supply(today);
      expect((small.lastDay, small.doseDays, small.text), ('2026-12-23', 2, '12월 23일까지 먹을 수 있어요 (2일분)'));
      final two = med(1, [Slot.morning, Slot.evening], stock: 10).supply(today);
      expect((two.lastDay, two.days, two.low, two.text), ('2026-12-26', 5, true, '12월 26일 저녁까지 먹을 수 있어요 (5일분)'));
      // 주 단위로 줄여 적지 않는다. 연말을 넘어가도 맞다.
      final month = med(1, [Slot.morning], stock: 30).supply(today);
      expect((month.lastDay, month.low, month.text), ('2027-01-20', false, '1월 20일까지 먹을 수 있어요 (30일분)'));
      expect(med(1, [Slot.morning, Slot.evening], stock: 12).supply(today).low, isFalse);
      // 월말: 11월 28일부터 4정이면 12월 1일까지.
      expect(med(1, [Slot.morning], stock: 4, from: '2026-11-01').supply('2026-11-28').text, '12월 1일까지 먹을 수 있어요 (4일분)');
      expect(med(1, [Slot.morning], stock: 3, from: '2026-11-01').supply('2026-12-30').text, '1월 1일까지 먹을 수 있어요 (3일분)');
    });

    test('마지막 날에 하루치를 다 못 채우면 어느 때까지인지 적고 일분은 뺀다', () {
      // 3정, 하루 2번: 오늘 아침·저녁, 내일 아침.
      final s = med(1, [Slot.morning, Slot.evening], stock: 3).supply(today);
      expect((s.lastDay, s.lastSlot, s.doseDays, s.text), ('2026-12-23', Slot.morning, 1, '12월 23일 아침까지 먹을 수 있어요'));
      // 오늘 아침을 이미 먹었으면(남은 3정): 오늘 저녁, 내일 아침·저녁.
      final after = med(1, [Slot.morning, Slot.evening], stock: 3).supply(today, leftToday: [Slot.evening]);
      expect((after.lastDay, after.lastSlot, after.text), ('2026-12-23', Slot.evening, '12월 23일 저녁까지 먹을 수 있어요 (2일분)'));
      // 하루 3번에 5정: 내일 점심까지. 오늘 것도 못 채우면 오늘의 그때까지.
      final three = med(1, Slot.timedSlots, stock: 5).supply(today);
      expect(three.text, '12월 23일 점심까지 먹을 수 있어요');
      expect(med(1, Slot.timedSlots, stock: 1).supply(today).text, '12월 22일 아침까지 먹을 수 있어요');
      expect(med(1, [Slot.evening, Slot.morning], stock: 1).supply(today).lastSlot, Slot.morning); // 고른 순서와 상관없이
    });

    test('일분은 약을 먹는 날만 센다: 월·수·금 6번이면 6일분. 곧 떨어져요는 달력 날짜로 본다', () {
      final s = med(1, [Slot.morning], stock: 6, days: mwf).supply(today);
      // 수 금 / 월 수 금 / 월
      expect((s.lastDay, s.days, s.doseDays, s.text), ('2027-01-04', 14, 6, '1월 4일까지 먹을 수 있어요 (6일분)'));
      // 2번 남았으면 수, 금: 나흘 뒤에 떨어지므로 알린다. 3번이면 다음 월요일(이레)이라 아직 아니다.
      final two = med(1, [Slot.morning], stock: 2, days: mwf).supply(today);
      expect((two.lastDay, two.doseDays, two.days, two.low), ('2026-12-25', 2, 4, true));
      final three = med(1, [Slot.morning], stock: 3, days: mwf).supply(today);
      expect((three.lastDay, three.doseDays, three.days, three.low), ('2026-12-28', 3, 7, false));
    });

    test('오늘 이미 먹은 것은 다시 세지 않고, 시작 전인 약은 시작하는 날부터 센다', () {
      expect(
        med(1, [Slot.morning, Slot.evening], stock: 3).supply(today, leftToday: [Slot.evening]).lastDay,
        '2026-12-23',
      );
      // 오늘 것을 다 먹었으면 내일부터.
      expect(med(1, [Slot.morning], stock: 2).supply(today, leftToday: []).text, '12월 24일까지 먹을 수 있어요 (2일분)');
      final later = med(1, [Slot.morning], stock: 3, from: '2026-12-28').supply(today);
      expect((later.lastDay, later.doseDays, later.text), ('2026-12-30', 3, '12월 30일까지 먹을 수 있어요 (3일분)'));
      // 내일 시작.
      expect(med(1, [Slot.morning], stock: 2, from: '2026-12-23').supply(today).text, '12월 24일까지 먹을 수 있어요 (2일분)');
      // 지난 날에 시작한 약은 오늘부터.
      expect(med(1, [Slot.morning], stock: 2, from: '2026-12-01').supply(today).lastDay, '2026-12-23');
    });

    test('한 번 먹을 양도 안 남았으면 모자라다고 한다', () {
      final s = med(1, [Slot.morning], stock: 0.5, dose: 1.5).supply(today);
      expect((s.lastDay, s.low, s.text), (null, true, '남은 약이 모자라요'));
      expect(med(1, [Slot.morning], stock: 999).supply(today).text, '2년 넘게 남았어요');
    });

    test('반 알과 mL처럼 소수여도 맞다', () {
      // 반 알씩 하루 두 번 = 하루 1정. 5.5정이면 5일하고 한 번 더.
      final half = med(1, [Slot.morning, Slot.evening], stock: 5.5, dose: 0.5).supply(today);
      expect((half.lastDay, half.days, half.text), ('2026-12-27', 6, '12월 27일 아침까지 먹을 수 있어요'));
      expect(med(1, [Slot.morning], stock: 2, dose: 0.5).supply(today).text, '12월 25일까지 먹을 수 있어요 (4일분)');
      // 7.5 mL씩 30 mL면 4번.
      final ml = med(1, [Slot.morning], stock: 30, dose: 7.5).supply(today);
      expect((ml.days, ml.text), (4, '12월 25일까지 먹을 수 있어요 (4일분)'));
      // 남는 자투리(5 mL)는 한 번 양이 안 되므로 세지 않는다.
      expect(med(1, [Slot.morning], stock: 35, dose: 7.5).supply(today).doseDays, 4);
    });
  });

  test('앞날의 그때 먹을 것이 있는지는 언제까지 문구와 같은 계산이다', () {
    // 3정, 하루 2번: 오늘 아침·저녁, 내일 아침까지.
    final s = med(1, [Slot.morning, Slot.evening], stock: 3).supply(today);
    expect(s.text, '12월 23일 아침까지 먹을 수 있어요');
    expect((s.covers(today, Slot.evening), s.covers('2026-12-23', Slot.morning)), (true, true));
    expect((s.covers('2026-12-23', Slot.evening), s.covers('2026-12-24', Slot.morning)), (false, false));
    // 딱 떨어지면 그날은 끝까지, 다음 날부터 모자라다.
    final even = med(1, [Slot.morning, Slot.evening], stock: 4).supply(today);
    expect((even.covers('2026-12-23', Slot.evening), even.covers('2026-12-24', Slot.morning)), (true, false));
    expect(med(1, [Slot.morning], stock: 0).supply(today).covers(today, Slot.morning), isFalse);
    expect(med(1, [Slot.morning], stock: 999).supply(today).covers('2028-01-01', Slot.morning), isTrue);
  });

  group('먹는 요일 (월·수·금 약)', () {
    // 12월: 21 월, 22 화(today), 23 수, 25 금, 28 월
    final m = med(1, [Slot.morning], days: mwf);

    test('안 먹는 날은 먹을 약에서 빠지고 달력에 표시가 없다', () {
      final d = AppData(
        meds: [m],
        logs: {
          '2026-12-18': {(1, Slot.morning): tookIt},
        },
      );
      expect(d.doses('2026-12-21'), hasLength(1));
      expect(d.doses(today), isEmpty);
      expect(d.mark(today, today), DayMark.none);
      expect(d.mark('2026-12-19', today), DayMark.none); // 토요일
      expect(d.mark('2026-12-18', today), DayMark.full);
      expect(d.mark('2026-12-21', today), DayMark.missed);
      expect(m.perDayText, '월·수·금 · 하루 1번');
      expect(med(2, [Slot.morning]).perDayText, '하루 1번');
    });

    test('복용률과 도토리는 먹는 날만 센다', () {
      // 12월 1일~22일의 월·수·금은 9번(2 4 7 9 11 14 16 18 21).
      final d = AppData(
        meds: [m],
        logs: {
          for (final day in ['2026-12-02', '2026-12-04', '2026-12-07', '2026-12-18', '2026-12-21'])
            day: {(1, Slot.morning): tookIt},
        },
      );
      final stat = d.month(2026, 12, today);
      expect((stat.total, stat.taken, stat.percent, stat.acorns), (9, 5, 56, 5));
    });

    test('이어 모으기는 쉬는 날에 끊기지도 늘지도 않는다', () {
      AppData taken(List<String> days) => AppData(
        meds: [m],
        logs: {
          for (final day in days) day: {(1, Slot.morning): tookIt},
        },
      );
      // 금(18)·월(21)을 먹었다. 오늘(화)은 쉬는 날.
      expect(taken(['2026-12-18', '2026-12-21']).streak(today), 2);
      expect(taken(['2026-12-16', '2026-12-18', '2026-12-21']).streak(today), 3);
      // 금요일을 놓치면 거기서 끊긴다.
      expect(taken(['2026-12-16', '2026-12-21']).streak(today), 1);
      // 다음 먹는 날(수)에 먹으면 하나 는다.
      expect(taken(['2026-12-18', '2026-12-21', '2026-12-23']).streak('2026-12-23'), 3);
      // 처음 담은 날보다 앞으로는 세지 않는다.
      expect(
        taken([
          for (final i in [2, 4, 7, 9, 11, 14, 16, 18, 21]) '2026-12-${'$i'.padLeft(2, '0')}',
        ]).streak(today),
        9,
      );
    });

    test('알림은 먹는 요일에만 울린다', () {
      final p = planAlarms(
        AppData(
          meds: [
            m,
            med(2, [Slot.evening]),
          ],
        ),
        at(today, '10:00'),
      );
      final morning = [
        for (final a in p)
          if (a.slot == Slot.morning) a,
      ];
      expect(morning.map((a) => a.at.weekday).toSet(), mwf.toSet());
      expect(morning.every((a) => a.weekly), isTrue);
      expect(morning.first.at, at('2026-12-23', '09:00'));
      expect(p.where((a) => a.slot == Slot.evening), hasLength(7));
    });

    test('아직 시작하지 않은 약은 시작하는 날부터 울린다', () {
      final later = med(1, [Slot.morning], from: '2026-12-30');
      final p = planAlarms(AppData(meds: [later]), at(today, '10:00'));
      expect(p.map((a) => a.at).reduce((a, b) => a.isBefore(b) ? a : b), at('2026-12-30', '09:00'));
      expect(p.every((a) => !a.weekly), isTrue);
      expect(p.where((a) => a.at.weekday == DateTime.wednesday).map((a) => a.at).take(2), [
        at('2026-12-30', '09:00'),
        at('2027-01-06', '09:00'),
      ]);
      // 시작한 뒤에는 다시 매주 반복.
      expect(planAlarms(AppData(meds: [later]), at('2026-12-30', '10:00')).every((a) => a.weekly), isTrue);
    });
  });

  group('양과 단위', () {
    test('반 알은 말로, 나머지는 숫자로 보여 준다', () {
      expect(
        [doseLabel(5, '정'), doseLabel(10, '정'), doseLabel(15, '정'), doseLabel(25, '정')],
        ['반 알', '1정', '1알 반', '2알 반'],
      );
      expect([doseLabel(75, 'mL'), doseLabel(10, '캡슐'), doseLabel(20, '방울')], ['7.5mL', '1캡슐', '2방울']);
      expect(med(1, [Slot.morning], stock: 14.5).stockText, '14.5정');
      expect(med(1, [Slot.morning], stock: 14).stockText, '14정');
    });

    test('적은 숫자는 소수 한 자리까지만 받는다', () {
      expect([parseAmount('7.5'), parseAmount('30'), parseAmount(' 0.5 '), parseAmount('7.')], [75, 300, 5, 70]);
      expect([parseAmount(''), parseAmount('7.55'), parseAmount('-1'), parseAmount('반')], everyElement(isNull));
    });

    test('단위마다 고를 수 있는 양: 정은 반 알씩, mL는 0.1씩, 나머지는 하나씩', () {
      expect([doseFits(5, '정'), doseFits(15, '정'), doseFits(75, 'mL'), doseFits(10, '캡슐')], everyElement(isTrue));
      expect([
        doseFits(0, '정'),
        doseFits(7, '정'),
        doseFits(5, '캡슐'),
        doseFits(0, 'mL'),
        doseFits(15, '스푼'),
      ], everyElement(isFalse));
    });
  });

  group('비상약', () {
    const pill = Med(id: 9, kind: MedKind.asNeeded, name: '두통약', dose: 10, unit: '정', meal: '', stock: 80, gap: 4);
    RescueLog took(String day, String time, {int id = 1}) =>
        RescueLog(id: id, medId: 9, at: at(day, time), name: '두통약', dose: 10, unit: '정', used: 10);

    test('간격이 안 지났으면 사실만 알린다. 지났거나 간격이 없으면 아무 말도 없다', () {
      final d = AppData(meds: const [pill], rescues: [took(today, '10:00')]);
      expect(d.gapNotice(pill, at(today, '12:00')), '마지막으로 먹은 지 2시간 됐어요. 정한 간격은 4시간이에요');
      expect(d.gapNotice(pill, at(today, '12:10')), '마지막으로 먹은 지 2시간 10분 됐어요. 정한 간격은 4시간이에요');
      expect(d.gapNotice(pill, at(today, '10:25')), '마지막으로 먹은 지 25분 됐어요. 정한 간격은 4시간이에요');
      expect(d.gapNotice(pill, at(today, '14:00')), isNull);
      const none = Med(id: 9, kind: MedKind.asNeeded, name: '두통약', dose: 10, unit: '정', meal: '', stock: 80);
      expect(d.gapNotice(none, at(today, '10:05')), isNull);
      expect(const AppData(meds: [pill]).gapNotice(pill, at(today, '10:05')), isNull);
    });

    test('자정을 넘어도 맞다', () {
      final d = AppData(meds: const [pill], rescues: [took('2026-12-21', '23:30')]);
      expect(d.gapNotice(pill, at(today, '01:00')), '마지막으로 먹은 지 1시간 30분 됐어요. 정한 간격은 4시간이에요');
      expect(d.gapNotice(pill, at(today, '03:30')), isNull);
      expect(d.whenText(d.lastRescue(9)!, at(today, '01:00')), '어제 23:30');
      expect(d.whenText(at(today, '00:10'), at(today, '01:00')), '오늘 00:10');
      expect(d.whenText(at('2026-12-19', '09:05'), at(today, '01:00')), '12월 19일 09:05');
    });

    test('가장 나중에 먹은 때를 마지막으로 본다', () {
      final d = AppData(
        meds: const [pill],
        rescues: [took(today, '08:00'), took(today, '11:00', id: 2), took('2026-12-20', '22:00', id: 3)],
      );
      expect(d.lastRescue(9), at(today, '11:00'));
      expect(d.rescuesOn(today), hasLength(2));
    });

    test('세 번 먹을 양 이하로 남으면 곧 떨어진다', () {
      Med left(int stock, {int dose = 10}) =>
          Med(id: 9, kind: MedKind.asNeeded, name: '두통약', dose: dose, unit: '정', meal: '', stock: stock);
      expect([left(30).rescueLow, left(0).rescueLow, left(15, dose: 5).rescueLow], everyElement(isTrue));
      expect([left(40).rescueLow, left(20, dose: 5).rescueLow], everyElement(isFalse));
    });

    test('복용률, 도토리, 달력, 이어 모으기, 알림에 세지 않는다', () {
      final daily = med(1, [Slot.morning]);
      final logs = {
        '2026-12-21': {(1, Slot.morning): tookIt},
      };
      final plain = AppData(meds: [daily], logs: logs);
      final withRescue = AppData(
        meds: [daily, pill],
        logs: logs,
        rescues: [took('2026-12-21', '10:00'), took('2026-12-20', '10:00', id: 2), took(today, '08:00', id: 3)],
      );
      for (final day in ['2026-12-20', '2026-12-21', today]) {
        expect(withRescue.mark(day, today), plain.mark(day, today));
        expect(withRescue.doses(day).length, plain.doses(day).length);
      }
      final a = withRescue.month(2026, 12, today), b = plain.month(2026, 12, today);
      expect((a.total, a.taken, a.acorns), (b.total, b.taken, b.acorns));
      expect(withRescue.streak(today), plain.streak(today));
      expect(planAlarms(withRescue, at(today, '08:30')).length, planAlarms(plain, at(today, '08:30')).length);
      // 비상약만 있으면 먹을 약도, 알림도, 표시도 없다. 온보딩도 다시 나오지 않는다.
      const only = AppData(meds: [pill]);
      expect(only.doses(today), isEmpty);
      expect(planAlarms(only, at(today, '08:30')), isEmpty);
      expect((only.mark(today, today), only.streak(today), only.needsOnboarding), (DayMark.none, 0, false));
      expect(only.activeMeds, isEmpty);
      expect(only.rescueMeds.single.name, '두통약');
    });
  });

  group('알림 계획', () {
    final now = at(today, '10:00'); // 화요일
    final base = AppData(
      meds: [
        med(1, [Slot.morning, Slot.evening]),
        med(2, [Slot.evening]),
        med(3, [Slot.anytime]),
      ],
    );
    List<PlannedAlarm> of(List<PlannedAlarm> p, Slot slot) => [
      for (final a in p)
        if (a.slot == slot) a,
    ];

    test('요일과 시간대마다 매주 반복 하나씩: 앱을 안 열어도 끊기지 않는다', () {
      final p = planAlarms(base, now);
      expect(p, hasLength(14)); // 아침 7 + 저녁 7. 점심과 편할 때는 없다
      expect(p.every((a) => a.weekly), isTrue);
      expect(p.map((a) => a.id).toSet(), hasLength(14));
      final evening = of(p, Slot.evening), morning = of(p, Slot.morning);
      expect(
        (evening.first.at, evening.first.title, evening.first.body),
        (at(today, '18:00'), '저녁 약 드실 시간이에요', '약1, 약2'),
      );
      expect(evening.map((a) => a.at.weekday).toSet(), hasLength(7));
      // 오늘 아침은 이미 지났으니 다음 주 화요일부터.
      expect((morning.first.at, morning.first.body), (at('2026-12-29', '09:00'), '약1'));
      expect(morning.last.at, at('2026-12-28', '09:00'));
    });

    test('매주 반복 알림을 누르면 가장 가까운 지난 차례의 날로 본다', () {
      final payload = of(planAlarms(base, now), Slot.evening).first.payload;
      expect(parsePayload(payload, at(today, '18:05')), (day: today, slot: Slot.evening));
      expect(parsePayload(payload, at('2026-12-23', '01:00')), (day: today, slot: Slot.evening));
      expect(parsePayload(payload, at('2026-12-29', '17:59')), (day: today, slot: Slot.evening));
      expect(parsePayload(payload, at('2026-12-29', '18:00')), (day: '2026-12-29', slot: Slot.evening));
      expect(parsePayload(payload, at('2027-01-12', '20:00')), (day: '2027-01-12', slot: Slot.evening));
      expect(parsePayload('2026-12-22|lunch|0|1|exact', now), (day: today, slot: Slot.lunch));
      expect(parsePayload('엉뚱한 글', now), isNull);
    });

    test('미리 다 먹은 시간대는 오늘만 빠지고 다음 주부터 다시 울린다', () {
      final d = AppData(
        meds: base.meds,
        logs: {
          today: {(1, Slot.evening): tookIt, (2, Slot.evening): tookIt},
        },
      );
      final p = planAlarms(d, now), evening = of(p, Slot.evening);
      expect(evening.where((a) => a.day == today), isEmpty);
      final tuesdays = evening.where((a) => a.at.weekday == DateTime.tuesday).toList();
      expect(tuesdays.every((a) => !a.weekly), isTrue);
      expect(tuesdays.map((a) => a.at).take(2), [at('2026-12-29', '18:00'), at('2027-01-05', '18:00')]);
      expect(tuesdays, hasLength(8));
      expect(evening.where((a) => a.weekly), hasLength(6));
      expect(of(p, Slot.morning).every((a) => a.weekly), isTrue);
    });

    test('일부만 먹었으면 남은 약만 오늘 한 번 알린다', () {
      final d = AppData(
        meds: base.meds,
        logs: {
          today: {(1, Slot.evening): tookIt},
        },
      );
      final first = of(planAlarms(d, now), Slot.evening).firstWhere((a) => a.day == today);
      expect((first.weekly, first.at, first.body), (false, at(today, '18:00'), '약2'));
      // 그 시간이 지나면 다시 매주 반복으로 돌아온다.
      final later = of(planAlarms(d, at(today, '18:01')), Slot.evening);
      expect(later.every((a) => a.weekly), isTrue);
      expect(later.map((a) => a.at), contains(at('2026-12-29', '18:00')));
    });

    test('영양제: 영양제만 있으면 "영양제 드실 시간", 섞여 있으면 "약과 영양제". 이름을 숨기면 종류도 숨긴다', () {
      final pill = med(1, [Slot.morning, Slot.evening]);
      final extra = med(2, [Slot.morning, Slot.lunch], kind: MedKind.supplement);
      String title(AppData d, Slot slot) => planAlarms(d, now).firstWhere((a) => a.slot == slot).title;
      final d = AppData(meds: [extra, pill]);
      expect(title(d, Slot.morning), '아침 약과 영양제 드실 시간이에요');
      expect(title(d, Slot.lunch), '점심 영양제 드실 시간이에요');
      expect(title(d, Slot.evening), '저녁 약 드실 시간이에요');
      // 알림 글의 이름도 약 먼저.
      expect(planAlarms(d, now).firstWhere((a) => a.slot == Slot.morning).body, '약1, 약2');
      final hidden = AppData(meds: [extra, pill], hideNames: true);
      for (final slot in Slot.timedSlots) {
        expect(title(hidden, slot), '약 드실 시간이에요');
      }
      expect(planAlarms(hidden, now).every((a) => a.body == null), isTrue);
    });

    test('이름 숨기기와 알림 끄기', () {
      final hidden = planAlarms(AppData(meds: base.meds, hideNames: true), now).first;
      expect((hidden.title, hidden.body), ('약 드실 시간이에요', null));
      expect(planAlarms(AppData(meds: base.meds, alarm: false), now), isEmpty);
    });

    test('미룬 알림은 30분 뒤 한 번, 두 번 미루면 버튼이 없다', () {
      AppData snoozed(int n) =>
          AppData(meds: base.meds, snoozes: {(today, Slot.morning): Snooze(n, now.add(Snooze.delay))});
      final one = planAlarms(snoozed(1), now).last;
      expect((one.slot, one.at, one.canSnooze, one.weekly), (Slot.morning, at(today, '10:30'), true, false));
      expect(planAlarms(snoozed(2), now).last.canSnooze, isFalse);
    });
  });
}
