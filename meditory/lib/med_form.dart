import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import 'model.dart';
import 'store.dart';
import 'theme.dart';
import 'time_editor.dart';
import 'widgets.dart';

/// "제시간에 알림" 권한을 왜 켜는지 알려 주고, 원하면 폰 설정으로 보낸다.
Future<void> offerExactAlarms(BuildContext context, Store store) async {
  final s = Sz.of(context);
  final accept = await showDialog<bool>(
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
              '약 시간에 딱 맞춰\n알려 드릴까요?',
              textAlign: TextAlign.center,
              style: ts(s.big ? 22 : 19, weight: bold),
            ),
            const SizedBox(height: 8),
            Text(
              '지금은 폰이 알림을 한 시간까지 늦출 수 있어요.\n다음 화면에서 스위치를 켜 주세요.',
              textAlign: TextAlign.center,
              style: ts(s.big ? 17 : 14, color: C.sub, height: 1.5),
            ),
            const SizedBox(height: 16),
            WideButton('켜러 가기', onTap: () => Navigator.pop(context, true)),
            const SizedBox(height: 4),
            TextTap('나중에 할게요', size: s.big ? 17 : 14, color: C.chestnut, onTap: () => Navigator.pop(context, false)),
          ],
        ),
      ),
    ),
  );
  await store.answerExactOffer(accept: accept ?? false);
}

/// 02 약 추가·수정
class MedForm extends StatefulWidget {
  const MedForm({super.key, this.med});
  final Med? med;

  static Future<void> open(BuildContext context, [Med? med]) async {
    final store = StoreScope.of(context), nav = Navigator.of(context);
    final added = await nav.push(MaterialPageRoute<bool>(builder: (_) => MedForm(med: med)));
    if (added != true) return;
    // 처음 약을 담은 뒤에 물어야 왜 필요한지 알 수 있다. 이미 정했으면 폰이 다시 묻지 않는다.
    if (store.data.alarm && !store.notificationsAllowed) await store.askNotifications();
    if (nav.mounted && store.shouldOfferExact) await offerExactAlarms(nav.context, store);
  }

  @override
  State<MedForm> createState() => _MedFormState();
}

class _MedFormState extends State<MedForm> {
  late final _name = TextEditingController(text: widget.med?.name);
  late final _stock = TextEditingController(text: '${widget.med?.stock ?? 30}');
  late int _dose = widget.med?.dose ?? 1;
  late String _unit = widget.med?.unit ?? '정';
  late String _meal = widget.med?.meal ?? '식후';
  late Set<Slot> _slots = {...?widget.med?.slots};
  bool _editTimes = false, _saving = false;

  @override
  void dispose() {
    _name.dispose();
    _stock.dispose();
    super.dispose();
  }

  int get _stockValue => int.tryParse(_stock.text) ?? 0;
  bool get _ready => _name.text.trim().isNotEmpty && _slots.isNotEmpty;

  void _toggle(Slot slot) => setState(() {
    if (_slots.contains(slot)) {
      _slots = {..._slots}..remove(slot);
    } else if (slot == Slot.anytime) {
      _slots = {slot};
    } else {
      _slots = {..._slots, slot}..remove(Slot.anytime);
    }
  });

  Future<void> _save() async {
    final name = _name.text.trim();
    if (name.isEmpty) return showToast(context, '약 이름을 적어 주세요');
    if (_slots.isEmpty) return showToast(context, '먹는 때를 하나 이상 골라 주세요');
    if (_saving) return;
    _saving = true;
    final store = StoreScope.of(context), med = widget.med;
    await store.saveMed(
      med,
      name: name,
      dose: _dose,
      unit: _unit,
      meal: _meal,
      stock: _stockValue,
      slots: [
        for (final s in Slot.values)
          if (_slots.contains(s)) s,
      ],
    );
    if (!mounted) return;
    showToast(context, med == null ? '$name 등록 완료! 하루 ${_slots.length}번' : '수정했어요');
    Navigator.pop(context, med == null);
  }

  Future<void> _delete() async {
    final store = StoreScope.of(context);
    final undo = await store.deleteMed(widget.med!);
    if (!mounted) return;
    showToast(context, '${widget.med!.name} 삭제했어요', undo);
    Navigator.pop(context);
  }

