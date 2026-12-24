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
  const MedForm({super.key, this.med, this.kind = MedKind.daily});
  final Med? med;

  /// 새 약을 담을 때 처음 골라 둘 종류.
  final MedKind kind;

  static Future<void> open(BuildContext context, [Med? med, MedKind kind = MedKind.daily]) async {
    final store = StoreScope.of(context), nav = Navigator.of(context);
    final added = await nav.push(
      MaterialPageRoute<bool>(
        builder: (_) => MedForm(med: med, kind: kind),
      ),
    );
    if (added != true) return;
    // 알림 권한은 온보딩에서만 묻는다. 여기서는 제시간에 알림만 한 번 권한다.
    if (nav.mounted && store.shouldOfferExact) await offerExactAlarms(nav.context, store);
  }

  @override
  State<MedForm> createState() => _MedFormState();
}

class _MedFormState extends State<MedForm> {
  late final _name = TextEditingController(text: widget.med?.name);
  late final _stock = TextEditingController(text: amountText(widget.med?.stock ?? 30 * amountScale));
  late int _dose = widget.med?.dose ?? amountScale;
  late String _unit = widget.med?.unit ?? '정';

  /// mL처럼 양을 직접 적는 단위에서 쓴다.
  late final _doseText = TextEditingController(text: amountText(_dose));
  late String _meal = widget.med?.meal ?? '식후';

  /// 비상약인지. 저장한 뒤에는 바꿀 수 없다.
  late bool _rescue = widget.med?.rescue ?? widget.kind == MedKind.asNeeded;
  late int _gap = widget.med?.gap ?? 0;
  late Set<Slot> _slots = {...?widget.med?.slots};
  late Set<int> _days = {...widget.med?.days ?? everyDay};

  /// 먹기 시작하는 날. null이면 새 약은 오늘, 고칠 때는 전 그대로.
  String? _start;
  bool _editTimes = false, _saving = false;

  @override
  void dispose() {
    _name.dispose();
    _stock.dispose();
    _doseText.dispose();
    super.dispose();
  }

  int get _stockValue => parseAmount(_stock.text) ?? 0;
  bool get _ready =>
      _name.text.trim().isNotEmpty && doseFits(_dose, _unit) && (_rescue || (_slots.isNotEmpty && _days.isNotEmpty));

  /// 단위를 바꾼다. 그 단위에서 안 되는 양(예: 반 알에서 캡슐)이면 1로 맞춘다.
  void _setUnit(String unit) => setState(() {
    _unit = unit;
    if (!doseFits(_dose, unit)) _dose = amountScale;
    _doseText.text = amountText(_dose);
  });

  Future<void> _pickOtherUnit() async {
    final unit = await showDialog<String>(
      context: context,
      barrierColor: const Color(0x804A2F1D),
      builder: (_) => _UnitDialog(current: units.contains(_unit) ? null : _unit),
    );
    if (unit != null) _setUnit(unit);
  }

  void _toggle(Slot slot) => setState(() {
    if (_slots.contains(slot)) {
      _slots = {..._slots}..remove(slot);
    } else if (slot == Slot.anytime) {
      _slots = {slot};
    } else {
      _slots = {..._slots, slot}..remove(Slot.anytime);
    }
  });

  /// "오늘 (12월 22일)", "12월 20일 일요일", 해가 다르면 "2025년 12월 30일 화요일".
  static String _startText(String day, String today) => day == today
      ? '오늘 (${shortDate(today)})'
      : '${day.substring(0, 4) == today.substring(0, 4) ? '' : '${dayDate(day).year}년 '}${shortDate(day)} ${weekdayOf(day)}요일';

  List<Slot> get _slotList => [
    for (final s in Slot.values)
      if (_slots.contains(s)) s,
  ];
  List<int> get _dayList => [
    for (final d in everyDay)
      if (_days.contains(d)) d,
  ];

