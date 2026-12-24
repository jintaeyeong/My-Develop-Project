import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import 'links.dart';
import 'store.dart';
import 'theme.dart';
import 'time_editor.dart';
import 'widgets.dart';

/// 07 설정
class SettingsPage extends StatelessWidget {
  const SettingsPage({super.key, this.privacy = privacyUrl});

  /// 비어 있으면 처리방침 줄을 숨긴다.
  final String privacy;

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

  Future<void> _setAppLock(BuildContext context, bool on) async {
    final store = StoreScope.of(context), toast = toaster(context);
    switch (await store.setAppLock(on)) {
      case LockChange.done:
        // 알림에 보이는 약 이름은 다른 설정이 맡는다는 것도 알려 준다(자동으로 켜지는 않는다).
        toast(on ? '앱 잠금을 켰어요. 알림의 약 이름은 "잠금 화면에 약 이름 숨기기"로 가릴 수 있어요' : '앱 잠금을 껐어요', null);
      case LockChange.cancelled:
        break; // 스위치는 원래대로
      case LockChange.noDeviceLock:
        if (!context.mounted) return;
        await askBefore(
          context,
          title: '폰에 화면 잠금이 없어요',
          message: '폰 설정에서 화면 잠금(비밀번호, 패턴, 지문 등)을 먼저 만들어 주세요.\n그다음에 앱 잠금을 켤 수 있어요.',
          yes: '',
          keep: '알겠어요',
        );
    }
  }

  Future<void> _openPrivacy(BuildContext context) async {
    final toast = toaster(context);
    if (!await openOutside(Uri.parse(privacy))) toast('인터넷 브라우저를 열 수 없어요', null);
  }

  Future<void> _contact(BuildContext context) async {
    if (await openOutside(contactUri) || !context.mounted) return;
    // 메일 앱이 없는 폰: 주소를 보여 주고 복사할 수 있게 한다.
    final s = Sz.of(context), toast = toaster(context);
    await showDialog<void>(
      context: context,
      barrierColor: const Color(0x804A2F1D),
      builder: (context) => Dialog(
        backgroundColor: Colors.white,
        insetPadding: const EdgeInsets.all(20),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
        constraints: const BoxConstraints(maxWidth: 320),
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(18, 22, 18, 10),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                '메일 앱을 열 수 없어요',
                textAlign: TextAlign.center,
                style: ts(s.dialogTitle + 2, weight: bold),
              ),
              const SizedBox(height: 8),
              Text(
                '아래 주소로 메일을 보내 주세요',
                textAlign: TextAlign.center,
                style: ts(s.dialogText + 1, color: C.sub),
              ),
              const SizedBox(height: 6),
              SelectableText(
                contactEmail,
                textAlign: TextAlign.center,
                style: ts(s.body + 1, weight: bold),
              ),
              const SizedBox(height: 14),
              WideButton(
                '주소 복사',
                onTap: () async {
                  await Clipboard.setData(const ClipboardData(text: contactEmail));
                  toast('주소를 복사했어요', null);
                  if (context.mounted) Navigator.pop(context);
                },
              ),
              const SizedBox(height: 4),
              TextTap('닫기', size: s.dialogButton, color: C.chestnut, onTap: () => Navigator.pop(context)),
            ],
          ),
        ),
      ),
    );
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
            AppSwitch(value: on, onChanged: change),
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
              toggle('약 시간 알림', '약 드실 시간에 알려 드려요', data.alarm, store.setAlarm),
              if (data.alarm && !store.notificationsAllowed)
                _Notice('폰 설정에서 알림이 꺼져 있어요', '켜러 가기', store.enableNotifications)
              // 알림은 오지만 폰이 늦출 수 있는 상태. "알람 및 리마인더" 권한을 켜는 폰 설정으로 보낸다.
              else if (data.alarm && !store.exactAllowed)
                _Notice('알림이 늦을 수 있어요', '제시간에 울리게 하기', store.openExactSettings),
              const Divider(color: C.line, height: 13),
              toggle('잠금 화면에 약 이름 숨기기', '"약 드실 시간이에요"만 보여요', data.hideNames, store.setHideNames),
            ],
          ),
        ),
        label('잠금'),
        SoftCard(
          padding: pad,
          child: toggle('앱 잠금', '앱을 열 때마다 지문, 얼굴, 폰 비밀번호로 확인해요', data.appLock, (on) => _setAppLock(context, on)),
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
        label('앱 정보'),
        SoftCard(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
          child: Column(
            children: [
              if (privacy.isNotEmpty) ...[
                _InfoRow('개인정보 처리방침', onTap: () => _openPrivacy(context)),
                const Divider(color: C.line, height: 1),
              ],
              _InfoRow('문의하기', note: contactEmail, onTap: () => _contact(context)),
              const Divider(color: C.line, height: 1),
              const _InfoRow('앱 버전', value: appVersion == '' ? '-' : appVersion),
            ],
          ),
        ),
      ],
    );
  }
}

/// 알림 줄 아래의 안내와, 폰 설정으로 보내는 버튼. 글이 길면 버튼이 아랫줄로 내려간다.
class _Notice extends StatelessWidget {
  const _Notice(this.text, this.action, this.onTap);
  final String text, action;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final s = Sz.of(context);
    return Container(
      width: double.infinity,
      margin: const EdgeInsets.symmetric(vertical: 6),
      padding: const EdgeInsets.only(left: 12),
      decoration: BoxDecoration(color: C.orangeSoft, borderRadius: BorderRadius.circular(12)),
      child: Wrap(
        alignment: WrapAlignment.spaceBetween,
        crossAxisAlignment: WrapCrossAlignment.center,
        children: [
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 6),
            child: Text(text, style: ts(s.big ? 16 : 13, color: C.orange)),
          ),
          TextTap(action, color: C.chestnut, weight: bold, onTap: onTap),
        ],
      ),
    );
  }
}

/// 앱 정보의 한 줄. 누를 수 있으면 오른쪽에 화살표가 붙는다.
class _InfoRow extends StatelessWidget {
  const _InfoRow(this.title, {this.note, this.value, this.onTap});
  final String title;
  final String? note, value;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final s = Sz.of(context);
    final row = ConstrainedBox(
      constraints: const BoxConstraints(minHeight: 48),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(title, style: ts(s.body, weight: FontWeight.w500)),
                if (note != null) Text(note!, style: ts(s.big ? 16 : 13, color: C.sub)),
              ],
            ),
          ),
          if (value != null) Text(value!, style: ts(s.big ? 16 : 13, color: C.sub)),
          if (onTap != null) const Icon(Icons.chevron_right, color: C.faint),
        ],
      ),
    );
    return onTap == null ? MergeSemantics(child: row) : Tap(label: title, onTap: onTap!, child: row);
  }
}
