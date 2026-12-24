import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import 'model.dart';
import 'store.dart';
import 'theme.dart';
import 'widgets.dart';

/// 남은 양으로 적을 수 있는 가장 큰 값(9999.9).
const maxStock = 9999 * amountScale + 9;

/// 약 채우기: 같은 약에 새로 받은 양을 더한다. 이름, 먹는 때, 지난 기록, 알림은 그대로다.
/// 5초 안내의 [되돌리기]는 채운 양만 다시 뺀다.
Future<void> refillMed(BuildContext context, Med med) async {
  final store = StoreScope.of(context), toast = toaster(context);
  final amount = await askRefill(
    context,
    name: med.name,
    unit: med.unit,
    stock: med.stock,
    until: med.rescue ? null : (total) => store.data.supplyWith(med, total, store.today).text,
  );
  if (amount == null) return;
  final undo = await store.refill(med, amount);
  toast('${med.name} ${amountText(amount)}${med.unit} 채웠어요', undo);
}

/// 새로 받은 양을 묻는다. 채우기를 누르면 그 양(10배 한 정수), 그만두면 null.
/// [until]은 더한 양으로 언제까지 먹을 수 있는지 알려 주는 글(비상약은 없음).
Future<int?> askRefill(
  BuildContext context, {
  required String name,
  required String unit,
  required int stock,
  String Function(int total)? until,
}) => showDialog<int>(
  context: context,
  barrierColor: const Color(0x804A2F1D),
  builder: (_) => _RefillDialog(name: name, unit: unit, stock: stock, until: until),
);

class _RefillDialog extends StatefulWidget {
  const _RefillDialog({required this.name, required this.unit, required this.stock, this.until});
  final String name, unit;
  final int stock;
  final String Function(int total)? until;

  @override
  State<_RefillDialog> createState() => _RefillDialogState();
}

class _RefillDialogState extends State<_RefillDialog> {
  final _amount = TextEditingController();

  @override
  void dispose() {
    _amount.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final s = Sz.of(context), unit = widget.unit;
    final add = parseAmount(_amount.text) ?? 0, total = widget.stock + add;
    final tooMuch = total > maxStock, ready = add > 0 && !tooMuch;
    OutlineInputBorder border(Color c) => OutlineInputBorder(
      borderRadius: BorderRadius.circular(12),
      borderSide: BorderSide(color: c),
    );
    return Dialog(
      backgroundColor: Colors.white,
      insetPadding: const EdgeInsets.all(20),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
      constraints: BoxConstraints(
        minWidth: s.dialogWidth,
        maxWidth: s.dialogWidth * MediaQuery.textScalerOf(context).scale(10) / 10,
      ),
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(14, 16, 14, 6),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              '약 채우기',
              textAlign: TextAlign.center,
              style: ts(s.dialogTitle, weight: bold),
            ),
            const SizedBox(height: 5),
            Text(
              widget.name,
              textAlign: TextAlign.center,
              style: ts(s.dialogName, weight: bold),
            ),
            const SizedBox(height: 10),
            Align(
              alignment: Alignment.centerLeft,
              child: Text('새로 받은 양', style: ts(s.dialogText, color: C.sub)),
            ),
            const SizedBox(height: 4),
            Row(
              children: [
                Expanded(
                  child: Semantics(
                    label: '새로 받은 양',
                    child: TextField(
                      key: const Key('refill'),
                      controller: _amount,
                      autofocus: true,
                      onChanged: (_) => setState(() {}),
                      inputFormatters: [
                        TextInputFormatter.withFunction(
                          (old, next) => RegExp(r'^\d{0,4}(\.\d?)?$').hasMatch(next.text) ? next : old,
                        ),
                      ],
                      keyboardType: const TextInputType.numberWithOptions(decimal: true),
                      textInputAction: TextInputAction.done,
                      style: ts(s.big ? 20 : 15),
                      decoration: InputDecoration(
                        filled: true,
                        fillColor: Colors.white,
                        contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 13),
                        enabledBorder: border(C.line),
                        focusedBorder: border(C.chestnut),
                      ),
                    ),
                  ),
                ),
                const SizedBox(width: 10),
                Text(unit, style: ts(s.big ? 17 : 13, color: C.sub)),
              ],
            ),
            const SizedBox(height: 8),
            // 더하면 얼마가 되는지, 그 양으로 언제까지인지 바로 보여 준다.
            Text(
              tooMuch
                  ? '${amountText(maxStock)}$unit까지만 적을 수 있어요'
                  : '${amountText(widget.stock)}$unit + ${amountText(add)}$unit = ${amountText(total)}$unit',
              textAlign: TextAlign.center,
              style: ts(s.dialogName, weight: bold, color: tooMuch ? C.orange : C.text),
            ),
            if (ready && widget.until != null)
              Text(
                widget.until!(total),
                textAlign: TextAlign.center,
                style: ts(s.dialogText, color: C.sub, height: 1.5),
              ),
            const SizedBox(height: 10),
            Semantics(
              enabled: ready,
              child: WideButton(
                '채우기',
                dim: !ready,
                height: s.big ? 44 : 42,
                size: s.dialogButton,
                onTap: () {
                  if (ready) Navigator.pop(context, add);
                },
              ),
            ),
            TextTap('그만두기', size: s.dialogButton, onTap: () => Navigator.pop(context)),
          ],
        ),
      ),
    );
  }
}

