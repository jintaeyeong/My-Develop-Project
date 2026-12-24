import 'package:material_ui/material_ui.dart';

import 'med_form.dart';
import 'model.dart';
import 'store.dart';
import 'taken_time.dart';
import 'theme.dart';
import 'widgets.dart';

/// 04 비상약 시트: 먹은 비상약을 바로 기록한다.
Future<void> showRescueSheet(BuildContext context) => showModalBottomSheet<void>(
  context: context,
  isScrollControlled: true,
  backgroundColor: C.cream,
  barrierColor: const Color(0x804A2F1D),
  shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(24))),
  builder: (_) => const _RescueSheet(),
);

class _RescueSheet extends StatefulWidget {
  const _RescueSheet();

  @override
  State<_RescueSheet> createState() => _RescueSheetState();
}

class _RescueSheetState extends State<_RescueSheet> {
  int? _picked;
  String? _reason;

  /// 먹은 시간(오늘의 HH:mm). null이면 지금.
  String? _time;
  bool _busy = false;

  Future<void> _take(Store store, Med med) async {
    if (_busy) return;
    _busy = true;
    final toast = toaster(context), nav = Navigator.of(context);
    final undo = await store.takeRescue(med, _reason, at: _time == null ? null : onDay(store.today, _time!));
    nav.pop();
    toast('${med.name} 기록했어요', undo);
  }

  Future<void> _pickTime(Store store) async {
    final toast = toaster(context);
    final picked = await pickClock(context, _time ?? clockText(store.now()), '먹은 시간');
    if (picked == null) return;
    final error = store.takenTimeError(store.today, picked);
    if (error != null) return toast(error, null);
    setState(() => _time = picked);
  }

  void _add() {
    // 시트를 닫고, 비상약이 골라진 약 추가 화면을 연다.
    final nav = Navigator.of(context);
    nav.pop();
    MedForm.open(nav.context, null, MedKind.asNeeded);
  }