  /// 1년 전부터 1년 뒤까지 고를 수 있다.
  Future<void> _pickStart(String today, String current) async {
    final t = dayDate(today);
    final picked = await showDatePicker(
      context: context,
      initialDate: dayDate(current),
      firstDate: DateTime(t.year - 1, t.month, t.day),
      lastDate: DateTime(t.year + 1, t.month, t.day),
      helpText: '먹기 시작하는 날',
      confirmText: '확인',
      cancelText: '닫기',
    );
    if (picked != null) setState(() => _start = dayKey(picked));
  }

  /// 새로 생기는 지난 날을 먹은 걸로 채울지 묻는다. 창 밖을 누르거나 뒤로 가면 null(저장하지 않음).
  Future<bool?> _askFill(List<(String, Slot)> past, String today) {
    final s = Sz.of(context), from = past.first.$1, to = past.last.$1;
    String word(String day) => day == addDays(today, -1) ? '어제' : shortDate(day);
    final title = from == to
        ? '${word(to)}${to == addDays(today, -1) ? '' : '에'} 드셨나요?'
        : '${shortDate(from)}부터 ${word(to)}까지 드셨나요?';
    return showDialog<bool>(
      context: context,
      barrierColor: const Color(0x804A2F1D),
      builder: (context) => Dialog(
        backgroundColor: Colors.white,
        insetPadding: const EdgeInsets.all(20),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
        constraints: const BoxConstraints(maxWidth: 320),
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(18, 22, 18, 8),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                title,
                textAlign: TextAlign.center,
                style: ts(s.big ? 22 : 19, weight: bold, height: 1.35),
              ),
              const SizedBox(height: 8),
              Text(
                '지난 날 ${past.length}번을 먹은 걸로 채울 수 있어요.\n지금 남은 양은 줄지 않아요.',
                textAlign: TextAlign.center,
                style: ts(s.big ? 17 : 14, color: C.sub, height: 1.5),
              ),
              const SizedBox(height: 16),
              WideButton('모두 먹었어요', onTap: () => Navigator.pop(context, true)),
              const SizedBox(height: 2),
              TextTap('직접 체크할게요', size: s.big ? 17 : 14, color: C.chestnut, onTap: () => Navigator.pop(context, false)),
            ],
          ),
        ),
      ),
    );
  }

  Future<void> _save() async {
    final name = _name.text.trim();
    if (name.isEmpty) return showToast(context, '약 이름을 적어 주세요');
    if (!_rescue && _slots.isEmpty) return showToast(context, '먹는 때를 하나 이상 골라 주세요');
    if (!_rescue && _days.isEmpty) return showToast(context, '먹는 요일을 하나 이상 골라 주세요');
    if (!doseFits(_dose, _unit)) return showToast(context, '한 번에 먹는 양을 0보다 크게 적어 주세요');
    if (_saving) return;
    final store = StoreScope.of(context), med = widget.med;
    var fill = false;
    if (!_rescue) {
      // 시작하는 날이 지난 날이라 기록 없는 날이 새로 생기면, 먹은 걸로 채울지 먼저 묻는다.
      final past = store.newPastDoses(med, store.plannedSchedules(med, _slotList, _dayList, _start));
      if (past.isNotEmpty) {
        final answer = await _askFill(past, store.today);
        if (answer == null || !mounted) return;
        fill = answer;
      }
    }
    _saving = true;
    if (_rescue) {
      await store.saveRescueMed(med, name: name, dose: _dose, unit: _unit, stock: _stockValue, gap: _gap);
      if (!mounted) return;
      showToast(context, med == null ? '$name 비상약에 넣었어요' : '수정했어요');
      return Navigator.pop(context, false);
    }
    final undoFill = await store.saveMed(
      med,
      name: name,
      dose: _dose,
      unit: _unit,
      meal: _meal,
      stock: _stockValue,
      slots: _slotList,
      days: _dayList,
      start: _start,
      fillPast: fill,
    );
    if (!mounted) return;
    showToast(
      context,
      undoFill != null
          ? '지난 날을 먹은 걸로 채웠어요'
          : med == null
          ? '$name 등록 완료! 하루 ${_slots.length}번'
          : '수정했어요',
      undoFill,
    );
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
    final today = StoreScope.of(context).today, old = widget.med;
    final start = _start ?? old?.startDay ?? today;
    // 지금 적은 대로면 언제까지 먹을 수 있는지 바로 보여 준다.
    final supply = !_ready || _rescue
        ? null
        : Med(
            id: old?.id ?? 0,
            name: '',
            dose: _dose,
            unit: _unit,
            meal: _meal,
            stock: _stockValue,
            schedules: StoreScope.of(context).plannedSchedules(old, _slotList, _dayList, _start),
          ).supply(today);
    final otherUnit = !units.contains(_unit);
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
                      widget.med == null
                          ? '약 추가'
                          : _rescue
                          ? '비상약 수정'
                          : '약 수정',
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
                    if (widget.med == null)
                      Padding(
                        padding: const EdgeInsets.only(top: 8),
                        child: _KindToggle(rescue: _rescue, onChanged: (v) => setState(() => _rescue = v)),
                      ),
                    label('약 이름'),
                    _Field(
                      controller: _name,
                      label: '약 이름',
                      hint: _rescue ? '예: 두통약' : '예: 혈압약',
                      formatters: [LengthLimitingTextInputFormatter(40)],
                      onChanged: (_) => setState(() {}),
                    ),
                    label('한 번에 먹는 양'),
                    _Options(
                      children: [
                        for (final u in units) ChoiceBox(text: u, on: u == _unit, onTap: () => _setUnit(u)),
                        // 고른 뒤에는 그 단위가 이 자리에 보이고, 다시 누르면 바꿀 수 있다.
                        ChoiceBox(
                          text: otherUnit ? _unit : '기타',
                          label: otherUnit ? '$_unit, 다른 단위 고르기' : '기타 단위 고르기',
                          on: otherUnit,
                          onTap: _pickOtherUnit,
                        ),
                      ],
                    ),
                    const SizedBox(height: 8),
                    Row(
                      children: [
                        if (_unit == 'mL')
                          SizedBox(
                            width: 120,
                            child: _Field(
                              controller: _doseText,
                              label: '한 번에 먹는 양',
                              number: true,
                              formatters: [_amountFormatter],
                              onChanged: (t) => setState(() => _dose = parseAmount(t) ?? 0),
                            ),
                          )
                        else
                          _Stepper(value: _dose, step: doseStep(_unit), onChanged: (v) => setState(() => _dose = v)),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Text(
                            _dose > 0 ? '한 번에 ${doseLabel(_dose, _unit)}' : _unit,
                            style: ts(s.big ? 17 : 13, color: C.sub),
                          ),
                        ),
                      ],
                    ),
                    if (!_rescue) ...[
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
                            _Badge(_slots.isEmpty ? '골라 주세요' : '하루 ${_slots.length}번', on: _slots.isNotEmpty),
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
                      Padding(
                        padding: const EdgeInsets.only(top: 10),
                        child: Row(
                          children: [
                            Expanded(
                              child: Wrap(
                                crossAxisAlignment: WrapCrossAlignment.center,
                                spacing: 8,
                                children: [
                                  Text('먹는 요일', style: ts(s.body, weight: bold)),
                                  // 일곱 개가 아니면 몇 개를 골랐는지 알려 준다.
                                  if (_days.isEmpty)
                                    Text('요일을 골라 주세요', style: ts(s.big ? 15 : 12, color: C.orange))
                                  else if (_days.length < 7)
                                    Text('주 ${_days.length}일', style: hint),
                                ],
                              ),
                            ),
                            // 켜면 일곱 요일 모두, 끄면 모두 해제. 요일을 하나라도 빼면 저절로 꺼진다.
                            MergeSemantics(
                              child: GestureDetector(
                                behavior: HitTestBehavior.opaque,
                                onTap: () => setState(() => _days = _days.length == 7 ? {} : {...everyDay}),
                                child: ConstrainedBox(
                                  constraints: const BoxConstraints(minHeight: 48),
                                  child: Row(
                                    mainAxisSize: MainAxisSize.min,
                                    children: [
                                      Text('매일', style: ts(s.body, weight: FontWeight.w500)),
                                      const SizedBox(width: 6),
                                      AppSwitch(
                                        value: _days.length == 7,
                                        onChanged: (on) => setState(() => _days = on ? {...everyDay} : {}),
                                      ),
                                    ],
                                  ),
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                      Row(
                        children: [
                          for (final d in everyDay)
                            Expanded(
                              child: _DayButton(
                                weekdays[d - 1],
                                on: _days.contains(d),
                                onTap: () =>
                                    setState(() => _days = _days.contains(d) ? ({..._days}..remove(d)) : {..._days, d}),
                              ),
                            ),
                        ],
                      ),
                      label('먹기 시작하는 날'),
                      Tap(
                        label: '먹기 시작하는 날, ${_startText(start, today)}, 누르면 바꾸기',
                        onTap: () => _pickStart(today, start),
                        child: Container(
                          width: double.infinity,
                          constraints: const BoxConstraints(minHeight: 48),
                          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                          decoration: BoxDecoration(
                            color: Colors.white,
                            border: Border.all(color: C.line),
                            borderRadius: BorderRadius.circular(12),
                          ),
                          child: Row(
                            children: [
                              Expanded(child: Text(_startText(start, today), style: ts(s.big ? 20 : 15))),
                              const Icon(Icons.calendar_today_outlined, size: 20, color: C.sub),
                            ],
                          ),
                        ),
                      ),
                      label('식사'),
                      _Options(
                        children: [
                          for (final x in meals)
                            ChoiceBox(text: x, on: x == _meal, onTap: () => setState(() => _meal = x)),
                        ],
                      ),
                    ] else ...[
                      Padding(
                        padding: const EdgeInsets.only(top: 18, bottom: 8),
                        child: Text.rich(
                          TextSpan(
                            children: [
                              TextSpan(
                                text: '다시 먹기까지 간격',
                                style: ts(s.body, weight: bold),
                              ),
                              TextSpan(text: '  (선택)', style: hint),
                            ],
                          ),
                        ),
                      ),
                      _Options(
                        children: [
                          for (final g in gapChoices)
                            ChoiceBox(
                              text: g == 0 ? '없음' : '$g시간',
                              on: g == _gap,
                              violet: true,
                              onTap: () => setState(() => _gap = g),
                            ),
                        ],
                      ),
                      const SizedBox(height: 8),
                      Text('먹을 때만 기록해요. 간격은 약 설명서를 보고 직접 골라 주세요. 앱은 알려 주기만 해요.', style: hint),
                    ],
                    label('지금 남은 양'),
                    Row(
                      children: [
                        SizedBox(
                          width: 120,
                          child: _Field(
                            controller: _stock,
                            label: '지금 남은 양',
                            number: true,
                            formatters: [_amountFormatter],
                            onChanged: (_) => setState(() {}),
                          ),
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Text(_unit, style: ts(s.big ? 17 : 13, color: C.sub)),
                        ),
                      ],
                    ),
                    if (supply != null)
                      Padding(
                        padding: const EdgeInsets.only(top: 8),
                        child: Text(
                          supply.text,
                          style: ts(
                            s.big ? 17 : 14,
                            color: supply.low ? C.orange : C.chestnut,
                            weight: FontWeight.w500,
                          ),
                        ),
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
            children: [WideButton('저장하기', dim: !_ready, color: _rescue ? C.violet : C.acorn, onTap: _save)],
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
    this.autofocus = false,
  });
  final TextEditingController controller;
  final String label;
  final String? hint;
  final bool number, autofocus;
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
        autofocus: autofocus,
        keyboardType: number ? const TextInputType.numberWithOptions(decimal: true) : TextInputType.text,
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

/// 숫자와 소수 한 자리까지만 적게 한다.
final _amountFormatter = TextInputFormatter.withFunction(
  (old, next) => RegExp(r'^\d{0,4}(\.\d?)?$').hasMatch(next.text) ? next : old,
);

/// 양을 [step]씩 바꾼다(10배 한 정수). 가장 적은 양은 한 [step]이다.
class _Stepper extends StatelessWidget {
  const _Stepper({required this.value, required this.step, required this.onChanged});
  final int value, step;
  final ValueChanged<int> onChanged;
  static const _max = 99 * amountScale;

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
            onTap: () => onChanged(value - step < step ? step : value - step),
            child: const Icon(Icons.remove, size: 18, color: C.text),
          ),
          ConstrainedBox(
            constraints: const BoxConstraints(minWidth: 30),
            child: Text(
              amountText(value),
              textAlign: TextAlign.center,
              style: ts(s.big ? 19 : 15, weight: bold),
            ),
          ),
          Tap(
            label: '늘리기',
            min: 46,
            onTap: () => onChanged(value + step > _max ? _max : value + step),
            child: const Icon(Icons.add, size: 18, color: C.text),
          ),
        ],
      ),
    );
  }
}

