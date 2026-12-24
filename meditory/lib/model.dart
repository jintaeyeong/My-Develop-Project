/// 약과 복용 기록의 규칙. 화면·저장소·알림이 모두 이 파일만 보고 계산한다.
library;

enum Slot {
  morning('아침'),
  lunch('점심'),
  evening('저녁'),
  anytime('편할 때');

  const Slot(this.label);
  final String label;

  bool get timed => this != Slot.anytime;
  static const timedSlots = [morning, lunch, evening];
}

/// [daily]는 평소 먹는 약, [asNeeded]는 아플 때만 먹는 비상약, [supplement]는 영양제.
/// 영양제는 평소 먹는 약과 똑같이 동작하고(먹는 때, 알림, 발자국, 도토리) 보이는 묶음과 표시만 다르다.
/// 비상약은 먹는 때와 알림이 없고 복용률, 발자국, 도토리에 세지 않는다.
enum MedKind {
  daily('평소 먹는 약'),
  asNeeded('비상약'),
  supplement('영양제');

  const MedKind(this.label);
  final String label;

  /// "비상약으로", "영양제로".
  String get into => this == MedKind.supplement ? '$label로' : '$label으로';
}

/// 비상약을 다시 먹기까지의 간격(시간). 0은 없음. 사용자가 고르고, 앱은 알려 주기만 한다.
const gapChoices = [0, 4, 6, 8, 24];
const rescueReasons = ['두통', '생리통', '몸살·열', '콧물·재채기', '가려움', '기타'];

const units = ['정', '캡슐', '포', '병'];

/// [기타]를 누르면 나오는 단위. 이 밖의 단위는 직접 적는다(1~6자).
const moreUnits = ['mL', '방울', '번', '장'];
const customUnitMax = 6;

/// 양(한 번 먹는 양, 남은 양, 기록)은 모두 10배 한 정수로 다룬다: 0.5정 = 5, 7.5mL = 75.
/// 소수로 계산하지 않으니 반 알을 여러 번 먹고 지워도 남은 양이 정확히 돌아온다.
const amountScale = 10;

String amountText(int amount) => amount % 10 == 0 ? '${amount ~/ 10}' : '${amount ~/ 10}.${amount % 10}';

/// "7.5" → 75. 소수 한 자리까지만 받는다. 숫자가 아니면 null.
int? parseAmount(String text) {
  final m = RegExp(r'^(\d{1,4})(?:\.(\d)?)?$').firstMatch(text.trim());
  return m == null ? null : int.parse(m[1]!) * 10 + int.parse(m[2] ?? '0');
}

/// 한 번 먹는 양을 읽기 쉽게: 반 알, 1알 반, 1정, 7.5mL.
String doseLabel(int amount, String unit) =>
    unit == '정' && amount % 10 == 5 ? (amount == 5 ? '반 알' : '${amount ~/ 10}알 반') : '${amountText(amount)}$unit';

/// 그 단위에서 양을 바꾸는 폭. 정은 반 알씩, mL는 0.1씩, 나머지는 하나씩.
int doseStep(String unit) => switch (unit) {
  '정' => 5,
  'mL' => 1,
  _ => 10,
};

bool doseFits(int amount, String unit) => amount > 0 && amount % doseStep(unit) == 0;
const meals = ['식전', '식후', '상관없음'];
const weekdays = ['월', '화', '수', '목', '금', '토', '일'];

String _two(int n) => n.toString().padLeft(2, '0');

/// 날짜 열쇠 `yyyy-MM-dd`. 글자 순서가 곧 날짜 순서다.
String dayKey(DateTime d) => '${d.year.toString().padLeft(4, '0')}-${_two(d.month)}-${_two(d.day)}';
DateTime dayDate(String key) => DateTime.parse(key);
String addDays(String key, int n) {
  final d = dayDate(key);
  return dayKey(DateTime(d.year, d.month, d.day + n));
}

/// 그날([day])의 그 시각(`HH:mm`).
DateTime onDay(String day, String time) {
  final d = dayDate(day);
  return DateTime(d.year, d.month, d.day, int.parse(time.substring(0, 2)), int.parse(time.substring(3)));
}

