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
      dose: 1,
      unit: '정',
      meal: '식후',
      stock: 30,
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

  group('알림 계획', () {
    final now = at(today, '10:00');
    final base = AppData(
      meds: [
        med(1, [Slot.morning, Slot.evening]),
        med(2, [Slot.evening]),
        med(3, [Slot.anytime]),
      ],
    );

    test('같은 시간대는 하나로 묶고, 지난 시간과 편할 때는 울리지 않는다', () {
      final p = planAlarms(base, now, days: 2);
      expect(p.map((a) => (a.day, a.slot, a.body)), [
        (today, Slot.evening, '약1, 약2'),
        ('2026-12-23', Slot.morning, '약1'),
        ('2026-12-23', Slot.evening, '약1, 약2'),
      ]);
      expect(p.first.at, at(today, '18:00'));
      expect(p.first.title, '저녁 약 드실 시간이에요');
      expect(p.map((a) => a.id).toSet().length, 3);
      expect(parsePayload(p.first.payload), (day: today, slot: Slot.evening));
    });

    test('미리 다 먹었으면 오늘 알림은 오지 않는다', () {
      final d = AppData(
        meds: base.meds,
        logs: {
          today: {(1, Slot.evening): tookIt, (2, Slot.evening): tookIt},
        },
      );
      expect(planAlarms(d, now, days: 1), isEmpty);
      expect(planAlarms(d, now, days: 2), hasLength(2));
    });

    test('이름 숨기기와 알림 끄기', () {
      final hidden = planAlarms(AppData(meds: base.meds, hideNames: true), now, days: 1).single;
      expect((hidden.title, hidden.body), ('약 드실 시간이에요', null));
      expect(planAlarms(AppData(meds: base.meds, alarm: false), now, days: 2), isEmpty);
    });

    test('미룬 알림은 30분 뒤 한 번, 두 번 미루면 버튼이 없다', () {
      AppData snoozed(int n) =>
          AppData(meds: base.meds, snoozes: {(today, Slot.morning): Snooze(n, now.add(Snooze.delay))});
      final one = planAlarms(snoozed(1), now, days: 1).last;
      expect((one.slot, one.at, one.canSnooze), (Slot.morning, at(today, '10:30'), true));
      expect(planAlarms(snoozed(2), now, days: 1).last.canSnooze, isFalse);
    });
  });
}