/// [기타]를 눌렀을 때: mL, 방울, 번, 장 또는 직접 입력. 고른 단위를 돌려준다.
class _UnitDialog extends StatefulWidget {
  const _UnitDialog({this.current});

  /// 지금 고른 기타 단위. 목록에 없는 단위면 직접 입력 칸에 채워 둔다.
  final String? current;

  @override
  State<_UnitDialog> createState() => _UnitDialogState();
}

class _UnitDialogState extends State<_UnitDialog> {
  late final bool _startCustom = widget.current != null && !moreUnits.contains(widget.current);
  late final _text = TextEditingController(text: _startCustom ? widget.current : '');
  late bool _custom = _startCustom;

  @override
  void dispose() {
    _text.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final s = Sz.of(context), typed = _text.text.trim();
    return Dialog(
      backgroundColor: Colors.white,
      insetPadding: const EdgeInsets.all(20),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
      constraints: const BoxConstraints(maxWidth: 320),
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(16, 20, 16, 8),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              '단위 고르기',
              textAlign: TextAlign.center,
              style: ts(s.dialogTitle + 2, weight: bold),
            ),
            const SizedBox(height: 12),
            _Options(
              children: [
                for (final u in moreUnits)
                  ChoiceBox(text: u, on: u == widget.current && !_custom, onTap: () => Navigator.pop(context, u)),
              ],
            ),
            const SizedBox(height: 8),
            ChoiceBox(text: '직접 입력', on: _custom, onTap: () => setState(() => _custom = true)),
            if (_custom) ...[
              const SizedBox(height: 10),
              _Field(
                controller: _text,
                label: '단위 직접 입력',
                hint: '예: 스푼',
                autofocus: true,
                formatters: [LengthLimitingTextInputFormatter(customUnitMax)],
                onChanged: (_) => setState(() {}),
              ),
              const SizedBox(height: 4),
              Text('$customUnitMax자까지 적을 수 있어요', style: ts(s.big ? 15 : 12, color: C.sub)),
              const SizedBox(height: 10),
              WideButton(
                '이 단위로 할게요',
                dim: typed.isEmpty,
                height: 48,
                size: s.dialogButton + 1,
                onTap: () => typed.isEmpty ? null : Navigator.pop(context, typed),
              ),
            ],
            TextTap('닫기', size: s.dialogButton, color: C.chestnut, onTap: () => Navigator.pop(context)),
          ],
        ),
      ),
    );
  }
}

