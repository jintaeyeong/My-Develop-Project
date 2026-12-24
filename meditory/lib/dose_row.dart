import 'package:material_ui/material_ui.dart';

import 'model.dart';
import 'store.dart';
import 'theme.dart';
import 'widgets.dart';

/// 약 줄 하나. 오늘 화면과 기록 화면이 같이 쓴다.
class DoseRow extends StatelessWidget {
  const DoseRow(this.day, this.dose, {super.key});
  final String day;
  final Dose dose;

  Future<void> _take(BuildContext context, Store store) async {
    final toast = toaster(context);
    final undo = await store.take(day, dose);
    toast(store.data.allTaken(day) ? '도토리 1개를 얻었어요!' : '${dose.med.name} 먹었어요!', undo);
  }

  Future<void> _skip(BuildContext context, Store store) async {
    final toast = toaster(context);
    final undo = await store.skip(day, dose);
    toast('건너뛴 걸로 기록했어요', undo);
  }

  Future<void> _clear(BuildContext context, Store store) async {
    final toast = toaster(context);
    if (dose.taken) {
      final when = day == store.today ? '오늘' : shortDate(day);
      final yes = await askBefore(
        context,
        title: '먹은 기록을 지울까요?',
        name: dose.med.name,
        message:
            '$when ${dose.log!.time}에 먹은 기록이 사라져요.'
            '${store.data.allTaken(day) ? '\n이날 얻은 도토리 1개도 함께 빠져요.' : ''}',
        yes: '기록 지우기',
      );
      if (!yes) return;
    }
    final undo = await store.clear(day, dose);
    toast('${dose.med.name} 기록을 지웠어요', undo);
  }

  @override
  Widget build(BuildContext context) {
    final store = StoreScope.of(context), s = Sz.of(context);
    final m = dose.med, log = dose.log;
    final desc = dose.taken
        ? '${log!.time} 복용 · ${doseLabel(log.dose, log.unit)}'
        : '${m.perDayText} · ${m.doseText} · ${m.meal}${log == null ? '' : ' · 건너뜀'}';
    final stacked = dose.pending && Sz.stacked(context);

    final info = MergeSemantics(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(m.name, style: ts(s.name, weight: bold)),
          Text(desc, style: ts(s.desc, color: C.sub)),
        ],
      ),
    );
    final buttons = switch (log) {
      null => [
        TextTap('건너뛰기', label: '${m.name} 건너뛰기', onTap: () => _skip(context, store)),
        PillButton('복용', label: '${m.name} 복용', onTap: () => _take(context, store)),
      ],
      DoseLog(taken: true) => [
        Tap(
          label: '${m.name} 먹었어요, 누르면 기록 지우기',
          onTap: () => _clear(context, store),
          child: Container(
            constraints: BoxConstraints(minHeight: s.buttonHeight),
            padding: const EdgeInsets.fromLTRB(8, 4, 11, 4),
            decoration: BoxDecoration(color: C.kernel, borderRadius: BorderRadius.circular(99)),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Paw(size: s.big ? 19 : 16),
                const SizedBox(width: 3),
                Text(
                  '먹었어요',
                  style: ts(s.button, color: C.chestnut, weight: bold),
                ),
              ],
            ),
          ),
        ),
      ],
      _ => [TextTap('취소', label: '${m.name} 건너뛰기 취소', onTap: () => _clear(context, store))],
    };

    return Padding(
      padding: const EdgeInsets.only(bottom: 11),
      child: Semantics(
        container: true,
        explicitChildNodes: true,
        child: SoftCard(
          padding: const EdgeInsets.fromLTRB(14, 5, 12, 5),
          child: ConstrainedBox(
            constraints: BoxConstraints(minHeight: s.rowHeight - 10),
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              mainAxisSize: MainAxisSize.min,
              children: [
                if (stacked) const SizedBox(height: 7),
                Row(
                  children: [
                    Opacity(
                      opacity: log != null && !log.taken ? .55 : 1,
                      child: PillBadge(done: dose.taken),
                    ),
                    const SizedBox(width: 12),
                    Expanded(child: info),
                    if (!stacked) ...[const SizedBox(width: 6), ...buttons],
                  ],
                ),
                if (stacked)
                  Row(
                    mainAxisAlignment: MainAxisAlignment.end,
                    children: [
                      Flexible(child: buttons.first),
                      const SizedBox(width: 8),
                      buttons.last,
                    ],
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// 비상약을 먹은 기록 한 줄. [취소]는 먹은 기록 지우기와 같은 확인 창을 거친다.
class RescueRow extends StatelessWidget {
  const RescueRow(this.log, {super.key});
  final RescueLog log;

  Future<void> _cancel(BuildContext context) async {
    final store = StoreScope.of(context), toast = toaster(context);
    final when = log.day == store.today ? '' : '${shortDate(log.day)} ';
    final yes = await askBefore(
      context,
      title: '먹은 기록을 지울까요?',
      name: log.name,
      message: '$when${log.time}에 먹은 비상약 기록이 사라져요.\n마지막으로 먹은 시간도 다시 계산돼요.',
      yes: '기록 지우기',
    );
    if (!yes) return;
    final undo = await store.cancelRescue(log);
    toast('비상약 기록을 지웠어요', undo);
  }

  @override
  Widget build(BuildContext context) {
    final s = Sz.of(context);
    return Padding(
      padding: const EdgeInsets.only(bottom: 11),
      child: Semantics(
        container: true,
        explicitChildNodes: true,
        child: SoftCard(
          padding: const EdgeInsets.fromLTRB(14, 5, 6, 5),
          child: ConstrainedBox(
            constraints: BoxConstraints(minHeight: s.rowHeight - 10),
            child: Row(
              children: [
                const KitBadge(),
                const SizedBox(width: 12),
                Expanded(
                  child: MergeSemantics(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(log.name, style: ts(s.name, weight: bold)),
                        Text(
                          [
                            '${log.time} 복용',
                            if (log.reason != null) log.reason!,
                            doseLabel(log.dose, log.unit),
                          ].join(' · '),
                          style: ts(s.desc, color: C.sub),
                        ),
                      ],
                    ),
                  ),
                ),
                TextTap('취소', label: '${log.name} ${log.time} 기록 취소', onTap: () => _cancel(context)),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
