import 'package:material_ui/material_ui.dart';

import 'dose_row.dart';
import 'model.dart';
import 'store.dart';
import 'theme.dart';
import 'today_page.dart';
import 'widgets.dart';

/// 05 기록
class HistoryPage extends StatefulWidget {
  const HistoryPage({super.key});

  @override
  State<HistoryPage> createState() => _HistoryPageState();
}

class _HistoryPageState extends State<HistoryPage> {
  DateTime? _month;
  String? _picked;

  /// 기록 탭을 막 열었을 때는 오늘을 골라 둔다. 자정이 지나면 새 오늘을 따라간다.
  /// 다른 날을 직접 고르거나 달을 넘기면 따라가지 않는다.
  bool _followToday = true;

  @override
  Widget build(BuildContext context) {
    final store = StoreScope.of(context), data = store.data, s = Sz.of(context);
    final today = store.today, t = dayDate(today);
    final month = _month ?? DateTime(t.year, t.month);
    final isThis = month.year == t.year && month.month == t.month;
    final stat = data.month(month.year, month.month, today);
    final streak = data.streak(today);
    // 비상약을 쓰는 사람에게만 보라색 표시를 보여 준다.
    final showRescue = data.rescueMeds.isNotEmpty || data.rescues.isNotEmpty;
    final rescueCount = data.rescues.where((r) => r.at.year == month.year && r.at.month == month.month).length;
    void go(int n) => setState(() {
      _month = DateTime(month.year, month.month + n);
      _picked = null;
      _followToday = false;
    });
    Widget arrow(IconData icon, String label, int n) => Tap(
      label: label,
      onTap: () => go(n),
      child: CircleAvatar(
        radius: 17,
        backgroundColor: C.kernel,
        child: Icon(icon, color: C.chestnut),
      ),
    );
    final picked = _followToday ? today : _picked;

    return CapPage(
      title: '복용 기록',
      card: SoftCard(
        radius: 22,
        padding: const EdgeInsets.all(10),
        child: Row(
          children: [
            Squirrel('basket', size: s.squirrel, label: '바구니를 든 다람쥐'),
            const SizedBox(width: 12),
            Expanded(
              child: Wrap(
                alignment: WrapAlignment.spaceBetween,
                crossAxisAlignment: WrapCrossAlignment.center,
                spacing: 8,
                runSpacing: 6,
                children: [
                  Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text('${isThis ? '이번 달' : '${month.month}월'} 도토리', style: ts(s.desc, color: C.sub)),
                      Text('${stat.acorns}개', style: ts(s.number, weight: bold, height: 1.25)),
                      if (isThis)
                        Text(streak > 0 ? '$streak일째 이어 모으는 중' : '오늘부터 모아 봐요', style: ts(s.desc, color: C.sub)),
                    ],
                  ),
                  Column(
                    crossAxisAlignment: CrossAxisAlignment.end,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Container(
                        padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 5),
                        decoration: BoxDecoration(color: C.kernel, borderRadius: BorderRadius.circular(99)),
                        child: Text.rich(
                          TextSpan(
                            style: ts(s.big ? 15 : 12, color: C.chestnut),
                            children: [
                              const TextSpan(text: '복용률  '),
                              TextSpan(
                                text: stat.percent == null ? '-' : '${stat.percent}%',
                                style: const TextStyle(fontWeight: bold),
                              ),
                            ],
                          ),
                        ),
                      ),
                      if (showRescue)
                        Container(
                          margin: const EdgeInsets.only(top: 6),
                          padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 5),
                          decoration: BoxDecoration(color: C.violetSoft, borderRadius: BorderRadius.circular(99)),
                          child: Text.rich(
                            TextSpan(
                              style: ts(s.big ? 15 : 12, color: C.violet),
                              children: [
                                const TextSpan(text: '비상약  '),
                                TextSpan(
                                  text: '$rescueCount번',
                                  style: const TextStyle(fontWeight: bold),
                                ),
                              ],
                            ),
                          ),
                        ),
                    ],
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
      children: [
        const SizedBox(height: 14),
        SoftCard(
          padding: const EdgeInsets.fromLTRB(8, 12, 8, 12),
          child: Column(
            children: [
              Row(
                children: [
                  arrow(Icons.chevron_left, '지난달', -1),
                  Expanded(
                    child: Semantics(
                      header: true,
                      child: Text(
                        '${month.year}년 ${month.month}월',
                        textAlign: TextAlign.center,
                        style: ts(s.big ? 22 : 18, weight: bold),
                      ),
                    ),
                  ),
                  arrow(Icons.chevron_right, '다음 달', 1),
                ],
              ),
              const SizedBox(height: 4),
              _calendar(context, store, month, today, picked),
              const SizedBox(height: 8),
              Wrap(
                alignment: WrapAlignment.center,
                spacing: 14,
                runSpacing: 4,
                children: [
                  for (final (icon, text) in [
                    (const Acorn(size: 16), '모두 복용'),
                    (const Dot(C.yellow), '일부'),
                    (const Dot(C.red), '놓침'),
                    if (showRescue) (const Dot(C.violet), '비상약'),
                  ])
                    Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        icon,
                        const SizedBox(width: 4),
                        Text(text, style: ts(s.big ? 15 : 12, color: C.sub)),
                      ],
                    ),
                ],
              ),
            ],
          ),
        ),
        if (picked != null) ..._detail(context, store, picked, today),
      ],
    );
  }