/// 고르는 칸 묶음. 글씨가 크면 한 줄에 두 개씩 놓아 글이 잘리지 않게 한다.
class _Options extends StatelessWidget {
  const _Options({required this.children});
  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    Widget row(List<Widget> items) => IntrinsicHeight(
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          for (final (i, c) in items.indexed) ...[if (i > 0) const SizedBox(width: 6), Expanded(child: c)],
        ],
      ),
    );
    final perRow = Sz.stacked(context) && children.length == 4 ? 2 : children.length;
    return Column(
      children: [
        for (var i = 0; i < children.length; i += perRow) ...[
          if (i > 0) const SizedBox(height: 8),
          row(children.sublist(i, i + perRow > children.length ? children.length : i + perRow)),
        ],
      ],
    );
  }
}

class ChoiceBox extends StatelessWidget {
  const ChoiceBox({
    super.key,
    required this.text,
    this.sub,
    this.label,
    required this.on,
    required this.onTap,
    this.violet = false,
  });
  final String text;
  final String? sub, label;
  final bool on;

  /// 비상약 쪽 칸은 보라색으로 고른다.
  final bool violet;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final s = Sz.of(context);
    final strong = violet ? C.violet : C.chestnut;
    final color = on ? strong : C.text;
    return Tap(
      min: 0,
      label: label,
      selected: on,
      onTap: onTap,
      child: Container(
        width: double.infinity,
        constraints: const BoxConstraints(minHeight: 48),
        padding: const EdgeInsets.symmetric(horizontal: 2, vertical: 6),
        decoration: BoxDecoration(
          color: on ? (violet ? C.violetSoft : C.kernel) : Colors.white,
          border: Border.all(color: on ? strong : C.line),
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
                child: Text(sub!, style: ts(s.big ? 15 : 11, color: on ? strong : C.sub)),
              ),
          ],
        ),
      ),
    );
  }
}

