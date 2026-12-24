import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import 'med_form.dart';
import 'model.dart';
import 'past_meds.dart';
import 'refill.dart';
import 'store.dart';
import 'theme.dart';
import 'widgets.dart';

/// 06 내 약
class MedsPage extends StatelessWidget {
  const MedsPage({super.key});

  @override
  Widget build(BuildContext context) {
    final data = StoreScope.of(context).data;
    final past = data.pastMeds.length;
    final meds = data.dailyMeds, supplements = data.supplements, rescues = data.rescueMeds;
    return CapPage(
      title: '내 약통',
      below: '약이 떨어지기 전에 미리 알려 드려요',
      // 그만 먹는 약을 모아 둔 곳. 없으면 숨기되 자리는 남겨 머리글 높이가 그대로다.
      actions: [
        Visibility(
          visible: past > 0,
          maintainSize: true,
          maintainAnimation: true,
          maintainState: true,
          child: HeaderButton(
            '지난 약 $past개',
            label: '지난 약 $past개 보기',
            icon: const Icon(Icons.inventory_2_outlined, size: 17, color: C.chestnut),
            color: C.chestnut,
            fill: C.kernel,
            onTap: () => Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => const PastMedsPage())),
          ),
        ),
      ],
      children: [
        // 묶음마다 제목과 추가 버튼을 둔다. 버튼은 그 묶음의 종류가 골라진 약 추가를 연다.
        const SectionTitle('평소 먹는 약'),
        for (final m in meds) _MedCard(m, key: ValueKey(m.id)),
        _AddButton('+ 평소 먹는 약 추가', color: C.chestnut, onTap: () => MedForm.open(context)),
        const SizedBox(height: 14),
        const SectionTitle('영양제'),
        for (final m in supplements) _MedCard(m, key: ValueKey(m.id)),
        _AddButton('+ 영양제 추가', color: C.olive, onTap: () => MedForm.open(context, null, MedKind.supplement)),
        const SizedBox(height: 14),
        const SectionTitle('비상약', note: '필요할 때만'),
        for (final m in rescues) _RescueCard(m, key: ValueKey(m.id)),
        _AddButton('+ 비상약 추가', color: C.violet, onTap: () => MedForm.open(context, null, MedKind.asNeeded)),
      ],
    );
  }
}

/// 묶음 아래의 점선 추가 버튼. 보이는 높이는 낮추되 누르는 영역은 48 이상이다.
class _AddButton extends StatelessWidget {
  const _AddButton(this.text, {required this.color, required this.onTap});
  final String text;
  final Color color;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Tap(
    onTap: onTap,
    child: CustomPaint(
      painter: _DashedBorder(color),
      child: Container(
        width: double.infinity,
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
        child: Text(
          text,
          textAlign: TextAlign.center,
          style: ts(Sz.of(context).big ? 18 : 14, color: color, weight: bold),
        ),
      ),
    ),
  );
}

class _MedCard extends StatelessWidget {
  const _MedCard(this.med, {super.key});
  final Med med;