  Widget _calendar(BuildContext context, Store store, DateTime month, String today, String? picked) {
    final s = Sz.of(context);
    final count = DateTime(month.year, month.month + 1, 0).day;
    final lead = month.weekday % 7; // 일요일부터
    final cells = <Widget>[
      for (final w in const ['일', '월', '화', '수', '목', '금', '토'])
        Center(
          child: Text(w, style: ts(s.big ? 14 : 11, color: w == '일' ? C.red : C.sub)),
        ),
      for (var i = 0; i < lead; i++) const SizedBox.shrink(),
      for (var d = 1; d <= count; d++) _cell(store, s, dayKey(DateTime(month.year, month.month, d)), d, today, picked),
    ];
    while (cells.length % 7 != 0) {
      cells.add(const SizedBox.shrink());
    }
    return MediaQuery.withClampedTextScaling(
      maxScaleFactor: 1.3,
      child: Column(
        children: [
          for (var i = 0; i < cells.length; i += 7)
            Padding(
              padding: const EdgeInsets.only(bottom: 4),
              child: Row(children: [for (final c in cells.sublist(i, i + 7)) Expanded(child: c)]),
            ),
        ],
      ),
    );
  }

  Widget _cell(Store store, Sz s, String day, int d, String today, String? picked) {
    final mark = store.data.mark(day, today), on = day == picked, future = day.compareTo(today) > 0;
    final rescued = store.data.rescues.any((r) => r.day == day);
    return Tap(
      min: 0,
      selected: on,
      label: '${shortDate(day)} ${markLabel(mark)}${rescued ? ' 비상약' : ''}',
      onTap: () => setState(() {
        _picked = day;
        _followToday = day == today;
      }),
      child: Container(
        width: double.infinity,
        constraints: BoxConstraints(minHeight: s.big ? 54 : 48),
        margin: const EdgeInsets.symmetric(horizontal: 2),
        decoration: BoxDecoration(
          color: on ? C.kernel : null,
          borderRadius: BorderRadius.circular(12),
          border: day == today ? Border.all(color: C.acorn, width: 1.5) : null,
        ),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Text(
              '$d',
              softWrap: false,
              style: ts(
                s.big ? 16 : 13,
                color: future ? C.faint : C.text,
                weight: on ? bold : FontWeight.w400,
                height: 1.2,
              ),
            ),
            SizedBox(
              height: 23,
              child: Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  MarkIcon(mark, size: rescued ? 19 : 23),
                  // 비상약을 먹은 날은 보라 점을 하나 더 찍는다.
                  if (rescued) const Padding(padding: EdgeInsets.only(left: 2), child: Dot(C.violet, size: 7)),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  List<Widget> _detail(BuildContext context, Store store, String day, String today) {
    final s = Sz.of(context), data = store.data;
    final future = day.compareTo(today) > 0;
    // 앞날은 지금 설정(먹는 요일, 시작하는 날)으로 그때그때 계산해 보여 준다. 미리 저장해 두지 않는다.
    final doses = data.doses(day);
    final rescues = data.rescuesOn(day);
    final date = '${dayDate(day).year}년 ${shortDate(day)} ${weekdayOf(day)}요일';
    return [
      Padding(
        padding: const EdgeInsets.only(top: 18, bottom: 8),
        child: Wrap(
          alignment: WrapAlignment.spaceBetween,
          crossAxisAlignment: WrapCrossAlignment.center,
          spacing: 8,
          runSpacing: 4,
          children: [
            Text(future ? '$date에 먹을 약' : date, style: ts(s.section, weight: bold)),
            if (future)
              const PlannedBadge()
            else if (doses.isNotEmpty)
              Text(
                '${doses.where((d) => d.taken).length} / ${doses.length} 복용',
                style: ts(s.button, color: C.chestnut, weight: FontWeight.w500),
              ),
          ],
        ),
      ),
      if (doses.isEmpty && rescues.isEmpty)
        Padding(
          padding: const EdgeInsets.symmetric(vertical: 24),
          child: Text(
            future
                ? '이날은 드실 약이 없어요'
                : day != today
                ? '드실 약이 없는 날이에요'
                : data.activeMeds.isEmpty
                ? '아직 담은 약이 없어요'
                : '오늘은 드실 약이 없어요',
            textAlign: TextAlign.center,
            style: ts(s.body, color: C.sub),
          ),
        ),
      for (final d in doses)
        if (future)
          // 먹는 때 순서(아침, 점심, 저녁, 편할 때)로, 보기만 한다.
          PlannedRow(
            d,
            key: ValueKey(('planned', day, d.med.id, d.slot)),
            desc: '${d.slot.label} ${data.slotText(d.slot)} · ${d.med.doseText}',
            short: !d.med.finite && !data.supply(d.med, today).covers(day, d.slot),
          )
        else
          DoseRow(day, d, key: ValueKey((day, d.med.id, d.slot)), showSlot: true),
      if (rescues.isNotEmpty) ...[
        const SectionTitle('비상약'),
        for (final r in rescues) RescueRow(r, key: ValueKey(('rescue', r.id))),
      ],
    ];
  }
}
