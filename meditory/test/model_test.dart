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

  test('며칠치와 곧 떨어져요', () {
    final m = med(1, [Slot.morning, Slot.evening], stock: 11);
    expect((m.daysLeft, m.low), (5, true));
    expect(med(1, [Slot.morning, Slot.evening], stock: 12).low, isFalse);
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

    test('며칠치와 곧 떨어져요는 소수에서도 맞다', () {
      // 반 알씩 하루 두 번 = 하루 1정.
      final half = med(1, [Slot.morning, Slot.evening], stock: 5.5, dose: 0.5);
      expect((half.daysLeft, half.low), (5, true));
      expect(med(1, [Slot.morning, Slot.evening], stock: 6, dose: 0.5).low, isFalse);
      // 남은 양이 한 번 먹는 양보다 적으면 0일치.
      expect(med(1, [Slot.morning], stock: 0.5, dose: 1.5).daysLeft, 0);
      expect(med(1, [Slot.morning], stock: 30, dose: 7.5).daysLeft, 4);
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