String clockText(DateTime d) => '${_two(d.hour)}:${_two(d.minute)}';
String shortDate(String key) {
  final d = dayDate(key);
  return '${d.month}월 ${d.day}일';
}

/// "2026년 12월 1일".
String longDate(String key) => '${dayDate(key).year}년 ${shortDate(key)}';

String weekdayOf(String key) => weekdays[dayDate(key).weekday - 1];

/// 시간대의 시작과 끝(`HH:mm`).
class TimeRange {
  const TimeRange(this.start, this.end);
  final String start, end;

  bool get valid => start.compareTo(end) < 0;
  String get text => '$start~$end';

  DateTime endOn(String day) {
    final d = dayDate(day);
    return DateTime(d.year, d.month, d.day, int.parse(end.substring(0, 2)), int.parse(end.substring(3)));
  }

  DateTime startOn(String day) {
    final d = dayDate(day);
    return DateTime(d.year, d.month, d.day, int.parse(start.substring(0, 2)), int.parse(start.substring(3)));
  }
}

const defaultTimes = {
  Slot.morning: TimeRange('09:00', '12:00'),
  Slot.lunch: TimeRange('12:00', '15:00'),
  Slot.evening: TimeRange('18:00', '21:00'),
};

/// [from] 날부터 적용되는 먹는 때. 수정해도 지난 기록의 기준이 바뀌지 않게 날짜별로 남긴다.
/// 월(1)~일(7) 모두.
const everyDay = [1, 2, 3, 4, 5, 6, 7];

/// [from] 날부터 적용되는 먹는 때와 먹는 요일. 수정해도 지난 기록의 기준이 바뀌지 않게 날짜별로 남긴다.
class Schedule {
  const Schedule(this.from, this.slots, {this.days = everyDay});
  final String from;
  final List<Slot> slots;

  /// 먹는 요일. 월(1)~일(7).
  final List<int> days;
}

/// 먹기 시작하는 날을 [start]로 옮긴 이력.
///
/// 앞으로 당기면 가장 처음 정한 먹는 때와 요일을 앞으로 늘려 쓰고, 그 뒤에 바꾼 이력은 그대로 둔다.
/// 뒤로 미루면 그날 쓰던 설정이 처음이 되고 그 앞의 이력은 없앤다.
List<Schedule> moveStart(List<Schedule> schedules, String start) {
  if (schedules.isEmpty) return schedules;
  var base = 0;
  for (var i = 0; i < schedules.length; i++) {
    if (schedules[i].from.compareTo(start) <= 0) base = i;
  }
  return [Schedule(start, schedules[base].slots, days: schedules[base].days), ...schedules.skip(base + 1)];
}

/// [from]부터 먹는 때와 요일을 바꾼 이력.
List<Schedule> changeFrom(List<Schedule> schedules, String from, List<Slot> slots, List<int> days) => [
  for (final s in schedules)
    if (s.from.compareTo(from) < 0) s,
  Schedule(from, slots, days: days),
];

class Med {
  const Med({
    required this.id,
    this.kind = MedKind.daily,
    required this.name,
    required this.dose,
    required this.unit,
    required this.meal,
    required this.stock,
    this.schedules = const [],
    this.gap = 0,
    this.place = '',
    this.finite = false,
    this.endedOn,
  });

  final int id;
  final MedKind kind;
  final String name, unit, meal;

  /// 10배 한 정수([amountScale]).
  final int dose, stock;

  /// 날짜 오름차순.
  final List<Schedule> schedules;

  /// 비상약을 다시 먹기까지의 간격(시간). 0이면 없음.
  final int gap;

  /// 처방받은 곳(선택). 약 등록·수정과 지난 약 상세에서만 보인다.
  final String place;

  /// 남은 약까지만 먹는 약(감기약처럼 받은 만큼만 먹고 끝난다). 약이 떨어지는 때까지만 먹을 약에 나온다.
  final bool finite;

