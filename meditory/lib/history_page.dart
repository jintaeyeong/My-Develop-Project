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

  @override
  Widget build(BuildContext context) {
    final store = StoreScope.of(context), data = store.data, s = Sz.of(context);
    final today = store.today, t = dayDate(today);
    final month = _month ?? DateTime(t.year, t.month);
    final isThis = month.year == t.year && month.month == t.month;
    final stat = data.month(month.year, month.month, today);
    final streak = data.streak(today);
    void go(int n) => setState(() {
      _month = DateTime(month.year, month.month + n);
      _picked = null;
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
    final picked = _picked;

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
              _calendar(context, store, month, today),
              const SizedBox(height: 8),
              Wrap(
                alignment: WrapAlignment.center,
                spacing: 14,
                runSpacing: 4,
                children: [
                  for (final (icon, text) in const [
                    (Acorn(size: 16), '모두 복용'),
                    (Dot(C.yellow), '일부'),
                    (Dot(C.red), '놓침'),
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

  Widget _calendar(BuildContext context, Store store, DateTime month, String today) {
    final s = Sz.of(context);
    final count = DateTime(month.year, month.month + 1, 0).day;
    final lead = month.weekday % 7; // 일요일부터
    final cells = <Widget>[
      for (final w in const ['일', '월', '화', '수', '목', '금', '토'])
        Center(
          child: Text(w, style: ts(s.big ? 14 : 11, color: w == '일' ? C.red : C.sub)),
        ),
      for (var i = 0; i < lead; i++) const SizedBox.shrink(),
      for (var d = 1; d <= count; d++) _cell(store, s, dayKey(DateTime(month.year, month.month, d)), d, today),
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

  Widget _cell(Store store, Sz s, String day, int d, String today) {
    final mark = store.data.mark(day, today), on = day == _picked, future = day.compareTo(today) > 0;
    return Tap(
      min: 0,
      selected: on,
      label: '${shortDate(day)} ${markLabel(mark)}',
      onTap: () => setState(() => _picked = day),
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
            SizedBox(height: 23, child: Center(child: MarkIcon(mark, size: 23))),
          ],
        ),
      ),
    );
  }

  List<Widget> _detail(BuildContext context, Store store, String day, String today) {
    final s = Sz.of(context);
    final future = day.compareTo(today) > 0;
    final doses = future ? const <Dose>[] : store.data.doses(day);
    return [
      Padding(
        padding: const EdgeInsets.only(top: 18, bottom: 8),
        child: Wrap(
          alignment: WrapAlignment.spaceBetween,
          crossAxisAlignment: WrapCrossAlignment.center,
          spacing: 8,
          children: [
            Text('${dayDate(day).year}년 ${shortDate(day)} ${weekdayOf(day)}요일', style: ts(s.section, weight: bold)),
            if (doses.isNotEmpty)
              Text(
                '${doses.where((d) => d.taken).length} / ${doses.length} 복용',
                style: ts(s.button, color: C.chestnut, weight: FontWeight.w500),
              ),
          ],
        ),
      ),
      if (doses.isEmpty)
        Padding(
          padding: const EdgeInsets.symmetric(vertical: 24),
          child: Text(
            future ? '아직 오지 않은 날이에요' : '먹을 약이 없던 날이에요',
            textAlign: TextAlign.center,
            style: ts(s.body, color: C.sub),
          ),
        ),
      for (final d in doses) DoseRow(day, d, key: ValueKey((day, d.med.id, d.slot))),
    ];
  }
}
