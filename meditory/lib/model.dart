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

/// 1차 버전은 [daily]만 쓴다. 비상약은 나중에 [asNeeded]로 붙인다.
enum MedKind { daily, asNeeded }

const units = ['정', '캡슐', '포', '병'];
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

String clockText(DateTime d) => '${_two(d.hour)}:${_two(d.minute)}';
String shortDate(String key) {
  final d = dayDate(key);
  return '${d.month}월 ${d.day}일';
}

String weekdayOf(String key) => weekdays[dayDate(key).weekday - 1];

/// 시간대의 시작과 끝(`HH:mm`).
class TimeRange {
  const TimeRange(this.start, this.end);
  final String start, end;

  bool get valid => start.compareTo(end) < 0;
  String get text => '$start~$end';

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
class Schedule {
  const Schedule(this.from, this.slots);
  final String from;
  final List<Slot> slots;
}

class Med {
  const Med({
    required this.id,
    this.kind = MedKind.daily,
    required this.name,
    required this.dose,
    required this.unit,
    required this.meal,
    required this.stock,
    required this.schedules,
    this.endedOn,
  });

  final int id;
  final MedKind kind;
  final String name, unit, meal;
  final int dose, stock;

  /// 날짜 오름차순.
  final List<Schedule> schedules;

  /// 삭제한 날. 이날부터는 먹을 약에서 빠지고 그 전 기록은 남는다.
  final String? endedOn;

  bool get active => endedOn == null;
  List<Slot> get slots => schedules.isEmpty ? const [] : schedules.last.slots;

  List<Slot> slotsOn(String day) {
    if (kind != MedKind.daily) return const [];
    if (endedOn != null && day.compareTo(endedOn!) >= 0) return const [];
    var result = const <Slot>[];
    for (final s in schedules) {
      if (s.from.compareTo(day) <= 0) result = s.slots;
    }
    return result;
  }

  String get perDayText => '하루 ${slots.length}번';
  String get doseText => '$dose$unit';
  int get daysLeft => slots.isEmpty ? 0 : stock ~/ (dose * slots.length);
  bool get low => daysLeft <= 5;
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
    this.times = defaultTimes,
    this.big = false,
    this.onboarded = false,
    this.askedExact = false,
    this.alarm = true,
    this.hideNames = false,
  });

  /// 삭제한 약도 들어 있다(지난 기록 때문에).
  final List<Med> meds;
  final Map<String, Map<(int, Slot), DoseLog>> logs;
  final Map<(String, Slot), Snooze> snoozes;
  final Map<Slot, TimeRange> times;
  final bool big, onboarded, askedExact, alarm, hideNames;

  /// 처음 켠 사람에게만 온보딩을 보여 준다. 이미 약이나 기록이 있으면 건너뛴다.
  bool get needsOnboarding => !onboarded && meds.isEmpty && logs.isEmpty;

  List<Med> get activeMeds => [
    for (final m in meds)
      if (m.active && m.kind == MedKind.daily) m,
  ];

  String slotText(Slot s) => s.timed ? times[s]!.text : '시간 자유';

  List<Dose> doses(String day) {
    final dayLogs = logs[day] ?? const {};
    return [
      for (final s in Slot.values)
        for (final m in meds)
          // 먹는 때를 바꾸거나 약을 지워도 그날 이미 먹은 기록은 남는다.
          if (m.slotsOn(day).contains(s) || (dayLogs[(m.id, s)]?.taken ?? false)) Dose(m, s, dayLogs[(m.id, s)]),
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
  int streak(String today) {
    var n = mark(today, today) == DayMark.full ? 1 : 0;
    for (var day = addDays(today, -1); mark(day, today) == DayMark.full; day = addDays(day, -1)) {
      n++;
    }
    return n;
  }
}

class MonthStat {
  const MonthStat({required this.total, required this.taken, required this.acorns});
  final int total, taken, acorns;

  /// 먹을 약이 없던 달은 null.
  int? get percent => total == 0 ? null : (taken / total * 100).round();
}
