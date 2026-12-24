import 'package:material_ui/material_ui.dart';

import 'alarms.dart';
import 'model.dart';
import 'store.dart';
import 'theme.dart';
import 'widgets.dart';

/// 13 알림을 눌렀을 때
class AlarmPage extends StatefulWidget {
  const AlarmPage(this.target, {super.key});
  final AlarmTarget target;

  @override
  State<AlarmPage> createState() => _AlarmPageState();
}

class _AlarmPageState extends State<AlarmPage> {
  bool _busy = false;

  Future<void> _run(Future<void> Function(Store store) job) async {
    if (_busy) return;
    _busy = true;
    await job(StoreScope.of(context));
    if (mounted) Navigator.pop(context);
  }

  @override
  Widget build(BuildContext context) {
    final store = StoreScope.of(context), s = Sz.of(context), t = widget.target;
    final items = store.data.pendingDoses(t.day, t.slot);
    final isToday = t.day == store.today;
    return Scaffold(
      body: Column(
        children: [
          Expanded(
            child: CapPage(
              above: '${isToday ? '' : '${shortDate(t.day)} '}${t.slot.label} ${store.data.slotText(t.slot)}',
              title: '${t.slot.label} 약 드실 시간이에요',
              overlap: 26,
              card: const Center(child: Squirrel('remind', size: 190, label: '알약을 내미는 다람쥐')),
              children: [
                const SizedBox(height: 24),
                SoftCard(
                  padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
                  child: Column(
                    children: [
                      for (final (i, d) in items.indexed) ...[
                        if (i > 0) const Divider(color: C.line, height: 1),
                        Padding(
                          padding: const EdgeInsets.symmetric(vertical: 13),
                          child: Row(
                            children: [
                              Expanded(
                                child: Text(d.med.name, style: ts(s.name, weight: bold)),
                              ),
                              const SizedBox(width: 10),
                              Text('${d.med.doseText} · ${d.med.meal}', style: ts(s.big ? 16 : 13, color: C.sub)),
                            ],
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
              ],
            ),
          ),
          SafeArea(
            top: false,
            minimum: const EdgeInsets.fromLTRB(20, 8, 20, 12),
            child: Column(
              children: [
                WideButton(
                  '모두 먹었어요',
                  onTap: () => _run((store) async {
                    final (n, undo) = await store.takeAll(t);
                    if (context.mounted) {
                      showToast(context, store.data.allTaken(t.day) ? '도토리 1개를 얻었어요!' : '$n개 먹었어요!', undo);
                    }
                  }),
                ),
                const SizedBox(height: 4),
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceAround,
                  children: [
                    if (store.data.alarm && store.canSnooze(t))
                      TextTap(
                        '30분 뒤에',
                        size: s.big ? 18 : 14,
                        onTap: () => _run((store) async {
                          final ok = await store.snooze(t);
                          if (ok && context.mounted) showToast(context, '30분 뒤에 다시 알려 드릴게요');
                        }),
                      ),
                    TextTap('하나씩 고르기', size: s.big ? 18 : 14, onTap: () => Navigator.pop(context)),
                  ],
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
