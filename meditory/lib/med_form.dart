import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import 'model.dart';
import 'refill.dart';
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
  const MedForm({super.key, this.med, this.kind = MedKind.daily, this.onAddedDaily, this.revive = false});

  /// 지난 약을 다시 먹는다: 같은 설정으로 열되 시작하는 날은 오늘, 남은 양은 빈칸이다.
  /// 저장해야 약통으로 돌아오고, 그냥 나가면 지난 약에 그대로 있다.
  final bool revive;
  final Med? med;

  /// 새 약을 담을 때 처음 골라 둘 종류.
  final MedKind kind;

  /// 평소 먹는 약을 새로 저장할 때마다 부른다.
  final VoidCallback? onAddedDaily;

  /// 지난 약을 다시 먹는 화면을 연다. 저장했으면 true.
  static Future<bool> openRevive(BuildContext context, Med med) async =>
      await Navigator.of(context).push(MaterialPageRoute<bool>(builder: (_) => MedForm(med: med, revive: true))) ??
      false;

  static Future<void> open(BuildContext context, [Med? med, MedKind kind = MedKind.daily]) async {
    final store = StoreScope.of(context), nav = Navigator.of(context);
    var addedDaily = false;
    await nav.push(
      MaterialPageRoute<void>(
        builder: (_) => MedForm(med: med, kind: kind, onAddedDaily: () => addedDaily = true),
      ),
    );
    // 알림 권한은 온보딩에서만 묻는다. 여기서는 제시간에 알림만, 약을 다 담은 뒤에 한 번 권한다.
    if (addedDaily && nav.mounted && store.shouldOfferExact) await offerExactAlarms(nav.context, store);
  }

  @override
  State<MedForm> createState() => _MedFormState();
}

class _MedFormState extends State<MedForm> {
  late final _name = TextEditingController(text: widget.med?.name);
  // 새 약의 남은 양은 빈칸으로 시작한다. 적어야 저장할 수 있다(0도 적은 값이다).
  late final _stock = TextEditingController(
    text: widget.med == null || widget.revive ? '' : amountText(widget.med!.stock),
  );
  late int _dose = widget.med?.dose ?? amountScale;
  late String _unit = widget.med?.unit ?? '정';

  /// mL처럼 양을 직접 적는 단위에서 쓴다.
  late final _doseText = TextEditingController(text: amountText(_dose));
  // 비상약에는 식사가 없다. 약이나 영양제로 바꿀 때는 기본값에서 시작한다.
  late String _meal = (widget.med?.meal.isNotEmpty ?? false) ? widget.med!.meal : '식후';

  /// 비상약인지. 저장한 뒤에는 바꿀 수 없다.
  /// 종류를 바꿔도 적은 것은 모두 그대로 둔다. 저장할 때 지금 고른 종류에 해당하는 값만 쓴다.
  late MedKind _kind = widget.med?.kind ?? widget.kind;
  bool get _rescue => _kind == MedKind.asNeeded;

  /// 저장한 약을 비상약으로, 또는 비상약을 약·영양제로 바꾸는 중. 앞의 약은 지난 약에 남기고 새로 만든다.
  bool get _converting => !widget.revive && widget.med != null && widget.med!.rescue != _rescue;

  /// 먹는 때의 이력을 이어 갈 약. 종류를 바꾸는 중이면 새 약처럼 다룬다.
  Med? get _base => _converting ? null : widget.med;
  late int _gap = widget.med?.gap ?? 0;

  /// 남은 약까지만 먹는 약인지(평소 먹는 약과 영양제만). 처음에는 계속 먹기.
  late bool _finite = widget.med?.finite ?? false;

  /// 처방받은 곳(선택). 종류를 바꾸거나 다시 먹을 때 이어지고, 하나 더 추가할 때는 비운다.
  late final _place = TextEditingController(text: widget.med?.place);
  late Set<Slot> _slots = {...?widget.med?.slots};
  late Set<int> _days = {...widget.med?.days ?? everyDay};

  /// 먹기 시작하는 날. null이면 새 약은 오늘, 고칠 때는 전 그대로.
  String? _start;
  bool _editTimes = false, _saving = false;