  @override
  Widget build(BuildContext context) {
    final store = StoreScope.of(context), data = store.data, s = Sz.of(context);
    final meds = data.rescueMeds, now = store.now();
    // 먹었다고 적을 때. 시간을 고쳤으면 간격도 그 시간 기준으로 본다.
    final at = _time == null ? now : onDay(store.today, _time!);
    // 하나뿐이면 고를 것이 없다.
    final picked = meds.where((m) => m.id == (_picked ?? (meds.length == 1 ? meds.single.id : null))).firstOrNull;
    final sub = ts(s.big ? 16 : 13, color: C.sub);
    return SafeArea(
      child: ConstrainedBox(
        constraints: BoxConstraints(maxHeight: MediaQuery.sizeOf(context).height * .86),
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(20, 10, 20, 12),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Center(
                child: Container(
                  width: 40,
                  height: 4,
                  decoration: BoxDecoration(color: const Color(0xFFDCC7A8), borderRadius: BorderRadius.circular(2)),
                ),
              ),
              Row(
                children: [
                  Expanded(
                    child: Semantics(
                      header: true,
                      child: Text('비상약', style: ts(s.big ? 22 : 18, weight: bold)),
                    ),
                  ),
                  TextTap('닫기', onTap: () => Navigator.pop(context)),
                ],
              ),
              if (meds.isEmpty) ...[
                const SizedBox(height: 12),
                Text(
                  '등록한 비상약이 없어요',
                  textAlign: TextAlign.center,
                  style: ts(s.big ? 20 : 16, weight: bold),
                ),
                const SizedBox(height: 6),
                Text(
                  '가끔 먹는 약을 넣어 두면\n먹었을 때 바로 기록할 수 있어요',
                  textAlign: TextAlign.center,
                  style: sub.copyWith(height: 1.5),
                ),
                const SizedBox(height: 16),
                WideButton('+ 비상약 추가하기', color: C.violet, onTap: _add),
                const SizedBox(height: 8),
              ] else ...[
                Text('먹은 약을 고르면 오늘 기록에 따로 남아요', style: sub),
                const SizedBox(height: 12),
                for (final m in meds)
                  _MedChoice(
                    m,
                    on: m.id == picked?.id,
                    last: data.lastRescue(m.id),
                    notice: data.gapNotice(m, at, isNow: _time == null),
                    now: now,
                    onTap: () => setState(() {
                      _picked = m.id;
                      _reason = null;
                    }),
                  ),
                if (picked != null) ...[
                  const SizedBox(height: 6),
                  Text.rich(
                    TextSpan(
                      children: [
                        TextSpan(
                          text: '왜 먹었나요?',
                          style: ts(s.body, weight: bold),
                        ),
                        TextSpan(text: '  안 골라도 돼요', style: sub),
                      ],
                    ),
                  ),
                  const SizedBox(height: 8),
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: [
                      for (final r in rescueReasons)
                        _ReasonChip(
                          r,
                          on: r == _reason,
                          onTap: () => setState(() => _reason = r == _reason ? null : r),
                        ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          '먹은 시간: ${_time == null ? '지금' : '오늘 $_time'}',
                          style: ts(s.body, weight: FontWeight.w500),
                        ),
                      ),
                      TextTap('바꾸기', label: '먹은 시간 바꾸기', color: C.violet, weight: bold, onTap: () => _pickTime(store)),
                    ],
                  ),
                  WideButton(
                    _time == null ? '지금 먹었어요' : '$_time에 먹었어요',
                    color: C.violet,
                    onTap: () => _take(store, picked),
                  ),
                ],
                Center(
                  child: TextTap('+ 비상약 추가하기', color: C.violet, size: s.big ? 17 : 14, onTap: _add),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

class _MedChoice extends StatelessWidget {
  const _MedChoice(
    this.med, {
    required this.on,
    required this.last,
    required this.notice,
    required this.now,
    required this.onTap,
  });
  final Med med;
  final bool on;
  final DateTime? last;
  final String? notice;
  final DateTime now;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final s = Sz.of(context), data = StoreScope.of(context).data;
    final sub = ts(s.desc, color: C.sub);
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: Tap(
        selected: on,
        onTap: onTap,
        child: Container(
          padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
          decoration: BoxDecoration(
            color: Colors.white,
            borderRadius: BorderRadius.circular(18),
            border: Border.all(color: on ? C.violet : Colors.transparent, width: 1.5),
            boxShadow: const [BoxShadow(color: C.line, offset: Offset(0, 3))],
          ),
          child: Row(
            children: [
              const KitBadge(),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(med.name, style: ts(s.name, weight: bold)),
                    Text.rich(
                      TextSpan(
                        style: sub,
                        children: [
                          TextSpan(text: '${med.doseText} · 남은 ${med.stockText}'),
                          if (med.rescueLow)
                            const TextSpan(
                              text: ' · 곧 떨어져요',
                              style: TextStyle(color: C.orange),
                            ),
                        ],
                      ),
                    ),
                    Text(last == null ? '아직 먹은 기록이 없어요' : '마지막으로 먹은 때: ${data.whenText(last!, now)}', style: sub),
                    // 사실만 알린다. 먹어도 되는지는 앱이 판단하지 않는다.
                    if (notice != null)
                      Padding(
                        padding: const EdgeInsets.only(top: 4),
                        child: Text(
                          notice!,
                          style: ts(s.desc, color: C.violet, weight: FontWeight.w500),
                        ),
                      ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _ReasonChip extends StatelessWidget {
  const _ReasonChip(this.text, {required this.on, required this.onTap});
  final String text;
  final bool on;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Tap(
    min: 0,
    selected: on,
    onTap: onTap,
    child: Container(
      constraints: const BoxConstraints(minHeight: 44),
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
      decoration: BoxDecoration(
        color: on ? C.violetSoft : Colors.white,
        border: Border.all(color: on ? C.violet : C.line),
        borderRadius: BorderRadius.circular(12),
      ),
      // 글자를 칸의 가로세로 한가운데에 둔다(그냥 두면 위쪽에 붙는다).
      child: Center(
        widthFactor: 1,
        heightFactor: 1,
        child: Text(
          text,
          style: ts(Sz.of(context).big ? 18 : 14, color: on ? C.violet : C.text, weight: on ? bold : FontWeight.w400),
        ),
      ),
    ),
  );
}