  @override
  Widget build(BuildContext context) {
    final data = StoreScope.of(context).data, s = Sz.of(context);
    final days = _slots.isEmpty ? null : _stockValue ~/ (_dose * _slots.length);
    Widget label(String text) => Padding(
      padding: const EdgeInsets.only(top: 18, bottom: 8),
      child: Text(text, style: ts(s.body, weight: bold)),
    );
    final hint = ts(s.big ? 15 : 12, color: C.sub);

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
                    onTap: () => Navigator.pop(context),
                    child: const Icon(Icons.arrow_back_ios_new, size: 20, color: C.text),
                  ),
                  Expanded(
                    child: Text(
                      widget.med == null ? '약 추가' : '약 수정',
                      textAlign: TextAlign.center,
                      style: ts(s.big ? 20 : 17, weight: bold),
                    ),
                  ),
                  const SizedBox(width: 56),
                ],
              ),
              Expanded(
                child: ListView(
                  padding: const EdgeInsets.fromLTRB(20, 0, 20, 24),
                  keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
                  children: [
                    label('약 이름'),
                    _Field(
                      controller: _name,
                      label: '약 이름',
                      hint: '예: 혈압약',
                      formatters: [LengthLimitingTextInputFormatter(40)],
                      onChanged: (_) => setState(() {}),
                    ),
                    label('한 번에 먹는 양'),
                    _Options(
                      leading: _Stepper(value: _dose, onChanged: (v) => setState(() => _dose = v)),
                      children: [
                        for (final u in units)
                          ChoiceBox(text: u, on: u == _unit, onTap: () => setState(() => _unit = u)),
                      ],
                    ),
                    Padding(
                      padding: const EdgeInsets.only(top: 8),
                      child: Wrap(
                        alignment: WrapAlignment.spaceBetween,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        children: [
                          Wrap(
                            crossAxisAlignment: WrapCrossAlignment.center,
                            children: [
                              Text('먹는 때', style: ts(s.body, weight: bold)),
                              TextTap(
                                _editTimes ? '시간 수정 닫기' : '시간 수정',
                                color: C.chestnut,
                                onTap: () => setState(() => _editTimes = !_editTimes),
                              ),
                            ],
                          ),
                          Container(
                            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 3),
                            decoration: BoxDecoration(
                              color: _slots.isEmpty ? C.line : C.chestnut,
                              borderRadius: BorderRadius.circular(99),
                            ),
                            child: Text(
                              _slots.isEmpty ? '골라 주세요' : '하루 ${_slots.length}번',
                              style: ts(s.big ? 15 : 12, color: _slots.isEmpty ? C.sub : Colors.white, weight: bold),
                            ),
                          ),
                        ],
                      ),
                    ),
                    if (_editTimes)
                      Padding(
                        padding: const EdgeInsets.only(bottom: 12),
                        child: SoftCard(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              const TimeEditor(),
                              Text('바꾼 시간은 다른 약에도 같이 적용돼요', style: hint),
                            ],
                          ),
                        ),
                      ),
                    _Options(
                      children: [
                        for (final x in Slot.values)
                          ChoiceBox(
                            text: x.label,
                            sub: data.slotText(x),
                            on: _slots.contains(x),
                            onTap: () => _toggle(x),
                          ),
                      ],
                    ),
                    const SizedBox(height: 8),
                    Text(
                      _slots.contains(Slot.anytime) ? '시간 상관없이 편할 때 하루 한 번 먹는 약이에요' : '아침·점심·저녁은 여러 개 고를 수 있어요',
                      style: hint,
                    ),
                    label('식사'),
                    _Options(
                      children: [
                        for (final x in meals)
                          ChoiceBox(text: x, on: x == _meal, onTap: () => setState(() => _meal = x)),
                      ],
                    ),
                    label('지금 남은 양'),
                    Row(
                      children: [
                        SizedBox(
                          width: 120,
                          child: _Field(
                            controller: _stock,
                            label: '지금 남은 양',
                            number: true,
                            formatters: [FilteringTextInputFormatter.digitsOnly, LengthLimitingTextInputFormatter(4)],
                            onChanged: (_) => setState(() {}),
                          ),
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Text(
                            '$_unit${days == null ? '' : ' · 약 $days일치'}',
                            style: ts(s.big ? 17 : 13, color: C.sub),
                          ),
                        ),
                      ],
                    ),
                    if (widget.med != null)
                      Padding(
                        padding: const EdgeInsets.only(top: 22),
                        child: Center(
                          child: TextTap('이 약 삭제하기', color: C.red, onTap: _delete),
                        ),
                      ),
                  ],
                ),
              ),
            ],
          ),
        ),
        bottomNavigationBar: SafeArea(
          minimum: const EdgeInsets.fromLTRB(20, 8, 20, 16),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [WideButton('저장하기', dim: !_ready, onTap: _save)],
          ),
        ),
      ),
    );
  }
}

class _Field extends StatelessWidget {
  const _Field({
    required this.controller,
    required this.label,
    required this.onChanged,
    required this.formatters,
    this.hint,
    this.number = false,
  });
  final TextEditingController controller;
  final String label;
  final String? hint;
  final bool number;
  final List<TextInputFormatter> formatters;
  final ValueChanged<String> onChanged;