  @override
  Widget build(BuildContext context) {
    final s = Sz.of(context);
    final store = StoreScope.of(context), supply = store.data.supply(med, store.today);
    // 남은 약까지만 먹는 약은 곧 떨어지는 것이 정상이라 경고하지 않는다. 다 먹으면 옮기거나 채우게 한다.
    final low = supply.low && !med.finite, done = med.finite && med.out;
    final color = low ? C.orange : C.chestnut;
    final badge = Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
      decoration: BoxDecoration(color: C.orangeSoft, borderRadius: BorderRadius.circular(99)),
      child: Text(
        '곧 떨어져요',
        style: ts(s.big ? 15 : 11, color: C.orange, weight: bold),
      ),
    );
    return Padding(
      padding: const EdgeInsets.only(bottom: 11),
      child: Tap(
        onTap: () => MedForm.open(context, med),
        child: SoftCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  PillBadge(done: true, supplement: med.supplement),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(med.name, style: ts(s.name, weight: bold)),
                        Text(
                          '${med.perDayText} · ${med.slots.map((x) => x.label).join(', ')} · ${med.doseText}',
                          style: ts(s.desc, color: C.sub),
                        ),
                        if (low && s.big) Padding(padding: const EdgeInsets.only(top: 4), child: badge),
                      ],
                    ),
                  ),
                  if (low && !s.big) badge,
                  const Icon(Icons.chevron_right, color: C.faint),
                ],
              ),
              const SizedBox(height: 10),
              Row(
                children: [
                  Expanded(
                    child: Text(
                      med.startDay.compareTo(store.today) > 0
                          ? '${shortDate(med.startDay)}부터 · ${supply.textFor(finite: med.finite)}'
                          : done
                          ? '다 드셨어요'
                          : supply.textFor(finite: med.finite),
                      style: ts(s.desc, color: C.sub),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Text(med.stockText, style: ts(s.desc, weight: bold)),
                ],
              ),
              const SizedBox(height: 6),
              ExcludeSemantics(
                child: LinearProgressIndicator(
                  value: med.stock / math.max(med.stock, 30 * amountScale),
                  minHeight: 6,
                  borderRadius: BorderRadius.circular(3),
                  color: color,
                  backgroundColor: C.line,
                ),
              ),
              // 곧 떨어지거나 다 떨어졌으면 새로 받은 양을 바로 더할 수 있게 한다.
              if (done)
                DoneActions(med)
              else if (low)
                Align(alignment: Alignment.centerRight, child: RefillButton(med)),
            ],
          ),
        ),
      ),
    );
  }
}

class _RescueCard extends StatelessWidget {
  const _RescueCard(this.med, {super.key});
  final Med med;

  @override
  Widget build(BuildContext context) {
    final s = Sz.of(context), low = med.rescueLow;
    final badge = Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
      decoration: BoxDecoration(color: C.orangeSoft, borderRadius: BorderRadius.circular(99)),
      child: Text(
        '곧 떨어져요',
        style: ts(s.big ? 15 : 11, color: C.orange, weight: bold),
      ),
    );
    return Padding(
      padding: const EdgeInsets.only(bottom: 11),
      child: Tap(
        onTap: () => MedForm.open(context, med),
        child: SoftCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  const KitBadge(),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(med.name, style: ts(s.name, weight: bold)),
                        Text(
                          '${med.doseText}${med.gap > 0 ? ' · ${med.gap}시간 간격' : ''}',
                          style: ts(s.desc, color: C.sub),
                        ),
                        if (low && s.big) Padding(padding: const EdgeInsets.only(top: 4), child: badge),
                      ],
                    ),
                  ),
                  if (low && !s.big) badge,
                  const Icon(Icons.chevron_right, color: C.faint),
                ],
              ),
              const SizedBox(height: 10),
              Row(
                children: [
                  Expanded(
                    child: Text('남은 약', style: ts(s.desc, color: C.sub)),
                  ),
                  Text(med.stockText, style: ts(s.desc, weight: bold)),
                ],
              ),
              const SizedBox(height: 6),
              ExcludeSemantics(
                child: LinearProgressIndicator(
                  value: med.stock / math.max(med.stock, 10 * amountScale),
                  minHeight: 6,
                  borderRadius: BorderRadius.circular(3),
                  color: low ? C.orange : C.violet,
                  backgroundColor: C.line,
                ),
              ),
              if (low) Align(alignment: Alignment.centerRight, child: RefillButton(med)),
            ],
          ),
        ),
      ),
    );
  }
}

class _DashedBorder extends CustomPainter {
  const _DashedBorder(this.color);
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final path = Path()..addRRect(RRect.fromRectAndRadius(Offset.zero & size, const Radius.circular(14)));
    final paint = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.5;
    for (final m in path.computeMetrics()) {
      for (var at = 0.0; at < m.length; at += 8) {
        canvas.drawPath(m.extractPath(at, at + 5), paint);
      }
    }
  }

  @override
  bool shouldRepaint(_DashedBorder old) => old.color != color;
}
