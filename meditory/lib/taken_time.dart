import 'package:material_ui/material_ui.dart';

import 'model.dart';
import 'store.dart';
import 'theme.dart';
import 'widgets.dart';

/// 시계 모양으로 시간을 고른다(설정의 시간대와 같은 방식). 고르지 않으면 null.
Future<String?> pickClock(BuildContext context, String from, String title) async {
  final picked = await showTimePicker(
    context: context,
    initialTime: TimeOfDay(hour: int.parse(from.substring(0, 2)), minute: int.parse(from.substring(3))),
    helpText: title,
    confirmText: '확인',
    cancelText: '닫기',
    builder: (context, child) =>
        MediaQuery(data: MediaQuery.of(context).copyWith(alwaysUse24HourFormat: true), child: child!),
  );
  return picked == null ? null : clockText(DateTime(2000, 1, 1, picked.hour, picked.minute));
}

/// "먹은 시간" 창. [day]의 몇 시에 먹었는지 고쳐서 돌려준다. 그만두면 null. 날짜는 바뀌지 않는다.
Future<String?> askTakenTime(BuildContext context, {required String name, required String day, required String time}) =>
    showDialog<String>(
      context: context,
      barrierColor: const Color(0x804A2F1D),
      builder: (_) => _TakenTimeDialog(name: name, day: day, time: time),
    );

class _TakenTimeDialog extends StatefulWidget {
  const _TakenTimeDialog({required this.name, required this.day, required this.time});
  final String name, day, time;

  @override
  State<_TakenTimeDialog> createState() => _TakenTimeDialogState();
}

class _TakenTimeDialogState extends State<_TakenTimeDialog> {
  late String _time = widget.time;
  String? _error;

  @override
  Widget build(BuildContext context) {
    final store = StoreScope.of(context), s = Sz.of(context);
    final isToday = widget.day == store.today;
    return Dialog(
      backgroundColor: Colors.white,
      insetPadding: const EdgeInsets.all(20),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
      constraints: const BoxConstraints(maxWidth: 300),
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(16, 20, 16, 6),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              '먹은 시간',
              textAlign: TextAlign.center,
              style: ts(s.dialogTitle + 2, weight: bold),
            ),
            const SizedBox(height: 6),
            Text(
              widget.name,
              textAlign: TextAlign.center,
              style: ts(s.dialogName, weight: bold),
            ),
            Text(
              isToday ? '오늘' : '${shortDate(widget.day)} ${weekdayOf(widget.day)}요일',
              textAlign: TextAlign.center,
              style: ts(s.dialogText, color: C.sub),
            ),
            const SizedBox(height: 10),
            Tap(
              label: '먹은 시간 $_time, 누르면 바꾸기',
              onTap: () async {
                final picked = await pickClock(context, _time, '먹은 시간');
                if (picked != null) {
                  setState(() {
                    _time = picked;
                    _error = null;
                  });
                }
              },
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 22, vertical: 8),
                decoration: BoxDecoration(
                  color: Colors.white,
                  border: Border.all(color: C.line, width: 1.5),
                  borderRadius: BorderRadius.circular(14),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(_time, style: ts(s.big ? 32 : 28, weight: bold)),
                    const SizedBox(width: 8),
                    const Icon(Icons.edit_outlined, size: 20, color: C.sub),
                  ],
                ),
              ),
            ),
            if (_error != null)
              Padding(
                padding: const EdgeInsets.only(top: 8),
                child: Text(
                  _error!,
                  textAlign: TextAlign.center,
                  style: ts(s.dialogText, color: C.red),
                ),
              ),
            const SizedBox(height: 12),
            WideButton(
              '저장',
              height: s.big ? 46 : 44,
              size: s.dialogButton + 1,
              onTap: () {
                final error = store.takenTimeError(widget.day, _time);
                error == null ? Navigator.pop(context, _time) : setState(() => _error = error);
              },
            ),
            TextTap('그만두기', size: s.dialogButton, color: C.chestnut, onTap: () => Navigator.pop(context)),
          ],
        ),
      ),
    );
  }
}
