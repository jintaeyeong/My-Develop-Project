import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import 'med_form.dart';
import 'model.dart';
import 'store.dart';
import 'theme.dart';
import 'widgets.dart';

/// 지난 약: 그만 먹기로 한 약을 모아 둔 곳. 저절로 비워지지 않는다.
class PastMedsPage extends StatelessWidget {
  const PastMedsPage({super.key});

  @override
  Widget build(BuildContext context) {
    final data = StoreScope.of(context).data, s = Sz.of(context);
    final meds = data.pastMeds;
    return _Page(
      title: '지난 약',
      children: [
        Padding(
          padding: const EdgeInsets.only(bottom: 12),
          child: Text(
            meds.isEmpty ? '지난 약이 없어요' : '그만 먹는 약을 모아 두었어요. 먹은 기록은 그대로 있어요.',
            style: ts(s.desc, color: C.sub),
          ),
        ),
        for (final m in meds)
          Padding(
            key: ValueKey(m.id),
            padding: const EdgeInsets.only(bottom: 11),
            child: Tap(
              label: '${m.name}, ${pastPeriod(data, m)}, 누르면 자세히 보기',
              onTap: () => Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => PastMedPage(m.id))),
              child: SoftCard(
                child: Row(
                  children: [
                    m.rescue ? const KitBadge() : PillBadge(done: true, supplement: m.supplement),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(m.name, style: ts(s.name, weight: bold)),
                          Text(pastPeriod(data, m), style: ts(s.desc, color: C.sub)),
                        ],
                      ),
                    ),
                    const Icon(Icons.chevron_right, color: C.faint),
                  ],
                ),
              ),
            ),
          ),
      ],
    );
  }
}

/// "2026년 12월 1일 ~ 12월 24일". 비상약은 등록한 날이 없어 처음 먹은 날부터 적는다.
String pastPeriod(AppData data, Med m) {
  final end = m.endedOn!, first = data.pastUse(m).first;
  final start = m.rescue ? (first == null ? null : dayKey(first)) : m.startDay;
  if (start == null || start.isEmpty || start.compareTo(end) > 0) return '${longDate(end)}까지';
  final sameYear = start.substring(0, 4) == end.substring(0, 4);
  return '${longDate(start)} ~ ${sameYear ? shortDate(end) : longDate(end)}';
}

/// 지난 약 하나: 어떻게 먹던 약인지 보고, 다시 먹거나 완전히 지운다.
class PastMedPage extends StatelessWidget {
  const PastMedPage(this.id, {super.key});
  final int id;

  Future<void> _revive(BuildContext context, Med m) async {
    final nav = Navigator.of(context);
    // 저장하지 않고 나오면 지난 약에 그대로 있다.
    if (await MedForm.openRevive(context, m) && nav.mounted) nav.pop();
  }

  Future<void> _purge(BuildContext context, Med m) async {
    final store = StoreScope.of(context), toast = toaster(context), nav = Navigator.of(context);
    final yes = await askBefore(
      context,
      title: '완전히 지울까요?',
      name: m.name,
      message: '먹은 기록도 모두 사라지고 되돌릴 수 없어요.\n달력, 도토리, 복용률도 그에 맞게 바뀌어요.',
      yes: '완전히 지우기',
    );
    if (!yes) return;
    await store.purgeMed(m);
    toast('${m.name} 완전히 지웠어요', null);
    if (nav.mounted) nav.pop();
  }

  @override
  Widget build(BuildContext context) {
    final data = StoreScope.of(context).data, s = Sz.of(context);
    final m = data.pastMeds.where((x) => x.id == id).firstOrNull;
    // 다시 먹거나 지운 직후: 화면이 닫히는 동안 빈 채로 둔다.
    if (m == null) return const _Page(title: '지난 약', children: []);
    final use = data.pastUse(m);
    // 값이 없는 줄은 뺀다.
    final rows = <(String, String)>[
      ('먹던 기간', pastPeriod(data, m)),
      ('한 번에 먹던 양', m.doseText),
      if (!m.rescue && m.slots.isNotEmpty) ('먹던 때', m.slots.map((x) => x.label).join(', ')),
      if (!m.rescue && m.slots.isNotEmpty) ('먹던 요일', daysText(m.days)),
      if (!m.rescue && m.meal.isNotEmpty) ('식사', m.meal),
      if (m.rescue && m.gap > 0) ('다시 먹기까지 간격', '${m.gap}시간'),
      if (use.count > 0) ('먹은 횟수', '${use.count}번'),
      if (use.last != null) ('마지막으로 먹은 때', '${longDate(dayKey(use.last!))} ${clockText(use.last!)}'),
      if (use.reasons.isNotEmpty) ('먹은 이유', use.reasons.join(', ')),
      if (m.place.isNotEmpty) ('처방받은 곳', m.place),
    ];
    return _Page(
      title: '지난 약',
      children: [
        Row(
          children: [
            m.rescue ? const KitBadge() : PillBadge(done: true, supplement: m.supplement),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(m.name, style: ts(s.name + 2, weight: bold)),
                  Text(switch (m.kind) {
                    MedKind.daily => '평소 먹는 약',
                    MedKind.supplement => '영양제',
                    MedKind.asNeeded => '비상약',
                  }, style: ts(s.desc, color: C.sub)),
                ],
              ),
            ),
          ],
        ),
        const SizedBox(height: 14),
        SoftCard(
          child: Column(
            children: [
              for (final (i, (name, value)) in rows.indexed) ...[
                if (i > 0) const Divider(height: 18, thickness: 1, color: C.line),
                MergeSemantics(
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Expanded(
                        flex: 4,
                        child: Text(name, style: ts(s.desc, color: C.sub)),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        flex: 6,
                        child: Text(
                          value,
                          textAlign: TextAlign.right,
                          style: ts(s.desc, weight: FontWeight.w500),
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ],
          ),
        ),
        const SizedBox(height: 20),
        WideButton('다시 먹기', onTap: () => _revive(context, m)),
        const SizedBox(height: 6),
        Center(
          child: TextTap('완전히 지우기', color: C.red, onTap: () => _purge(context, m)),
        ),
      ],
    );
  }
}

/// 크림색 바탕에 뒤로 버튼과 제목이 있는 화면(약 추가와 같은 모양).
class _Page extends StatelessWidget {
  const _Page({required this.title, required this.children});
  final String title;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    final s = Sz.of(context);
    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: SystemUiOverlayStyle.dark,
      child: Scaffold(
        body: SafeArea(
          bottom: false,
          child: Column(
            children: [
              Row(
                children: [
                  const SizedBox(width: 8),
                  Tap(
                    label: '뒤로',
                    onTap: () => Navigator.maybePop(context),
                    child: const Icon(Icons.arrow_back_ios_new, size: 20, color: C.text),
                  ),
                  Expanded(
                    child: Semantics(
                      header: true,
                      child: Text(
                        title,
                        textAlign: TextAlign.center,
                        style: ts(s.big ? 20 : 17, weight: bold),
                      ),
                    ),
                  ),
                  const SizedBox(width: 56),
                ],
              ),
              Expanded(
                child: ListView(padding: const EdgeInsets.fromLTRB(20, 8, 20, 30), children: children),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