  /// 그만 먹기로 한 날(지난 약으로 옮긴 날). 이날부터는 먹을 약에서 빠지고 그 전 기록은 남는다.
  final String? endedOn;

  Med withStock(int stock) => _copy(stock: stock);
  Med withSchedules(List<Schedule> schedules) => _copy(schedules: schedules);

  Med _copy({int? stock, List<Schedule>? schedules}) => Med(
    id: id,
    kind: kind,
    name: name,
    dose: dose,
    unit: unit,
    meal: meal,
    stock: stock ?? this.stock,
    schedules: schedules ?? this.schedules,
    finite: finite,
    gap: gap,
    place: place,
    endedOn: endedOn,
  );

  /// 한 번 먹을 양도 안 남았다.
  bool get out => stock < dose;

  bool get active => endedOn == null;
  bool get rescue => kind == MedKind.asNeeded;
  bool get supplement => kind == MedKind.supplement;

  /// 비상약은 세 번 먹을 양 이하로 남으면 곧 떨어진다고 알린다.
  bool get rescueLow => stock <= dose * 3;
  List<Slot> get slots => schedules.isEmpty ? const [] : schedules.last.slots;

  /// 먹는 요일(월 1 ~ 일 7)과 먹기 시작하는 날.
  List<int> get days => schedules.isEmpty ? everyDay : schedules.last.days;
  String get startDay => schedules.isEmpty ? '' : schedules.first.from;

  List<Slot> slotsOn(String day) {
    if (rescue) return const [];
    if (endedOn != null && day.compareTo(endedOn!) >= 0) return const [];
    Schedule? at;
    for (final s in schedules) {
      if (s.from.compareTo(day) <= 0) at = s;
    }
    return at == null || !at.days.contains(dayDate(day).weekday) ? const [] : at.slots;
  }

  /// 매일이 아니면 "월·수·금 · 하루 1번"처럼 요일을 앞에 붙인다.
  String get perDayText => '${days.length == 7 ? '' : '${daysText(days)} · '}하루 ${slots.length}번';
  String get doseText => doseLabel(dose, unit);
  String get stockText => '${amountText(stock)}$unit';

  /// 남은 양으로 언제까지 먹을 수 있는지. 먹는 요일과 시작하는 날을 따라 하루씩 세어 본다.
  /// 시작하는 날이 앞날이면 그날부터, 지난 날이면 오늘부터 센다.
  /// [leftToday]는 오늘 아직 안 먹은 때(모르면 오늘 먹을 때 전부).
  Supply supply(String today, {List<Slot>? leftToday}) {
    if (dose <= 0 || slots.isEmpty || days.isEmpty) return const Supply(null, 0);
    var left = stock ~/ dose; // 먹을 수 있는 횟수
    var doseDays = 0, partial = false;
    String? last;
    Slot? lastSlot;
    for (var i = 0; i < Supply.maxDays && left > 0; i++) {
      final day = addDays(today, i);
      final need = [...i == 0 && leftToday != null ? leftToday : slotsOn(day)]..sort((a, b) => a.index - b.index);
      if (need.isEmpty) continue;
      last = day;
      if (left < need.length) {
        // 이날 것을 다 채우지 못한다. 어느 때까지 되는지 적는다.
        lastSlot = need[left - 1];
        partial = true;
        left = 0;
      } else {
        lastSlot = need.last;
        left -= need.length;
        doseDays++;
      }
    }
    return Supply(
      last,
      last == null ? 0 : dayDate(last).difference(dayDate(today)).inDays + 1,
      doseDays: doseDays,
      lastSlot: lastSlot,
      partial: partial,
      multi: slots.length > 1,
      enough: left > 0,
    );
  }
}

String daysText(List<int> days) => days.length == 7 ? '매일' : [for (final d in days) weekdays[d - 1]].join('·');

/// 약이 언제까지 남는지. [days]는 오늘부터 [lastDay]까지 달력의 날 수(오늘 포함).
class Supply {
  const Supply(
    this.lastDay,
    this.days, {
    this.doseDays = 0,
    this.lastSlot,
    this.partial = false,
    this.multi = false,
    this.enough = false,
  });
  final String? lastDay;
  final int days;