  @override
  Widget build(BuildContext context) {
    final s = Sz.of(context);
    OutlineInputBorder border(Color c) => OutlineInputBorder(
      borderRadius: BorderRadius.circular(12),
      borderSide: BorderSide(color: c),
    );
    return Semantics(
      label: label,
      child: TextField(
        controller: controller,
        onChanged: onChanged,
        inputFormatters: formatters,
        keyboardType: number ? TextInputType.number : TextInputType.text,
        textInputAction: TextInputAction.done,
        // 긴 이름도 다 보이게 줄을 늘린다.
        minLines: 1,
        maxLines: number ? 1 : 3,
        onTapOutside: (_) => FocusScope.of(context).unfocus(),
        style: ts(s.big ? 20 : 15),
        decoration: InputDecoration(
          hintText: hint,
          hintStyle: ts(s.big ? 20 : 15, color: C.faint),
          filled: true,
          fillColor: Colors.white,
          contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 13),
          enabledBorder: border(C.line),
          focusedBorder: border(C.chestnut),
        ),
      ),
    );
  }
}

class _Stepper extends StatelessWidget {
  const _Stepper({required this.value, required this.onChanged});
  final int value;
  final ValueChanged<int> onChanged;

  @override
  Widget build(BuildContext context) {
    final s = Sz.of(context);
    return Container(
      decoration: BoxDecoration(
        color: Colors.white,
        border: Border.all(color: C.line),
        borderRadius: BorderRadius.circular(12),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Tap(
            label: '줄이기',
            min: 46,
            onTap: () => onChanged(value > 1 ? value - 1 : 1),
            child: const Icon(Icons.remove, size: 18, color: C.text),
          ),
          ConstrainedBox(
            constraints: const BoxConstraints(minWidth: 24),
            child: Text(
              '$value',
              textAlign: TextAlign.center,
              style: ts(s.big ? 19 : 15, weight: bold),
            ),
          ),
          Tap(
            label: '늘리기',
            min: 46,
            onTap: () => onChanged(value < 99 ? value + 1 : 99),
            child: const Icon(Icons.add, size: 18, color: C.text),
          ),
        ],
      ),
    );
  }
}

/// 고르는 칸 묶음. 글씨가 크면 한 줄에 두 개씩 놓아 글이 잘리지 않게 한다.
class _Options extends StatelessWidget {
  const _Options({this.leading, required this.children});
  final Widget? leading;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    final wide = Sz.stacked(context);
    Widget row(List<Widget> items) => IntrinsicHeight(
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          for (final (i, c) in items.indexed) ...[if (i > 0) const SizedBox(width: 6), Expanded(child: c)],
        ],
      ),
    );
    final perRow = !wide ? children.length : (leading == null && children.length == 4 ? 2 : children.length);
    final rows = Column(
      children: [
        for (var i = 0; i < children.length; i += perRow) ...[
          if (i > 0) const SizedBox(height: 8),
          row(children.sublist(i, i + perRow > children.length ? children.length : i + perRow)),
        ],
      ],
    );
    if (leading == null) return rows;
    if (wide) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [leading!, const SizedBox(height: 8), rows],
      );
    }
    return Row(
      children: [
        leading!,
        const SizedBox(width: 8),
        Expanded(child: rows),
      ],
    );
  }
}

class ChoiceBox extends StatelessWidget {
  const ChoiceBox({super.key, required this.text, this.sub, required this.on, required this.onTap});
  final String text;
  final String? sub;
  final bool on;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final s = Sz.of(context);
    final color = on ? C.chestnut : C.text;
    return Tap(
      min: 0,
      selected: on,
      onTap: onTap,
      child: Container(
        width: double.infinity,
        constraints: const BoxConstraints(minHeight: 48),
        padding: const EdgeInsets.symmetric(horizontal: 2, vertical: 6),
        decoration: BoxDecoration(
          color: on ? C.kernel : Colors.white,
          border: Border.all(color: on ? C.chestnut : C.line),
          borderRadius: BorderRadius.circular(12),
        ),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            FittedBox(
              fit: BoxFit.scaleDown,
              child: Text(
                text,
                style: ts(s.big ? 18 : 14, color: color, weight: on ? bold : FontWeight.w400),
              ),
            ),
            if (sub != null)
              FittedBox(
                fit: BoxFit.scaleDown,
                child: Text(sub!, style: ts(s.big ? 15 : 11, color: on ? C.chestnut : C.sub)),
              ),
          ],
        ),
      ),
    );
  }
}
