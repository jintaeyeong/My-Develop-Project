import 'package:material_ui/material_ui.dart';

import 'model.dart';
import 'refill.dart';
import 'store.dart';
import 'taken_time.dart';
import 'theme.dart';
import 'widgets.dart';

/// 먹은 시간 창을 열어 고친다. 남은 양과 복용률은 바뀌지 않는다.
Future<void> editTakenTime(BuildContext context, Store store, String day, Dose dose) async {
  final toast = toaster(context);
  final time = await askTakenTime(context, name: dose.med.name, day: day, time: dose.log!.time);
  if (time == null || time == dose.log!.time) return;
  final undo = await store.setTakenTime(day, dose, time);
  toast('먹은 시간을 $time(으)로 고쳤어요', undo);
}

/// 약 줄 하나. 오늘 화면과 기록 화면이 같이 쓴다.
class DoseRow extends StatelessWidget {
  const DoseRow(this.day, this.dose, {super.key, this.showSlot = false});
  final String day;
  final Dose dose;

  /// 먹는 때(아침, 저녁)를 줄에 적을지. 시간대 제목 없이 한 줄씩 늘어놓는 기록 화면에서 쓴다.
  /// 하루 두 번 먹는 약의 두 줄을 구분할 수 있게 한다.
  final bool showSlot;

  Future<void> _take(BuildContext context, Store store) async {
    final toast = toaster(context), nav = Navigator.of(context);
    // 지난 날을 나중에 체크하면 지금 시각이 아니라 그때 먹은 시간을 물어본다.
    String? time;
    if (day != store.today) {
      time = await askTakenTime(context, name: dose.med.name, day: day, time: store.defaultTakenTime(dose.slot));
      if (time == null) return;
    }
    final undo = await store.take(day, dose, time: time);
    toast(
      store.data.allTaken(day) ? '도토리 1개를 얻었어요!' : '${dose.med.name} 먹었어요!',
      undo,
      // 늦게 체크했을 때 바로 고칠 수 있게 한다. 약 줄이 자리를 옮겨도 열리도록 지금 기록을 다시 찾는다.
      onEditTime: () {
        final now = store.data.doses(day).where((d) => d.med.id == dose.med.id && d.slot == dose.slot && d.taken);
        if (nav.mounted && now.isNotEmpty) editTakenTime(nav.context, store, day, now.first);
      },
    );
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
    // 영양제는 색만으로 구분하지 않게 글자도 붙인다.
    final lead = '${m.supplement ? '영양제 · ' : ''}${showSlot ? dose.slot.label : m.perDayText}';
    final desc = dose.taken
        ? '${showSlot ? '$lead · ' : (m.supplement ? '영양제 · ' : '')}${log!.time} 복용 · ${doseLabel(log.dose, log.unit)}'
        : '$lead · ${m.doseText} · ${m.meal}${log == null ? '' : ' · 건너뜀'}';

    // 버튼이 둘인 줄(복용 전, 복용함)은 글씨가 크거나 화면이 좁으면 버튼을 아랫줄로 내린다.
    final stacked = (log == null || log.taken) && (Sz.stacked(context) || MediaQuery.sizeOf(context).width < 350);
    final info = MergeSemantics(
      child: TakenInfo(name: m.name, desc: desc),
    );
    final buttons = switch (log) {
      null => [
        TextTap('건너뛰기', label: '${m.name} 건너뛰기', onTap: () => _skip(context, store)),
        PillButton('복용', label: '${m.name} 복용', onTap: () => _take(context, store)),
      ],
      DoseLog(taken: true) => [
        TextTap(
          '시간 수정',
          label: '${m.name} 먹은 시간 ${log.time} 수정',
          onTap: () => editTakenTime(context, store, day, dose),
        ),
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
                      child: PillBadge(done: dose.taken, supplement: m.supplement),
                    ),
                    const SizedBox(width: 12),
                    Expanded(child: info),
                    if (!stacked) ...[
                      const SizedBox(width: 6),
                      buttons.first,
                      if (buttons.length > 1) ...[const SizedBox(width: 6), buttons.last],
                    ],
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
                // 약이 다 떨어졌어도 체크는 막지 않는다. 채우는 길만 짧게 보여 준다.
                if (log == null && m.out && m.active && !m.finite)
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          m.stock == 0 ? '약이 다 떨어졌어요' : '남은 약이 모자라요',
                          style: ts(s.desc, color: C.orange, weight: FontWeight.w500),
                        ),
                      ),
                      RefillButton(m, text: '채우기'),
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

/// 아직 오지 않은 날에 먹을 약 한 줄. 보기만 하고 기록하는 버튼이 없다.
class PlannedRow extends StatelessWidget {
  const PlannedRow(this.dose, {super.key, required this.desc, this.short = false});
  final Dose dose;
  final String desc;