  /// 하루치를 다 먹을 수 있는 날의 수. 약을 먹는 날만 센다(월·수·금 약이면 그 요일만).
  final int doseDays;

  /// 먹을 수 있는 마지막 때([lastDay]의).
  final Slot? lastSlot;

  /// 마지막 날에 하루치를 다 채우지 못한다.
  final bool partial;

  /// 하루에 여러 번 먹는 약. 마지막 때를 늘 적어 비교하기 쉽게 한다.
  final bool multi;

  /// [maxDays] 넘게 남았다.
  final bool enough;

  /// 지금 남은 양으로 [day]의 [slot]에 먹을 것이 있는지. 언제까지 문구와 같은 계산이라 서로 어긋나지 않는다.
  bool covers(String day, Slot slot) {
    if (enough) return true;
    if (lastDay == null) return false;
    final c = day.compareTo(lastDay!);
    return c < 0 || (c == 0 && (lastSlot == null || slot.index <= lastSlot!.index));
  }

  static const maxDays = 730;

  /// 닷새 안에 떨어진다(달력 날짜로 센다).
  bool get low => !enough && days <= 5;

  /// 약국 봉투처럼 "12월 25일까지 먹을 수 있어요 (2일분)".
  /// 약국 봉투처럼 "12월 25일까지 먹을 수 있어요 (2일분)". 하루 여러 번 먹는 약은 마지막 때도 적는다.
  String get text => textFor(finite: false);

  /// 남은 약까지만 먹는 약은 "1월 3일 저녁까지 먹고 끝나요 (10일분)".
  String textFor({required bool finite}) {
    if (lastDay == null) return '남은 약이 모자라요';
    if (enough) return '2년 넘게 남았어요';
    final until = '${shortDate(lastDay!)}${(partial || multi) && lastSlot != null ? ' ${lastSlot!.label}' : ''}까지';
    return '$until ${finite ? '먹고 끝나요' : '먹을 수 있어요'}${partial ? '' : ' ($doseDays일분)'}';
  }
}

/// 복용 또는 건너뛰기 기록 하나.
class DoseLog {
  const DoseLog({required this.taken, required this.time, required this.dose, required this.unit, this.used = 0});
  final bool taken;
  final String time, unit;
  final int dose;

  /// 실제로 남은 양에서 뺀 만큼. 지울 때 똑같이 되돌린다.
  final int used;
}

/// 비상약을 먹은 기록 하나. 약을 나중에 고치거나 지워도 먹은 때의 이름, 양, 단위가 그대로 남는다.
class RescueLog {
  const RescueLog({
    required this.id,
    required this.medId,
    required this.at,
    required this.name,
    required this.dose,
    required this.unit,
    required this.used,
    this.reason,
  });
  final int id, medId;
  final DateTime at;
  final String name, unit;

  /// 10배 한 정수. [used]는 실제로 남은 양에서 뺀 만큼.
  final int dose, used;
  final String? reason;

  String get day => dayKey(at);
  String get time => clockText(at);
}

/// "2시간 10분"처럼. 1분이 안 되면 "1분".
String spanText(Duration d) {
  final m = d.inMinutes < 1 ? 1 : d.inMinutes;
  return m < 60 ? '$m분' : '${m ~/ 60}시간${m % 60 == 0 ? '' : ' ${m % 60}분'}';
}

/// 어느 날 먹어야 하는 한 번.
class Dose {
  const Dose(this.med, this.slot, this.log);
  final Med med;
  final Slot slot;
  final DoseLog? log;

  bool get taken => log?.taken ?? false;
  bool get pending => log == null;
}

class Snooze {
  const Snooze(this.count, this.until);
  final int count;
  final DateTime until;
  static const maxCount = 2;
  static const delay = Duration(minutes: 30);
}

enum DayMark { none, full, part, missed }

class AppData {
  const AppData({
    this.meds = const [],
    this.logs = const {},
    this.snoozes = const {},
    this.rescues = const [],
    this.times = defaultTimes,
    this.big = false,
    this.onboarded = false,
    this.askedExact = false,
    this.alarm = true,
    this.hideNames = false,
    this.appLock = false,
    this.doneAsked = const {},
    this.today,
    this.now,
  });