/// 제목 옆의 작은 표시(하루 2번, 매일, 주 3일).
class _Badge extends StatelessWidget {
  const _Badge(this.text, {required this.on});
  final String text;
  final bool on;

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 3),
    decoration: BoxDecoration(color: on ? C.chestnut : C.line, borderRadius: BorderRadius.circular(99)),
    child: Text(
      text,
      style: ts(Sz.of(context).big ? 15 : 12, color: on ? Colors.white : C.sub, weight: bold),
    ),
  );
}

/// 요일 하나를 고르는 동그란 버튼.
class _DayButton extends StatelessWidget {
  const _DayButton(this.text, {required this.on, required this.onTap});
  final String text;
  final bool on;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Tap(
    min: 0,
    label: '$text요일',
    selected: on,
    onTap: onTap,
    child: Padding(
      padding: const EdgeInsets.symmetric(horizontal: 2, vertical: 2),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 48, minHeight: 44),
        child: AspectRatio(
          aspectRatio: 1,
          child: Container(
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              color: on ? C.chestnut : Colors.white,
              border: Border.all(color: on ? C.chestnut : C.line),
            ),
            child: Center(
              child: FittedBox(
                fit: BoxFit.scaleDown,
                child: Text(
                  text,
                  style: ts(
                    Sz.of(context).big ? 18 : 15,
                    color: on ? Colors.white : C.text,
                    weight: on ? bold : FontWeight.w400,
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    ),
  );
}

/// 약 추가 맨 위의 "평소 먹는 약 | 비상약" 전환. 적던 이름과 양은 그대로 둔다.
class _KindToggle extends StatelessWidget {
  const _KindToggle({required this.rescue, required this.onChanged});
  final bool rescue;
  final ValueChanged<bool> onChanged;

  @override
  Widget build(BuildContext context) {
    final s = Sz.of(context);
    Widget side(String text, bool value) => Expanded(
      child: Tap(
        min: 0,
        selected: rescue == value,
        onTap: () => onChanged(value),
        child: Container(
          width: double.infinity,
          constraints: const BoxConstraints(minHeight: 44),
          padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 8),
          decoration: BoxDecoration(
            color: rescue == value ? Colors.white : null,
            borderRadius: BorderRadius.circular(9),
            boxShadow: rescue == value
                ? const [BoxShadow(color: Color(0x14000000), blurRadius: 3, offset: Offset(0, 1))]
                : null,
          ),
          child: Center(
            child: FittedBox(
              fit: BoxFit.scaleDown,
              child: Text(
                text,
                style: ts(
                  s.big ? 18 : 14,
                  color: rescue == value ? (value ? C.violet : C.text) : C.sub,
                  weight: rescue == value ? bold : FontWeight.w400,
                ),
              ),
            ),
          ),
        ),
      ),
    );
    return Container(
      padding: const EdgeInsets.all(4),
      decoration: BoxDecoration(color: const Color(0xFFF1E3CC), borderRadius: BorderRadius.circular(12)),
      child: Row(children: [side('평소 먹는 약', false), side('비상약', true)]),
    );
  }
}
