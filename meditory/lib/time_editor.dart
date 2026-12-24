import 'package:material_ui/material_ui.dart';

import 'model.dart';
import 'store.dart';
import 'theme.dart';
import 'widgets.dart';

/// 아침·점심·저녁의 시작과 끝. 설정과 약 추가에서 같이 쓴다.
class TimeEditor extends StatelessWidget {
  const TimeEditor({super.key});

  Future<void> _pick(BuildContext context, Slot slot, {required bool start}) async {
    final store = StoreScope.of(context);
    final old = store.data.times[slot]!;
    final from = start ? old.start : old.end;
    final picked = await showTimePicker(
      context: context,
      initialTime: TimeOfDay(hour: int.parse(from.substring(0, 2)), minute: int.parse(from.substring(3))),
      helpText: '${slot.label} ${start ? '시작' : '끝'} 시간',
      confirmText: '확인',
      cancelText: '닫기',
      builder: (context, child) =>
          MediaQuery(data: MediaQuery.of(context).copyWith(alwaysUse24HourFormat: true), child: child!),
    );
    if (picked == null || !context.mounted) return;
    final text = clockText(DateTime(2000, 1, 1, picked.hour, picked.minute));
    final next = start ? TimeRange(text, old.end) : TimeRange(old.start, text);
    if (!next.valid) {
      showToast(context, '끝나는 시간이 시작보다 늦어야 해요');
      return;
    }
    await store.setTime(slot, next);
    if (context.mounted) showToast(context, '${slot.label} ${next.text}로 바꿨어요');
  }

  @override
  Widget build(BuildContext context) {
    final times = StoreScope.of(context).data.times, s = Sz.of(context);
    Widget box(Slot slot, bool start) {
      final t = start ? times[slot]!.start : times[slot]!.end;
      return Tap(
        label: '${slot.label} ${start ? '시작' : '끝'} 시간 $t',
        onTap: () => _pick(context, slot, start: start),
        child: Container(
          padding: EdgeInsets.symmetric(horizontal: s.big ? 14 : 20, vertical: 7),
          decoration: BoxDecoration(
            color: Colors.white,
            border: Border.all(color: C.line),
            borderRadius: BorderRadius.circular(10),
          ),
          child: Text(t, style: ts(s.big ? 18 : 14)),
        ),
      );
    }

    // 글씨가 아주 크면 시간 칸이 이름 아랫줄로 내려간다.
    return SizedBox(
      width: double.infinity,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          for (final slot in Slot.timedSlots)
            Wrap(
              alignment: WrapAlignment.spaceBetween,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                Text(slot.label, style: ts(s.body, weight: FontWeight.w500)),
                FittedBox(
                  fit: BoxFit.scaleDown,
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      box(slot, true),
                      Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 5),
                        child: Text('~', style: ts(s.body, color: C.sub)),
                      ),
                      box(slot, false),
                    ],
                  ),
                ),
              ],
            ),
        ],
      ),
    );
  }
}