  /// 오늘 날짜를 알려 준 사본. 남은 약까지만 먹는 약이 어느 날까지 나오는지는 오늘을 알아야 계산할 수 있다.
  /// [now]도 주면, 시간대가 끝난 오늘의 때는 넘긴 것으로 보고 언제까지 먹을 수 있는지를 뒤로 민다.
  AppData on(String today, [DateTime? now]) => AppData(
    meds: meds,
    logs: logs,
    snoozes: snoozes,
    rescues: rescues,
    times: times,
    big: big,
    onboarded: onboarded,
    askedExact: askedExact,
    alarm: alarm,
    hideNames: hideNames,
    appLock: appLock,
    doneAsked: doneAsked,
    today: today,
    now: now,
  );

  /// 지금 시각(모르면 null: 오늘의 때는 모두 아직 먹을 수 있는 것으로 센다).
  final DateTime? now;

  /// [at]에 이미 시간대가 끝난 때. "편할 때"는 하루가 끝나야 지난 것이다.
  Set<Slot> passedAt(DateTime at) => {
    for (final s in Slot.timedSlots)
      if (!times[s]!.endOn(dayKey(at)).isAfter(at)) s,
  };

  /// 오늘 그 때의 시간대가 이미 끝났는지.
  bool passed(Slot s) => now != null && passedAt(now!).contains(s);

  /// 오늘(모르면 null: 남은 약까지만 먹는 약도 계속 먹는 약처럼 센다).
  final String? today;

  /// 다 먹었다고 이미 안내한 약. 같은 안내를 되풀이하지 않는다.
  final Set<int> doneAsked;

  /// 그만 먹는 약(지난 약)도 들어 있다(지난 기록 때문에).
  final List<Med> meds;
  final Map<String, Map<(int, Slot), DoseLog>> logs;
  final Map<(String, Slot), Snooze> snoozes;

  /// 비상약을 먹은 기록. 먹은 순서대로.
  final List<RescueLog> rescues;
  final Map<Slot, TimeRange> times;
  final bool big, onboarded, askedExact, alarm, hideNames;

  /// 앱을 열 때 폰의 잠금으로 확인할지.
  final bool appLock;

  /// 처음 켠 사람에게만 온보딩을 보여 준다. 이미 약이나 기록이 있으면 건너뛴다.
  bool get needsOnboarding => !onboarded && meds.isEmpty && logs.isEmpty && rescues.isEmpty;

  /// 지난 약: 그만 먹기로 한 약. 최근에 그만둔 것부터.
  List<Med> get pastMeds =>
      [
        for (final m in meds)
          if (!m.active) m,
      ]..sort((a, b) {
        final byDay = b.endedOn!.compareTo(a.endedOn!);
        return byDay != 0 ? byDay : b.id - a.id;
      });

  /// 그 약을 먹은 횟수와 처음, 마지막으로 먹은 때. 비상약은 적어 둔 이유도.
  PastUse pastUse(Med m) {
    if (m.rescue) {
      final mine = [
        for (final r in rescues)
          if (r.medId == m.id) r,
      ]..sort((a, b) => a.at.compareTo(b.at));
      return PastUse(
        count: mine.length,
        first: mine.isEmpty ? null : mine.first.at,
        last: mine.isEmpty ? null : mine.last.at,
        reasons: {
          for (final r in mine)
            if (r.reason != null && r.reason!.isNotEmpty) r.reason!,
        }.toList(),
      );
    }
    var count = 0;
    DateTime? first, last;
    (String, Slot)? lastDose;
    for (final MapEntry(key: day, value: byDose) in logs.entries) {
      for (final MapEntry(key: (id, slot), value: log) in byDose.entries) {
        if (id != m.id || !log.taken) continue;
        count++;
        final at = onDay(day, log.time);
        if (first == null || at.isBefore(first)) first = at;
        if (last == null || at.isAfter(last)) last = at;
        if (lastDose == null ||
            day.compareTo(lastDose.$1) > 0 ||
            (day == lastDose.$1 && slot.index > lastDose.$2.index)) {
          lastDose = (day, slot);
        }
      }
    }
    return PastUse(count: count, first: first, last: last, lastDose: lastDose);
  }