/// 카드와 줄에 붙는 작은 "약 채우기" 버튼.
class RefillButton extends StatelessWidget {
  const RefillButton(this.med, {super.key, this.text = '약 채우기', this.onTap});
  final Med med;
  final String text;

  /// 없으면 바로 채운다([refillMed]).
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final s = Sz.of(context);
    return Tap(
      label: '${med.name} 약 채우기',
      onTap: onTap ?? () => refillMed(context, med),
      child: Container(
        constraints: BoxConstraints(minHeight: s.big ? 38 : 32),
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
        decoration: BoxDecoration(color: C.orangeSoft, borderRadius: BorderRadius.circular(99)),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              text,
              style: ts(s.big ? 16 : 13, color: C.orange, weight: bold),
            ),
          ],
        ),
      ),
    );
  }
}

/// 지난 약으로 옮기고, 어디로 갔는지와 되돌리기를 알려 준다.
Future<void> moveToPast(BuildContext context, Med med) async {
  final store = StoreScope.of(context), toast = toaster(context);
  final undo = await store.stopMed(med);
  toast('${med.name} 지난 약으로 옮겼어요', undo);
}

/// 남은 약까지만 먹는 약을 다 먹은 뒤의 두 가지 길: 지난 약으로 옮기기, 약 채우기.
class DoneActions extends StatelessWidget {
  const DoneActions(this.med, {super.key});
  final Med med;

  @override
  Widget build(BuildContext context) => Align(
    alignment: Alignment.centerRight,
    child: Wrap(
      alignment: WrapAlignment.end,
      crossAxisAlignment: WrapCrossAlignment.center,
      children: [
        TextTap(
          '지난 약으로 옮기기',
          label: '${med.name} 지난 약으로 옮기기',
          size: Sz.of(context).big ? 16 : 13,
          onTap: () => moveToPast(context, med),
        ),
        RefillButton(med),
      ],
    ),
  );
}

/// 마지막 것을 먹은 뒤 한 번 묻는다. 저절로 옮기지는 않는다.
Future<void> askDone(BuildContext context, Med med) async {
  final s = Sz.of(context);
  final choice = await showDialog<String>(
    context: context,
    barrierColor: const Color(0x804A2F1D),
    builder: (context) => Dialog(
      backgroundColor: Colors.white,
      insetPadding: const EdgeInsets.all(20),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
      constraints: BoxConstraints(
        minWidth: s.dialogWidth,
        maxWidth: s.dialogWidth * MediaQuery.textScalerOf(context).scale(10) / 10,
      ),
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(14, 16, 14, 6),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              '다 드셨네요!\n지난 약으로 옮길까요?',
              textAlign: TextAlign.center,
              style: ts(s.dialogTitle, weight: bold),
            ),
            const SizedBox(height: 5),
            Text(
              med.name,
              textAlign: TextAlign.center,
              style: ts(s.dialogName, weight: bold),
            ),
            Text(
              '먹은 기록은 그대로 남아요.\n더 받으셨으면 채울 수 있어요.',
              textAlign: TextAlign.center,
              style: ts(s.dialogText, color: C.sub, height: 1.5),
            ),
            const SizedBox(height: 10),
            WideButton(
              '지난 약으로 옮기기',
              height: s.big ? 44 : 42,
              size: s.dialogButton,
              onTap: () => Navigator.pop(context, 'move'),
            ),
            TextTap(
              '약 채우기',
              color: C.orange,
              weight: bold,
              size: s.dialogButton - 1,
              onTap: () => Navigator.pop(context, 'refill'),
            ),
            TextTap('나중에', size: s.dialogButton - 1, onTap: () => Navigator.pop(context)),
          ],
        ),
      ),
    ),
  );
  if (!context.mounted) return;
  if (choice == 'move') await moveToPast(context, med);
  if (choice == 'refill' && context.mounted) await refillMed(context, med);
}
