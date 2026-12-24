import 'package:material_ui/material_ui.dart';

import 'dose_row.dart';
import 'med_form.dart';
import 'model.dart';
import 'refill.dart';
import 'rescue_sheet.dart';
import 'store.dart';
import 'theme.dart';
import 'widgets.dart';

/// 01 오늘 / 10 다 먹었을 때 / 11 약이 없을 때
class TodayPage extends StatelessWidget {
  const TodayPage({super.key, required this.day, required this.onDay});
  final String day;
  final ValueChanged<String> onDay;

  @override
  Widget build(BuildContext context) {
    final store = StoreScope.of(context), data = store.data, s = Sz.of(context);
    final today = store.today, isToday = day == today;
    final date = '${shortDate(day)} ${weekdayOf(day)}요일';

    // 비상약만 있어도 오늘 화면을 쓴다. 약이 하나도 없을 때만 빈 바구니.
    if (data.activeMeds.isEmpty && data.rescueMeds.isEmpty && data.rescues.isEmpty) {
      return _Empty(date: '${shortDate(today)} ${weekdayOf(today)}요일');
    }
    final rescues = data.rescuesOn(day);

    final doses = data.doses(day);
    final taken = doses.where((d) => d.taken).length;
    final future = day.compareTo(today) > 0;
    final full = data.allTaken(day);

    final groups = [
      for (final slot in Slot.values)
        if (doses.any((d) => d.slot == slot))
          (
            slot: slot,
            items: [
              for (final d in doses)
                if (d.slot == slot) d,
            ],
          ),
    ];
    bool pending(({Slot slot, List<Dose> items}) g) => g.items.any((d) => d.pending);
    // 안 먹은 시간대가 위로, 다 챙긴 시간대는 아래로.
    final sorted = [...groups.where(pending), ...groups.where((g) => !pending(g))];
    final next = isToday && sorted.isNotEmpty && pending(sorted.first) ? sorted.first.slot : null;

    return CapPage(
      above: isToday
          ? '오늘의 약'
          : future
          ? '먹을 약 · 예정'
          : '그날의 약',
      title: date,
      // 가장 긴 날짜 기준으로 버튼 자리를 정해, 날짜에 따라 오르내리지 않게 한다.
      longestTitle: '12월 27일 일요일',
      actions: [
        // 비상약은 오늘에만 기록한다. 지난 날이나 앞날을 볼 때는 숨기되, 자리는 남겨 두어 머리글 높이가 그대로다.
        Visibility(
          visible: isToday,
          maintainSize: true,
          maintainAnimation: true,
          maintainState: true,
          child: HeaderButton(
            '비상약 복용',
            label: '비상약 먹은 것 기록하기',
            icon: const KitIcon(size: 16),
            color: C.violet,
            fill: C.violetSoft,
            onTap: () => showRescueSheet(context),
          ),
        ),
      ],
      card: SoftCard(
        radius: 22,
        padding: const EdgeInsets.all(10),
        child: Row(
          children: [
            Squirrel(full ? 'celebrate' : 'basket', size: s.squirrel, label: full ? '만세하는 다람쥐' : '바구니를 든 다람쥐'),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    future
                        ? (doses.isEmpty ? '이날은 드실 약이 없어요' : '이날 먹을 약은 ${doses.length}번이에요')
                        : doses.isEmpty
                        ? (data.activeMeds.isEmpty
                              ? '평소 먹는 약과 영양제는 없어요'
                              : isToday
                              ? '오늘은 드실 약이 없어요'
                              : '드실 약이 없는 날이에요')
                        : full
                        ? '도토리 1개를 얻었어요!'
                        : '${isToday ? '오늘' : '이날'} $taken / ${doses.length}번 먹었어요',
                    style: ts(s.card, weight: bold),
                  ),
                  // 하루 8번이 넘으면 발자국 대신 숫자만.
                  if (!future && doses.isNotEmpty && doses.length <= 8) ...[
                    const SizedBox(height: 6),
                    _Paws(taken: taken, total: doses.length),
                  ],
                ],
              ),
            ),
          ],
        ),
      ),
      children: [
        const SizedBox(height: 14),
        _Week(day: day, onDay: onDay),
        if (rescues.isNotEmpty) ...[
          SectionTitle('${isToday ? '오늘' : '이날'} 먹은 비상약'),
          for (final r in rescues) RescueRow(r, key: ValueKey(('rescue', r.id))),
        ],
        // 비상약만 있을 때: 화면이 비어 보이지 않게, 평소 약을 넣는 곳을 알려 준다.
        if (data.activeMeds.isEmpty && !future) ...[
          const SizedBox(height: 28),
          Text(
            '평소 먹는 약과 영양제는\n아래 "약통"에서 추가할 수 있어요',
            textAlign: TextAlign.center,
            style: ts(s.big ? 17 : 14, color: C.sub, height: 1.5),
          ),
        ],
        // 남은 약까지만 먹는 약을 다 먹었으면, 지난 약으로 옮기거나 채울 수 있게 남겨 둔다(저절로 옮기지 않는다).
        if (isToday)
          for (final m in data.finishedMeds)
            Padding(
              key: ValueKey(('done', m.id)),
              padding: const EdgeInsets.only(top: 11),
              child: SoftCard(
                padding: const EdgeInsets.fromLTRB(14, 8, 12, 4),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        PillBadge(done: true, supplement: m.supplement),
                        const SizedBox(width: 12),
                        Expanded(
                          child: TakenInfo(name: m.name, desc: '다 드셨어요'),
                        ),
                      ],
                    ),
                    DoneActions(m),
                  ],
                ),
              ),
            ),
        for (final g in sorted) ...[
          SectionTitle(g.slot.label, note: '${data.slotText(g.slot)}${g.slot == next ? ' · 다음 복용' : ''}'),
          for (final d in g.items)
            if (future)
              // 앞날은 보기만 한다. 복용, 건너뛰기 버튼이 없다.
              PlannedRow(
                d,
                key: ValueKey(('planned', day, d.med.id, d.slot)),
                desc: '${d.med.supplement ? '영양제 · ' : ''}${d.med.perDayText} · ${d.med.doseText} · ${d.med.meal}',
                short: !d.med.finite && !data.supply(d.med, today).covers(day, d.slot),
              )
            else
              DoseRow(day, d, key: ValueKey((day, d.med.id, d.slot))),
        ],
      ],
    );
  }
}