  /// 때맞춰 먹는 것 모두: 평소 먹는 약과 영양제.
  List<Med> get activeMeds => [
    for (final m in meds)
      if (m.active && !m.rescue) m,
  ];

  List<Med> get dailyMeds => [
    for (final m in activeMeds)
      if (!m.supplement) m,
  ];

  List<Med> get supplements => [
    for (final m in activeMeds)
      if (m.supplement) m,
  ];

  List<Med> get rescueMeds => [
    for (final m in meds)
      if (m.active && m.rescue) m,
  ];

  List<RescueLog> rescuesOn(String day) => [
    for (final r in rescues)
      if (r.day == day) r,
  ];

  /// 그 비상약을 마지막으로 먹은 때. [before]를 주면 그 전에 먹은 것 가운데서 찾는다.
  DateTime? lastRescue(int medId, {DateTime? before}) {
    DateTime? last;
    for (final r in rescues) {
      if (r.medId != medId || (before != null && r.at.isAfter(before))) continue;
      if (last == null || r.at.isAfter(last)) last = r.at;
    }
    return last;
  }

  /// 정한 간격이 아직 지나지 않았으면 사실만 알린다. 먹어도 되는지는 판단하지 않는다.
  /// [at]은 먹었다고 적으려는 때. [isNow]가 아니면(시간을 고쳤으면) 그 시간 기준으로 말한다.
  String? gapNotice(Med m, DateTime at, {bool isNow = true}) {
    final last = lastRescue(m.id, before: at);
    if (m.gap <= 0 || last == null) return null;
    final since = at.difference(last);
    if (since >= Duration(hours: m.gap)) return null;
    return isNow
        ? '마지막으로 먹은 지 ${spanText(since)} 됐어요. 정한 간격은 ${m.gap}시간이에요'
        : '그 전에 먹은 때(${clockText(last)})와 ${spanText(since)} 차이예요. 정한 간격은 ${m.gap}시간이에요';
  }

  /// "오늘 14:20", "어제 23:50", "12월 20일 09:00".
  String whenText(DateTime at, DateTime now) {
    final day = dayKey(at), today = dayKey(now);
    final date = day == today
        ? '오늘'
        : day == addDays(today, -1)
        ? '어제'
        : shortDate(day);
    return '$date ${clockText(at)}';
  }

  String slotText(Slot s) => s.timed ? times[s]!.text : '시간 자유';

  List<Dose> doses(String day) {
    final dayLogs = logs[day] ?? const {};
    return [
      for (final s in Slot.values)
        // 같은 때 안에서는 약을 먼저, 영양제를 나중에 둔다.
        for (final m in [...meds.where((m) => !m.supplement), ...meds.where((m) => m.supplement)])
          // 먹는 때나 시작하는 날을 바꾸거나 약을 지워도, 이미 남긴 기록(먹음, 건너뜀)은 그대로 보이고 센다.
          if (dayLogs[(m.id, s)] != null || _due(m, day, s)) Dose(m, s, dayLogs[(m.id, s)]),
    ];
  }

  List<Dose> pendingDoses(String day, Slot slot) => [
    for (final d in doses(day))
      if (d.slot == slot && d.pending) d,
  ];

  bool allTaken(String day) {
    final d = doses(day);
    return d.isNotEmpty && d.every((x) => x.taken);
  }

  /// 모두: 다 먹음 / 일부: 절반 이상 / 놓침: 절반 미만. 오늘은 놓침이 없다.
  DayMark mark(String day, String today) {
    if (day.compareTo(today) > 0) return DayMark.none;
    final d = doses(day);
    if (d.isEmpty) return DayMark.none;
    final taken = d.where((x) => x.taken).length;
    if (taken == d.length) return DayMark.full;
    if (day == today || taken * 2 >= d.length) return DayMark.part;
    return DayMark.missed;
  }

