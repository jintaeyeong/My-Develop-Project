import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import 'med_form.dart';
import 'model.dart';
import 'store.dart';
import 'theme.dart';
import 'widgets.dart';

/// 06 내 약
class MedsPage extends StatelessWidget {
  const MedsPage({super.key});

  @override
  Widget build(BuildContext context) {
    final meds = StoreScope.of(context).data.activeMeds, s = Sz.of(context);
    return CapPage(
      title: '내 약통',
      below: '약이 떨어지기 전에 미리 알려 드려요',
      children: [
        const SizedBox(height: 14),
        if (meds.isEmpty)
          Padding(
            padding: const EdgeInsets.only(bottom: 14),
            child: Text('아직 담은 약이 없어요', style: ts(s.body, color: C.sub)),
          ),
        for (final m in meds) _MedCard(m, key: ValueKey(m.id)),
        const SizedBox(height: 4),
        Tap(
          onTap: () => MedForm.open(context),
          child: CustomPaint(
            painter: const _DashedBorder(),
            child: Container(
              width: double.infinity,
              padding: const EdgeInsets.all(14),
              child: Text(
                '+ 새 약 추가',
                textAlign: TextAlign.center,
                style: ts(s.big ? 18 : 14, color: C.chestnut, weight: bold),
              ),
            ),
          ),
        ),
      ],
    );
  }
}

class _MedCard extends StatelessWidget {
  const _MedCard(this.med, {super.key});
  final Med med;

  @override
  Widget build(BuildContext context) {
    final s = Sz.of(context);
    final store = StoreScope.of(context), supply = store.data.supply(med, store.today);
    final color = supply.low ? C.orange : C.chestnut;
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
                  const PillBadge(done: true),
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
                        if (supply.low && s.big) Padding(padding: const EdgeInsets.only(top: 4), child: badge),
                      ],
                    ),
                  ),
                  if (supply.low && !s.big) badge,
                  const Icon(Icons.chevron_right, color: C.faint),
                ],
              ),
              const SizedBox(height: 10),
              Row(
                children: [
                  Expanded(
                    child: Text(
                      med.startDay.compareTo(store.today) > 0
                          ? '${shortDate(med.startDay)}부터 · ${supply.text}'
                          : supply.text,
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
            ],
          ),
        ),
      ),
    );
  }
}

class _DashedBorder extends CustomPainter {
  const _DashedBorder();

  @override
  void paint(Canvas canvas, Size size) {
    final path = Path()..addRRect(RRect.fromRectAndRadius(Offset.zero & size, const Radius.circular(16)));
    final paint = Paint()
      ..color = C.chestnut
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.5;
    for (final m in path.computeMetrics()) {
      for (var at = 0.0; at < m.length; at += 8) {
        canvas.drawPath(m.extractPath(at, at + 5), paint);
      }
    }
  }

  @override
  bool shouldRepaint(_DashedBorder old) => false;
}