class _Paws extends StatelessWidget {
  const _Paws({required this.taken, required this.total});
  final int taken, total;

  @override
  Widget build(BuildContext context) {
    final still = MediaQuery.disableAnimationsOf(context);
    Widget pop(bool on, Widget child) => AnimatedSwitcher(
      duration: still ? Duration.zero : const Duration(milliseconds: 450),
      switchInCurve: Curves.easeOutBack,
      transitionBuilder: (c, a) => ScaleTransition(scale: a, child: c),
      child: KeyedSubtree(key: ValueKey(on), child: child),
    );
    return ExcludeSemantics(
      child: FittedBox(
        fit: BoxFit.scaleDown,
        alignment: Alignment.centerLeft,
        child: Row(
          children: [
            for (var i = 0; i < total; i++)
              Padding(
                padding: const EdgeInsets.only(right: 3),
                child: pop(i < taken, Paw(on: i < taken)),
              ),
            const SizedBox(width: 3),
            pop(taken == total, Acorn(size: 31, on: taken == total)),
          ],
        ),
      ),
    );
  }
}

class _Week extends StatelessWidget {
  const _Week({required this.day, required this.onDay});
  final String day;
  final ValueChanged<String> onDay;

  @override
  Widget build(BuildContext context) {
    final store = StoreScope.of(context), s = Sz.of(context);
    final monday = addDays(day, 1 - dayDate(day).weekday);
    return MediaQuery.withClampedTextScaling(
      maxScaleFactor: 1.3,
      child: Row(
        children: [
          for (var i = 0; i < 7; i++)
            Expanded(
              child: Builder(
                builder: (context) {
                  final k = addDays(monday, i), on = k == day;
                  final mark = store.data.mark(k, store.today);
                  return Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 3),
                    child: Tap(
                      min: 0,
                      selected: on,
                      label: '${shortDate(k)} ${weekdays[i]}요일 ${markLabel(mark)}',
                      onTap: () => onDay(k),
                      child: Container(
                        constraints: const BoxConstraints(minHeight: 60),
                        padding: const EdgeInsets.symmetric(vertical: 5),
                        decoration: BoxDecoration(
                          color: on ? C.chestnut : Colors.white,
                          borderRadius: BorderRadius.circular(14),
                        ),
                        child: Column(
                          children: [
                            Text(weekdays[i], style: ts(s.big ? 14 : 11, color: on ? C.kernel : C.sub, height: 1.2)),
                            Text(
                              '${dayDate(k).day}',
                              style: ts(s.big ? 18 : 15, color: on ? Colors.white : C.text, weight: bold, height: 1.3),
                            ),
                            SizedBox(
                              height: 15,
                              width: double.infinity,
                              child: Center(child: MarkIcon(mark, size: 14, onDark: on)),
                            ),
                          ],
                        ),
                      ),
                    ),
                  );
                },
              ),
            ),
        ],
      ),
    );
  }
}

String markLabel(DayMark m) => switch (m) {
  DayMark.none => '',
  DayMark.full => '모두 복용',
  DayMark.part => '일부',
  DayMark.missed => '놓침',
};

/// 달력 표시: 도토리 / 노랑 / 빨강.
class MarkIcon extends StatelessWidget {
  const MarkIcon(this.mark, {super.key, required this.size, this.onDark = false});
  final DayMark mark;
  final double size;
  final bool onDark;

  @override
  Widget build(BuildContext context) => switch (mark) {
    DayMark.none => const SizedBox.shrink(),
    DayMark.full when onDark => Container(
      decoration: const BoxDecoration(color: C.kernel, shape: BoxShape.circle),
      child: Acorn(size: size),
    ),
    DayMark.full => Acorn(size: size),
    DayMark.part => const Dot(C.yellow),
    DayMark.missed => const Dot(C.red),
  };
}

class _Empty extends StatelessWidget {
  const _Empty({required this.date});
  final String date;

  @override
  Widget build(BuildContext context) {
    final s = Sz.of(context);
    return CapPage(
      above: '오늘의 약',
      title: date,
      children: [
        const SizedBox(height: 26),
        const Center(child: Squirrel('basket', size: 210, label: '빈 바구니를 든 다람쥐')),
        const SizedBox(height: 20),
        Text(
          '바구니가 비어 있어요',
          textAlign: TextAlign.center,
          style: ts(s.hero, weight: bold),
        ),
        const SizedBox(height: 8),
        Text(
          '드시는 약과 영양제를 담아 주시면\n시간 맞춰 챙겨 드릴게요',
          textAlign: TextAlign.center,
          style: ts(s.big ? 19 : 15, color: C.sub, height: 1.6),
        ),
        const SizedBox(height: 24),
        WideButton('+ 첫 약 담기', onTap: () => MedForm.open(context)),
      ],
    );
  }
}