  /// 지금 남은 양으로는 이때 먹을 것이 없다. 색만이 아니라 글자로 알린다.
  final bool short;

  @override
  Widget build(BuildContext context) {
    final s = Sz.of(context);
    return Padding(
      padding: const EdgeInsets.only(bottom: 11),
      child: MergeSemantics(
        child: SoftCard(
          padding: const EdgeInsets.fromLTRB(14, 5, 12, 5),
          child: ConstrainedBox(
            constraints: BoxConstraints(minHeight: s.rowHeight - 10),
            child: Row(
              children: [
                PillBadge(supplement: dose.med.supplement),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      TakenInfo(name: dose.med.name, desc: desc),
                      if (short)
                        Text(
                          '이때는 약이 모자라요',
                          style: ts(s.desc, color: C.orange, weight: FontWeight.w500),
                        ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// "예정" 표시. 지난 기록과 헷갈리지 않게 앞날에 붙인다.
class PlannedBadge extends StatelessWidget {
  const PlannedBadge({super.key});

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 2),
    decoration: BoxDecoration(color: C.line, borderRadius: BorderRadius.circular(99)),
    child: Text(
      '예정',
      style: ts(Sz.of(context).big ? 15 : 12, color: C.sub, weight: bold),
    ),
  );
}

/// 약 이름과 그 아래 설명.
class TakenInfo extends StatelessWidget {
  const TakenInfo({super.key, required this.name, required this.desc});
  final String name, desc;

  @override
  Widget build(BuildContext context) {
    final s = Sz.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(name, style: ts(s.name, weight: bold)),
        Text(desc, style: ts(s.desc, color: C.sub)),
      ],
    );
  }
}

/// 비상약을 먹은 기록 한 줄. [취소]는 먹은 기록 지우기와 같은 확인 창을 거친다.
class RescueRow extends StatelessWidget {
  const RescueRow(this.log, {super.key});
  final RescueLog log;

  Future<void> _editTime(BuildContext context) async {
    final store = StoreScope.of(context), toast = toaster(context);
    final time = await askTakenTime(context, name: log.name, day: log.day, time: log.time);
    if (time == null || time == log.time) return;
    final undo = await store.setRescueTime(log, time);
    toast('먹은 시간을 $time(으)로 고쳤어요', undo);
  }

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
    final stacked = Sz.stacked(context) || MediaQuery.sizeOf(context).width < 350;
    final buttons = [
      TextTap('시간 수정', label: '${log.name} 먹은 시간 ${log.time} 수정', onTap: () => _editTime(context)),
      const SizedBox(width: 6),
      TextTap('취소', label: '${log.name} ${log.time} 기록 취소', onTap: () => _cancel(context)),
    ];
    return Padding(
      padding: const EdgeInsets.only(bottom: 11),
      child: Semantics(
        container: true,
        explicitChildNodes: true,
        child: SoftCard(
          padding: const EdgeInsets.fromLTRB(14, 5, 6, 5),
          child: ConstrainedBox(
            constraints: BoxConstraints(minHeight: s.rowHeight - 10),
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              mainAxisSize: MainAxisSize.min,
              children: [
                if (stacked) const SizedBox(height: 7),
                Row(
                  children: [
                    const KitBadge(),
                    const SizedBox(width: 12),
                    Expanded(
                      child: MergeSemantics(
                        child: TakenInfo(
                          name: log.name,
                          desc: [
                            '${log.time} 복용',
                            if (log.reason != null) log.reason!,
                            doseLabel(log.dose, log.unit),
                          ].join(' · '),
                        ),
                      ),
                    ),
                    if (!stacked) ...buttons,
                  ],
                ),
                if (stacked)
                  Align(
                    alignment: Alignment.centerRight,
                    child: Wrap(alignment: WrapAlignment.end, children: buttons),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