  /// 먹는 요일, 시작하는 날, 식사를 펼쳐 보고 있는지. 처음에는 한 줄 요약으로 접어 둔다.
  bool _more = false;

  /// 화면을 열었을 때(또는 하나 더 추가를 시작했을 때)의 값. 바뀐 게 있는지 볼 때 쓴다.
  late String _initial = _snapshot();
  final _scroll = ScrollController();
  final _nameKey = GlobalKey(), _doseKey = GlobalKey(), _slotsKey = GlobalKey();
  final _stockKey = GlobalKey(), _daysKey = GlobalKey();

  String _snapshot() => [
    _kind,
    _name.text.trim(),
    _dose,
    _unit,
    _stock.text.trim(),
    _slotList,
    _dayList,
    _start,
    _meal,
    _gap,
    _place.text.trim(),
    _finite,
  ].join('|');

  bool get _dirty => _snapshot() != _initial;

  @override
  void dispose() {
    _name.dispose();
    _stock.dispose();
    _place.dispose();
    _doseText.dispose();
    _scroll.dispose();
    super.dispose();
  }

  /// 적지 않았으면 null. 0은 적은 값이다.
  int? get _stockValue => parseAmount(_stock.text);

  /// 빠진 칸: 알려 줄 말, 그 칸의 자리, 접힌 곳에 있는지. 다 적었으면 null.
  (String, GlobalKey, {bool folded})? get _missing {
    if (_name.text.trim().isEmpty) return ('약 이름을 적어 주세요', _nameKey, folded: false);
    if (!doseFits(_dose, _unit)) return ('한 번에 먹는 양을 0보다 크게 적어 주세요', _doseKey, folded: false);
    if (!_rescue && _slots.isEmpty) return ('먹는 때를 하나 이상 골라 주세요', _slotsKey, folded: false);
    if (_stockValue == null) return ('지금 남은 양을 적어 주세요', _stockKey, folded: false);
    if (!_rescue && _days.isEmpty) return ('먹는 요일을 하나 이상 골라 주세요', _daysKey, folded: true);
    return null;
  }

  bool get _ready => _missing == null;

  /// 남은 양 말고, 언제까지인지 계산하는 데 필요한 칸이 비었다.
  bool get _missingExceptStock => !doseFits(_dose, _unit) || (!_rescue && (_slots.isEmpty || _days.isEmpty));

  /// 약 채우기: 새로 받은 양을 남은 양 칸에 더한다. 다른 칸에 적던 것은 그대로 두고, 저장해야 반영된다.
  Future<void> _refill(Supply? Function(int amount) supplyFor) async {
    final amount = await askRefill(
      context,
      name: _name.text.trim().isEmpty ? widget.med!.name : _name.text.trim(),
      unit: _unit,
      stock: _stockValue ?? 0,
      until: supplyFor(0) == null ? null : (total) => supplyFor(total)!.text,
    );
    if (amount == null || !mounted) return;
    setState(() => _stock.text = amountText((_stockValue ?? 0) + amount));
  }

  final _summaryKey = GlobalKey(), _moreEndKey = GlobalKey();

  /// 접힌 칸을 펼치거나 접는다. 펼치면 새로 나온 칸들이 저장하기 버튼에 가리지 않게 아래로 내린다.
  /// 접을 때는 따로 움직이지 않는다.
  Future<void> _toggleMore() async {
    final keyboard = MediaQuery.viewInsetsOf(context).bottom > 0;
    final still = MediaQuery.disableAnimationsOf(context);
    FocusManager.instance.primaryFocus?.unfocus();
    setState(() => _more = !_more);
    if (!_more) return;
    // 키보드가 열려 있었으면 닫힌 뒤의 화면 크기로 잰다.
    if (keyboard) await Future<void>.delayed(const Duration(milliseconds: 300));
    await WidgetsBinding.instance.endOfFrame;
    if (!mounted || !_more || !_scroll.hasClients) return;
    final summary = _summaryKey.currentContext?.findRenderObject();
    final end = _moreEndKey.currentContext?.findRenderObject();
    if (summary is! RenderBox || end is! RenderBox) return;
    final RenderObject? view = RenderAbstractViewport.maybeOf(summary);
    if (view is! RenderBox) return;
    final top = view.localToGlobal(Offset.zero).dy, bottom = top + view.size.height;
    // 펼친 내용이 이미 다 보이면 움직이지 않는다.
    final hidden = end.localToGlobal(Offset.zero).dy + 16 - bottom;
    if (hidden <= 0) return;
    // 누른 요약 칸이 화면 위로 밀려나지 않는 데까지만 내린다(바로 다시 접을 수 있게).
    final room = summary.localToGlobal(Offset.zero).dy - top - 8;
    final by = hidden < room ? hidden : room;
    if (by <= 0) return;
    final to = (_scroll.offset + by).clamp(0.0, _scroll.position.maxScrollExtent);
    if (still) return _scroll.jumpTo(to);
    await _scroll.animateTo(to, duration: const Duration(milliseconds: 300), curve: Curves.easeOut);
  }

