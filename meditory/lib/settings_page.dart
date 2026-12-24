import 'package:material_ui/material_ui.dart';

import 'store.dart';
import 'theme.dart';
import 'time_editor.dart';
import 'widgets.dart';

/// 07 설정
class SettingsPage extends StatelessWidget {
  const SettingsPage({super.key});

  Future<void> _reset(BuildContext context) async {
    final store = StoreScope.of(context);
    final yes = await askBefore(
      context,
      title: '처음 상태로 되돌릴까요?',
      message: '담은 약과 먹은 기록이 모두 사라져요.\n다시 살릴 수 없어요.',
      yes: '모두 지우기',
    );
    if (!yes) return;
    await store.reset();
    if (context.mounted) showToast(context, '처음 상태로 되돌렸어요');
  }

  @override
  Widget build(BuildContext context) {
    final store = StoreScope.of(context), data = store.data, s = Sz.of(context);
    final sub = ts(s.big ? 16 : 13, color: C.sub);
    Widget toggle(String title, String note, bool on, ValueChanged<bool> change) => MergeSemantics(
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: () => change(!on),
        child: Row(
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(title, style: ts(s.body, weight: FontWeight.w500)),
                  Text(note, style: sub),
                ],
              ),
            ),
            const SizedBox(width: 8),
            Switch(
              value: on,
              onChanged: change,
              activeThumbColor: Colors.white,
              activeTrackColor: C.chestnut,
              inactiveThumbColor: Colors.white,
              inactiveTrackColor: C.faint,
              thumbIcon: const WidgetStatePropertyAll(Icon(null)), // 꺼져 있어도 같은 크기
              trackOutlineColor: const WidgetStatePropertyAll(Colors.transparent),
            ),
          ],
        ),
      ),
    );
    Widget label(String t) => Padding(
      padding: const EdgeInsets.only(top: 18, bottom: 8),
      child: Text(t, style: ts(s.body, weight: bold)),
    );
    const pad = EdgeInsets.symmetric(horizontal: 16, vertical: 8);

    return CapPage(
      title: '설정',
      below: '시간대를 바꾸면 그때 먹는 약에 모두 적용돼요',
      overlap: 26,
      card: SoftCard(
        padding: pad,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const TimeEditor(),
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 10),
              child: Wrap(
                alignment: WrapAlignment.spaceBetween,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  Text('편할 때', style: ts(s.body, weight: FontWeight.w500)),
                  Text('시간 자유 · 하루 1번', style: sub),
                ],
              ),
            ),
          ],
        ),
      ),
      children: [
        label('화면'),
        SoftCard(padding: pad, child: toggle('크게 보기', '글씨와 버튼이 커져요', data.big, store.setBig)),
        label('알림'),
        SoftCard(
          padding: pad,
          child: Column(
            children: [
              toggle('시간대 시작에 알림', '먹을 약이 남아 있을 때만 알려 드려요', data.alarm, store.setAlarm),
              if (data.alarm && !store.notificationsAllowed)
                Container(
                  margin: const EdgeInsets.symmetric(vertical: 6),
                  padding: const EdgeInsets.only(left: 12),
                  decoration: BoxDecoration(color: C.orangeSoft, borderRadius: BorderRadius.circular(12)),
                  child: Row(
                    children: [
                      Expanded(
                        child: Text('폰 설정에서 알림이 꺼져 있어요', style: ts(s.big ? 16 : 13, color: C.orange)),
                      ),
                      TextTap('켜러 가기', color: C.chestnut, weight: bold, onTap: store.alarms.openSettings),
                    ],
                  ),
                ),
              const Divider(color: C.line, height: 13),
              _ExactRow(store),
              const Divider(color: C.line, height: 13),
              toggle('잠금 화면에 약 이름 숨기기', '"약 드실 시간이에요"만 보여요', data.hideNames, store.setHideNames),
            ],
          ),
        ),
        label('데이터'),
        SoftCard(
          padding: const EdgeInsets.fromLTRB(16, 6, 8, 6),
          child: Row(
            children: [
              Expanded(
                child: Text('처음 상태로 되돌리기', style: ts(s.body, weight: FontWeight.w500)),
              ),
              TextTap('초기화', color: C.red, weight: bold, onTap: () => _reset(context)),
            ],
          ),
        ),
      ],
    );
  }
}

/// "제시간에 알림": 폰의 "알람 및 리마인더" 권한 상태. 꺼져 있으면 폰 설정으로 보낸다.
class _ExactRow extends StatelessWidget {
  const _ExactRow(this.store);
  final Store store;

  @override
  Widget build(BuildContext context) {
    final s = Sz.of(context), on = store.exactAllowed;
    final row = Row(
      children: [
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('제시간에 알림', style: ts(s.body, weight: FontWeight.w500)),
              Text(on ? '약 시간에 맞춰 울려요' : '지금은 한 시간까지 늦을 수 있어요', style: ts(s.big ? 16 : 13, color: C.sub)),
            ],
          ),
        ),
        const SizedBox(width: 8),
        Container(
          constraints: BoxConstraints(minHeight: s.buttonHeight),
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 4),
          decoration: BoxDecoration(color: on ? null : C.kernel, borderRadius: BorderRadius.circular(99)),
          child: Center(
            widthFactor: 1,
            heightFactor: 1,
            child: Text(
              on ? '켜짐' : '켜기',
              style: ts(s.button, color: C.chestnut, weight: bold),
            ),
          ),
        ),
      ],
    );
    return on
        ? ConstrainedBox(
            constraints: const BoxConstraints(minHeight: 48),
            child: MergeSemantics(child: row),
          )
        : Tap(label: '제시간에 알림 꺼짐, 누르면 폰 설정에서 켜기', onTap: store.openExactSettings, child: row);
  }
}