  /// 그달 1일부터 오늘까지. 지난달이면 말일까지.
  MonthStat month(int year, int month, String today) {
    var total = 0, taken = 0, acorns = 0;
    final last = DateTime(year, month + 1, 0).day;
    for (var i = 1; i <= last; i++) {
      final day = dayKey(DateTime(year, month, i));
      if (day.compareTo(today) > 0) break;
      final d = doses(day);
      total += d.length;
      taken += d.where((x) => x.taken).length;
      if (mark(day, today) == DayMark.full) acorns++;
    }
    return MonthStat(total: total, taken: taken, acorns: acorns);
  }

  /// 며칠째 도토리를 이어 모았는지. 오늘은 다 먹었을 때만 더한다.
  /// 먹을 약이 없는 날(쉬는 요일)은 끊지도 늘리지도 않는다.
  int streak(String today) {
    var n = mark(today, today) == DayMark.full ? 1 : 0;
    String? first; // 비상약은 시작하는 날이 없다
    for (final m in meds) {
      if (!m.rescue && (first == null || m.startDay.compareTo(first) < 0)) first = m.startDay;
    }
    if (first == null) return n;
    for (var day = addDays(today, -1); day.compareTo(first) >= 0; day = addDays(day, -1)) {
      final m = mark(day, today);
      if (m == DayMark.none) continue;
      if (m != DayMark.full) break;
      n++;
    }
    return n;
  }

  /// 남은 양이 [stock]이 되면 언제까지 먹을 수 있는지(약 채우기).
  Supply supplyWith(Med m, int stock, String today) => supply(m.withStock(stock), today);

  Supply supply(Med m, String today) => m.supply(
    today,
    // 오늘 아직 먹지도 건너뛰지도 않았고, 시간대도 끝나지 않은 때. 건너뛰거나 때를 넘기면 그만큼 뒤로 밀린다.
    leftToday: [
      for (final s in m.slotsOn(today))
        if (logs[today]?[(m.id, s)] == null && !(now != null && dayKey(now!) == today && passed(s))) s,
    ],
  );

  /// 기록이 없는 [day]의 [s]에 그 약을 먹을 차례인지.
  /// 남은 약까지만 먹는 약은 남은 양으로 그때그때 계산한다: 오늘부터는 약이 떨어지는 때까지만 나오고,
  /// 다 떨어진 뒤에 지나간 날들은 먹을 약이 없던 날이다(놓침으로 세지 않는다).
  bool _due(Med m, String day, Slot s) {
    if (!m.slotsOn(day).contains(s)) return false;
    final now = today;
    if (now == null || !m.finite) return true;
    if (day.compareTo(now) >= 0) return supply(m, now).covers(day, s);
    if (!m.out) return true; // 약이 남아 있었는데 안 먹은 것
    final last = pastUse(m).lastDose;
    if (last == null) return false;
    final c = day.compareTo(last.$1);
    return c < 0 || (c == 0 && s.index < last.$2.index);
  }

  /// 남은 약까지만 먹는 약 가운데 다 먹은 것(약통에 아직 있는 것).
  List<Med> get finishedMeds => [
    for (final m in activeMeds)
      if (m.finite && m.out) m,
  ];

  /// 약 [id]가 [day]에 이미 먹었거나 건너뛴 때.
  Set<Slot> settledSlots(int id, String day) => {
    for (final d in doses(day))
      if (d.med.id == id && !d.pending) d.slot,
  };
}

class PastUse {
  const PastUse({required this.count, this.first, this.last, this.reasons = const [], this.lastDose});

  /// 먹은 것 가운데 가장 늦은 날의 가장 늦은 때.
  final (String, Slot)? lastDose;
  final int count;
  final DateTime? first, last;
  final List<String> reasons;
}

class MonthStat {
  const MonthStat({required this.total, required this.taken, required this.acorns});
  final int total, taken, acorns;

  /// 먹을 약이 없던 달은 null.
  int? get percent => total == 0 ? null : (taken / total * 100).round();
}