  void _goTo(GlobalKey key) => WidgetsBinding.instance.addPostFrameCallback((_) {
    final target = key.currentContext;
    if (target == null) return;
    Scrollable.ensureVisible(
      target,
      alignment: .15,
      duration: Duration(milliseconds: MediaQuery.disableAnimationsOf(context) ? 1 : 250),
    );
  });

  /// 적은 게 있으면 나가기 전에 묻는다. 나가도 되면 true.
  Future<bool> _mayLeave() async =>
      !_dirty || await askBefore(context, title: '저장하지 않고 나갈까요?', message: '적은 내용이 사라져요.', yes: '나가기', keep: '계속 적기');

  /// 새 약을 저장한 직후: 하나 더 추가할지 고른다. 하나 더면 true.
  Future<bool> _askAnother(String name) async {
    final s = Sz.of(context);
    final more = await showDialog<bool>(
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
                // 열 때와 다른 종류로 담았으면 어디에 넣었는지 알려 준다.
                _kind == widget.kind ? '$name\n저장했어요' : '$name\n약통의 ${_kind.label}에 넣었어요',
                textAlign: TextAlign.center,
                style: ts(s.big ? 22 : 19, weight: bold),
              ),
              const SizedBox(height: 8),
              Text(
                '다른 약도 이어서 담을 수 있어요',
                textAlign: TextAlign.center,
                style: ts(s.big ? 17 : 14, color: C.sub),
              ),
              const SizedBox(height: 16),
              WideButton('다 했어요', onTap: () => Navigator.pop(context, false)),
              const SizedBox(height: 2),
              TextTap(
                '하나 더 추가',
                size: s.big ? 17 : 14,
                color: C.chestnut,
                weight: bold,
                onTap: () => Navigator.pop(context, true),
              ),
            ],
          ),
        ),
      ),
    );
    return more ?? false;
  }

  /// 다음 약을 적을 수 있게 비운다. 약 종류와 방금 고른 먹는 때는 그대로 둔다.
  void _startAnother() {
    setState(() {
      _name.clear();
      _stock.clear();
      _place.clear();
      _dose = amountScale;
      _unit = '정';
      _doseText.text = amountText(_dose);
      _days = {...everyDay};
      _start = null;
      _meal = '식후';
      _gap = 0;
      _finite = false;
      _more = false;
      _editTimes = false;
      _saving = false;
      _initial = _snapshot();
    });
    if (_scroll.hasClients) _scroll.jumpTo(0);
  }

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
    // 빠진 칸이 있으면 저장하지 않고, 그 칸으로 옮겨 무엇이 빠졌는지 알린다. 접힌 곳이면 펼친다.
    final missing = _missing;
    if (missing != null) {
      final (message, key, :folded) = missing;
      if (folded && !_more) setState(() => _more = true);
      _goTo(key);
      return showToast(context, message);
    }
    if (_saving) return;
    final name = _name.text.trim(), stock = _stockValue!;
    final store = StoreScope.of(context), med = widget.med;
    if (widget.revive) {
      _saving = true;
      final toast = toaster(context), nav = Navigator.of(context);
      await store.reviveMed(
        med!,
        kind: _kind,
        name: name,
        dose: _dose,
        unit: _unit,
        meal: _meal,
        stock: stock,
        slots: _slotList,
        days: _dayList,
        gap: _gap,
        place: _place.text.trim(),
        finite: _finite,
      );
      toast('$name 약통으로 돌아왔어요', null);
      if (nav.mounted) nav.pop(true);
      return;
    }
    if (_converting) {
      final yes = await askBefore(
        context,
        title: '오늘부터 ${_kind.into} 바꿀까요?',
        name: name,
        message: '지금까지의 기록은 그대로 남아요.\n바꾸기 전 약은 "지난 약"에 남아요.',
        yes: '${_kind.into} 바꾸기',
        // 저장하기를 눌러 연 창이고 되돌릴 수 있으니, 바꾸는 쪽이 큰 버튼이다.
        act: true,
      );
      if (!yes || !mounted || _saving) return;
      _saving = true;
      final toast = toaster(context), nav = Navigator.of(context);
      final undo = await store.convertMed(
        med!,
        kind: _kind,
        name: name,
        dose: _dose,
        unit: _unit,
        meal: _meal,
        stock: stock,
        slots: _slotList,
        days: _dayList,
        start: _start,
        gap: _gap,
        place: _place.text.trim(),
        finite: _finite,
      );
      toast('$name ${_kind.into} 바꿨어요', undo);
      if (nav.mounted) nav.pop();
      return;
    }
    var fill = false;
    if (!_rescue) {
      // 시작하는 날이 지난 날이라 기록 없는 날이 새로 생기면, 먹은 걸로 채울지 먼저 묻는다.
      final past = store.newPastDoses(med, store.plannedSchedules(med, _slotList, _dayList, _start));
      // (종류를 바꾸는 저장은 위에서 끝났다.)
      if (past.isNotEmpty) {
        final answer = await _askFill(past, store.today);
        if (answer == null || !mounted) return;
        fill = answer;
      }
    }
    _saving = true;
    Undo? undoFill;
    if (_rescue) {
      await store.saveRescueMed(
        med,
        name: name,
        dose: _dose,
        unit: _unit,
        stock: stock,
        gap: _gap,
        place: _place.text.trim(),
      );
    } else {
      undoFill = await store.saveMed(
        med,
        kind: _kind,
        place: _place.text.trim(),
        finite: _finite,
        name: name,
        dose: _dose,
        unit: _unit,
        meal: _meal,
        stock: stock,
        slots: _slotList,
        days: _dayList,
        start: _start,
        fillPast: fill,
      );
      if (med == null) widget.onAddedDaily?.call();
    }
    if (!mounted) return;
    if (undoFill != null) showToast(context, '지난 날을 먹은 걸로 채웠어요', undoFill);
    if (med != null) {
      if (undoFill == null) showToast(context, '수정했어요');
      return Navigator.pop(context);
    }
    // 새 약은 저장한 직후에 하나 더 추가할지 고른다. 약은 이미 저장됐고 알림도 잡혔다.
    if (await _askAnother(name)) return _startAnother();
    if (mounted) Navigator.pop(context);
  }

  Future<void> _delete() async {
    final store = StoreScope.of(context), toast = toaster(context), nav = Navigator.of(context);
    final yes = await askBefore(
      context,
      title: '지난 약으로 옮길까요?',
      name: widget.med!.name,
      message: '알림은 멈추고 기록은 남아요.\n약통 위의 "지난 약"에서 다시 볼 수 있어요.',
      yes: '지난 약으로 옮기기',
    );
    if (!yes) return;
    final undo = await store.stopMed(widget.med!);
    toast('${widget.med!.name} 지난 약으로 옮겼어요', undo);
    if (nav.mounted) nav.pop();
  }

  @override
  Widget build(BuildContext context) {
    final data = StoreScope.of(context).data, s = Sz.of(context);
    final today = StoreScope.of(context).today, old = widget.med;
    final start = widget.revive ? today : (_start ?? _base?.startDay ?? today);
    // 지금 적은 대로면 언제까지 먹을 수 있는지 바로 보여 준다.
    final stock = _stockValue;
    // 남은 양이 [amount]일 때 언제까지 먹을 수 있는지. 내 약 카드와 같은 날짜가 나오게,
    // 오늘 이미 먹었거나 건너뛴 때는 뺀다.
    Supply? supplyFor(int amount) {
      if (_missingExceptStock || _rescue) return null;
      final planned = Med(
        id: old?.id ?? 0,
        name: '',
        dose: _dose,
        unit: _unit,
        meal: _meal,
        stock: amount,
        schedules: widget.revive
            ? StoreScope.of(context).revivedSchedules(old!, _slotList, _dayList)
            : StoreScope.of(context).plannedSchedules(_base, _slotList, _dayList, _start),
      );
      final settled = _base == null ? const <Slot>{} : data.settledSlots(_base!.id, today);
      return planned.supply(
        today,
        leftToday: [...planned.slotsOn(today).where((x) => !settled.contains(x) && !data.passed(x))],
      );
    }

    final supply = !_ready || stock == null ? null : supplyFor(stock);
    final otherUnit = !units.contains(_unit);
    // 꼭 적어야 하는 칸은 제목 옆에 빨간 별표를 붙인다(화면 읽기에서는 "필수").
    Widget title(String text, {bool must = false}) => must
        ? Semantics(
            label: '$text, 필수',
            excludeSemantics: true,
            // 좁으면 별표가 아랫줄로 내려갈 뿐, 글자는 잘리지 않는다.
            child: Wrap(
              children: [
                Text(text, style: ts(s.body, weight: bold)),
                Text(
                  ' *',
                  style: ts(s.body, color: C.red, weight: bold),
                ),
              ],
            ),
          )
        : Text(text, style: ts(s.body, weight: bold));
    Widget label(String text, {bool must = false, Key? key}) => Padding(
      key: key,
      padding: const EdgeInsets.only(top: 18, bottom: 8),
      child: Align(
        alignment: Alignment.centerLeft,
        child: title(text, must: must),
      ),
    );
    final hint = ts(s.big ? 15 : 12, color: C.sub);

    // 접어 둔 칸의 한 줄 요약: "매일 · 오늘부터 · 식후", "월·수·금 · 12월 20일부터 · 식전".
    // 처방받은 곳: 안 적어도 된다. 남의 눈에 띄지 않게 접힌 요약에는 넣지 않는다.
    final placeField = [
      label('처방받은 곳 (선택)'),
      _Field(
        key: const Key('place'),
        controller: _place,
        label: '처방받은 곳, 선택',
        hint: '예: 튼튼내과',
        formatters: [LengthLimitingTextInputFormatter(40)],
        onChanged: (_) => setState(() {}),
      ),
    ];
    final summary = _rescue
        ? '' // 비상약에는 이 칸들이 없다
        : [
            _days.isEmpty ? '요일을 골라 주세요' : daysText(_dayList),
            start == today
                ? '오늘부터'
                : '${start.substring(0, 4) == today.substring(0, 4) ? '' : '${dayDate(start).year}년 '}${shortDate(start)}부터',
            _meal,
          ].join(' · ');
    return PopScope(
      // 적은 게 있으면 뒤로 가기 전에 묻는다.
      canPop: !_dirty,
      onPopInvokedWithResult: (didPop, _) async {
        if (didPop) return;
        final nav = Navigator.of(context);
        if (await _mayLeave() && nav.mounted) nav.pop();
      },
      child: AnnotatedRegion<SystemUiOverlayStyle>(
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
                      child: Text(
                        widget.revive
                            ? '다시 먹기'
                            : widget.med == null
                            ? '약 추가'
                            : switch (_kind) {
                                MedKind.asNeeded => '비상약 수정',
                                MedKind.supplement => '영양제 수정',
                                MedKind.daily => '약 수정',
                              },
                        textAlign: TextAlign.center,
                        style: ts(s.big ? 20 : 17, weight: bold),
                      ),
                    ),
                    const SizedBox(width: 56),
                  ],
                ),
                Expanded(
                  child: SingleChildScrollView(
                    controller: _scroll,
                    padding: const EdgeInsets.fromLTRB(20, 0, 20, 24),
                    keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        // 저장한 약도 종류를 바꿀 수 있다. 비상약과 오갈 때는 저장할 때 확인한다.
                        if (!widget.revive || !widget.med!.rescue)
                          Padding(
                            padding: const EdgeInsets.only(top: 8),
                            child: _KindToggle(
                              kind: _kind,
                              kinds: [MedKind.daily, MedKind.supplement, if (!widget.revive) MedKind.asNeeded],
                              onChanged: (v) => setState(() => _kind = v),
                            ),
                          ),
                        Padding(
                          padding: const EdgeInsets.only(top: 10),
                          child: Semantics(
                            label: '필수라고 읽히는 칸은 꼭 적어 주세요',
                            excludeSemantics: true,
                            child: Text.rich(
                              TextSpan(
                                style: hint,
                                children: const [
                                  TextSpan(
                                    text: '*',
                                    style: TextStyle(color: C.red, fontWeight: bold),
                                  ),
                                  TextSpan(text: ' 표시는 꼭 적어 주세요'),
                                ],
                              ),
                            ),
                          ),
                        ),
                        label('약 이름', must: true, key: _nameKey),
                        _Field(
                          controller: _name,
                          label: '약 이름',
                          hint: switch (_kind) {
                            MedKind.asNeeded => '예: 두통약',
                            MedKind.supplement => '예: 비타민D',
                            MedKind.daily => '예: 혈압약',
                          },
                          formatters: [LengthLimitingTextInputFormatter(40)],
                          onChanged: (_) => setState(() {}),
                        ),
                        label('한 번에 먹는 양', must: true, key: _doseKey),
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
                              _Stepper(
                                value: _dose,
                                step: doseStep(_unit),
                                onChanged: (v) => setState(() => _dose = v),
                              ),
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
                            key: _slotsKey,
                            padding: const EdgeInsets.only(top: 8),
                            child: Wrap(
                              alignment: WrapAlignment.spaceBetween,
                              crossAxisAlignment: WrapCrossAlignment.center,
                              children: [
                                Wrap(
                                  crossAxisAlignment: WrapCrossAlignment.center,
                                  children: [
                                    title('먹는 때', must: true),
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
                        label('지금 남은 양', must: true, key: _stockKey),
                        Row(
                          children: [
                            SizedBox(
                              width: 120,
                              child: _Field(
                                key: const Key('stock'),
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
                            // 새로 받은 약을 더한다. 칸에 더한 값이 들어가고, 저장해야 반영된다.
                            if (old != null && !widget.revive)
                              RefillButton(old, text: '+ 채우기', onTap: () => _refill(supplyFor)),
                          ],
                        ),
                        if (supply != null)
                          Padding(
                            padding: const EdgeInsets.only(top: 8),
                            // 하루에 먹는 양(한 번 양 × 하루 횟수)과 그 양으로 언제까지인지. 좁으면 두 줄.
                            child: MergeSemantics(
                              child: Wrap(
                                spacing: 5,
                                children: [
                                  for (final part in [
                                    '하루 ${doseLabel(_dose * _slotList.length, _unit)}씩 ·',
                                    supply.textFor(finite: _finite),
                                  ])
                                    Text(
                                      part,
                                      style: ts(
                                        s.big ? 17 : 14,
                                        // 남은 약까지만 먹는 약은 곧 떨어지는 것이 정상이라 경고색을 쓰지 않는다.
                                        color: supply.low && !_finite ? C.orange : C.chestnut,
                                        weight: FontWeight.w500,
                                      ),
                                    ),
                                ],
                              ),
                            ),
                          ),
                        if (!_rescue) ...[
                          // 받은 만큼만 먹고 끝나는 약(감기약 등)은 약이 떨어지는 때까지만 먹을 약에 나온다.
                          label('먹는 기간'),
                          _Options(
                            children: [
                              ChoiceBox(text: '계속 먹기', on: !_finite, onTap: () => setState(() => _finite = false)),
                              ChoiceBox(text: '남은 약까지만', on: _finite, onTap: () => setState(() => _finite = true)),
                            ],
                          ),
                          const SizedBox(height: 14),
                          // 자주 안 바꾸는 칸은 한 줄 요약으로 접어 둔다. 누르면 펼쳐진다.
                          Tap(
                            label: '먹는 요일, 시작하는 날, 식사: $summary. ${_more ? '누르면 접기' : '누르면 펼치기'}',
                            key: _summaryKey,
                            onTap: _toggleMore,
                            child: Container(
                              width: double.infinity,
                              constraints: const BoxConstraints(minHeight: 48),
                              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                              decoration: BoxDecoration(
                                color: Colors.white,
                                border: Border.all(color: _days.isEmpty ? C.orange : C.line),
                                borderRadius: BorderRadius.circular(12),
                              ),
                              child: Row(
                                children: [
                                  Expanded(
                                    child: Column(
                                      crossAxisAlignment: CrossAxisAlignment.start,
                                      children: [
                                        Text('먹는 요일 · 시작하는 날 · 식사', style: hint),
                                        Text(summary, style: ts(s.big ? 19 : 15, weight: FontWeight.w500)),
                                      ],
                                    ),
                                  ),
                                  Icon(_more ? Icons.expand_less : Icons.expand_more, color: C.sub),
                                ],
                              ),
                            ),
                          ),
                          if (_more) ...[
                            Padding(
                              key: _daysKey,
                              padding: const EdgeInsets.only(top: 10),
                              child: Row(
                                children: [
                                  Expanded(
                                    child: Wrap(
                                      crossAxisAlignment: WrapCrossAlignment.center,
                                      spacing: 8,
                                      children: [
                                        title('먹는 요일', must: true),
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
                                      onTap: () => setState(
                                        () => _days = _days.contains(d) ? ({..._days}..remove(d)) : {..._days, d},
                                      ),
                                    ),
                                  ),
                              ],
                            ),
                            label('먹기 시작하는 날'),
                            Tap(
                              label: '먹기 시작하는 날, ${_startText(start, today)}, 누르면 바꾸기',
                              // 다시 먹는 약은 오늘부터다. 그만두었던 기간은 비워 둔다.
                              onTap: () =>
                                  widget.revive ? showToast(context, '다시 먹는 약은 오늘부터 시작해요') : _pickStart(today, start),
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
                            ...placeField,
                            SizedBox(key: _moreEndKey, height: 0),
                          ],
                        ],
                        if (_rescue) ...placeField,
                        if (widget.med != null && !widget.revive)
                          Padding(
                            padding: const EdgeInsets.only(top: 22),
                            child: Center(
                              child: TextTap(_rescue ? '지난 약으로 옮기기' : '그만 먹기', color: C.red, onTap: _delete),
                            ),
                          ),
                      ],
                    ),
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
      ),
    );
  }
}

class _Field extends StatelessWidget {
  const _Field({
    super.key,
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
  const _KindToggle({required this.kind, required this.kinds, required this.onChanged});
  final MedKind kind;
  final List<MedKind> kinds;
  final ValueChanged<MedKind> onChanged;

  @override
  Widget build(BuildContext context) {
    final s = Sz.of(context);
    Widget side(MedKind value) {
      final on = kind == value;
      final (text, color) = switch (value) {
        MedKind.daily => ('평소 먹는 약', C.text),
        MedKind.supplement => ('영양제', C.olive),
        MedKind.asNeeded => ('비상약', C.violet),
      };
      return Expanded(
        child: Tap(
          min: 0,
          selected: on,
          onTap: () => onChanged(value),
          child: Container(
            width: double.infinity,
            constraints: const BoxConstraints(minHeight: 44),
            padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 8),
            decoration: BoxDecoration(
              color: on ? Colors.white : null,
              borderRadius: BorderRadius.circular(9),
              boxShadow: on ? const [BoxShadow(color: Color(0x14000000), blurRadius: 3, offset: Offset(0, 1))] : null,
            ),
            // 글씨가 크거나 화면이 좁으면 줄이지 않고 두 줄로 적는다.
            child: Center(
              child: Text(
                text,
                textAlign: TextAlign.center,
                style: ts(s.big ? 18 : 14, color: on ? color : C.sub, weight: on ? bold : FontWeight.w400),
              ),
            ),
          ),
        ),
      );
    }

    return Container(
      padding: const EdgeInsets.all(4),
      decoration: BoxDecoration(color: const Color(0xFFF1E3CC), borderRadius: BorderRadius.circular(12)),
      child: IntrinsicHeight(
        child: Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [for (final k in kinds) side(k)]),
      ),
    );
  }
}
