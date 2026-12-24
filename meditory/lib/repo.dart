import 'package:path/path.dart' as p;
import 'package:sqflite/sqflite.dart';

import 'model.dart';

/// 폰 안의 SQLite 저장소.
///
/// 알림의 [모두 먹었어요]는 앱과 다른 isolate에서 저장한다. 그래서 모든 쓰기는
/// 트랜잭션 안에서 지금 값을 다시 읽고 고친다.
class Repo {
  Repo(this._db);
  final Database _db;

  static Future<Repo> open({bool background = false, String? path, DatabaseFactory? factory}) async {
    final f = factory ?? databaseFactory;
    final db = await f.openDatabase(
      path ?? p.join(await f.getDatabasesPath(), 'meditory.db'),
      options: OpenDatabaseOptions(
        version: 6,
        // 뒤에서 도는 쪽이 닫아도 앱의 연결이 끊기지 않게 따로 연다.
        singleInstance: !background,
        onCreate: (db, _) async {
          await db.execute('''
CREATE TABLE meds(
  id INTEGER PRIMARY KEY AUTOINCREMENT, kind TEXT NOT NULL, name TEXT NOT NULL, dose INTEGER NOT NULL,
  unit TEXT NOT NULL, meal TEXT NOT NULL, stock INTEGER NOT NULL, ended_on TEXT, gap INTEGER NOT NULL DEFAULT 0,
  place TEXT NOT NULL DEFAULT '', finite INTEGER NOT NULL DEFAULT 0)''');
          await db.execute('''
CREATE TABLE schedules(
  med_id INTEGER NOT NULL, from_day TEXT NOT NULL, slots TEXT NOT NULL,
  days TEXT NOT NULL DEFAULT '$_everyDay', PRIMARY KEY(med_id, from_day))''');
          await db.execute('''
CREATE TABLE dose_logs(
  med_id INTEGER NOT NULL, day TEXT NOT NULL, slot TEXT NOT NULL, taken INTEGER NOT NULL, time TEXT NOT NULL,
  dose INTEGER NOT NULL, unit TEXT NOT NULL, used INTEGER NOT NULL, PRIMARY KEY(med_id, day, slot))''');
          await db.execute('''
CREATE TABLE snoozes(
  day TEXT NOT NULL, slot TEXT NOT NULL, count INTEGER NOT NULL, until INTEGER NOT NULL, PRIMARY KEY(day, slot))''');
          await db.execute('CREATE TABLE settings(key TEXT PRIMARY KEY, value TEXT NOT NULL)');
          await db.execute(_rescueTable);
        },
        onUpgrade: (db, from, _) async {
          if (from < 2) {
            // 양을 10배 한 정수로 바꿨다(반 알, 7.5mL). 전에 적어 둔 약과 기록도 같은 뜻이 되게 옮긴다.
            await db.execute('UPDATE meds SET dose = dose * 10, stock = stock * 10');
            await db.execute('UPDATE dose_logs SET dose = dose * 10, used = used * 10');
          }
          if (from < 3) {
            // 먹는 요일을 더했다. 전에 담은 약은 모두 매일이다.
            await db.execute("ALTER TABLE schedules ADD COLUMN days TEXT NOT NULL DEFAULT '$_everyDay'");
          }
          if (from < 4) {
            // 비상약: 다시 먹기까지 간격과, 먹은 기록.
            await db.execute('ALTER TABLE meds ADD COLUMN gap INTEGER NOT NULL DEFAULT 0');
            await db.execute(_rescueTable);
          }
          if (from < 5) {
            // 처방받은 곳(선택). 전에 담은 약은 비어 있다.
            await db.execute("ALTER TABLE meds ADD COLUMN place TEXT NOT NULL DEFAULT ''");
          }
          if (from < 6) {
            // 남은 약까지만 먹는 약. 전에 담은 약은 모두 계속 먹는 약이다.
            await db.execute('ALTER TABLE meds ADD COLUMN finite INTEGER NOT NULL DEFAULT 0');
          }
        },
      ),
    );
    return Repo(db);
  }

  Future<void> close() => _db.close();

  /// 비상약을 먹은 기록. 약을 고치거나 지워도 남게 이름, 양, 단위를 같이 적는다.
  static const _rescueTable = '''
CREATE TABLE rescue_logs(
  id INTEGER PRIMARY KEY AUTOINCREMENT, med_id INTEGER NOT NULL, at INTEGER NOT NULL, name TEXT NOT NULL,
  dose INTEGER NOT NULL, unit TEXT NOT NULL, used INTEGER NOT NULL, reason TEXT)''';

  static const _everyDay = '1,2,3,4,5,6,7';
  static String _joinDays(Iterable<int> d) => ([...d]..sort()).join(',');
  static String _joinSlots(Iterable<Slot> s) => s.map((x) => x.name).join(',');
  static List<Slot> _splitSlots(String s) => [
    for (final x in Slot.values)
      if (s.split(',').contains(x.name)) x,
  ];

  Future<AppData> load() => _db.transaction((t) async {
    final schedules = <int, List<Schedule>>{};
    for (final r in await t.query('schedules', orderBy: 'from_day')) {
      (schedules[r['med_id'] as int] ??= []).add(
        Schedule(
          r['from_day'] as String,
          _splitSlots(r['slots'] as String),
          days: [for (final d in (r['days'] as String).split(',')) ?int.tryParse(d)],
        ),
      );
    }
    final meds = [
      for (final r in await t.query('meds', orderBy: 'id'))
        Med(
          id: r['id'] as int,
          kind: MedKind.values.byName(r['kind'] as String),
          name: r['name'] as String,
          dose: r['dose'] as int,
          unit: r['unit'] as String,
          meal: r['meal'] as String,
          stock: r['stock'] as int,
          endedOn: r['ended_on'] as String?,
          gap: r['gap'] as int,
          place: r['place'] as String,
          finite: r['finite'] == 1,
          schedules: schedules[r['id']] ?? const [],
        ),
    ];
    final logs = <String, Map<(int, Slot), DoseLog>>{};
    for (final r in await t.query('dose_logs')) {
      (logs[r['day'] as String] ??= {})[(r['med_id'] as int, Slot.values.byName(r['slot'] as String))] = _log(r);
    }
    final snoozes = {
      for (final r in await t.query('snoozes'))
        (r['day'] as String, Slot.values.byName(r['slot'] as String)): Snooze(
          r['count'] as int,
          DateTime.fromMillisecondsSinceEpoch(r['until'] as int),
        ),
    };
    final rescues = [for (final r in await t.query('rescue_logs', orderBy: 'at, id')) _rescue(r)];
    final s = {for (final r in await t.query('settings')) r['key'] as String: r['value'] as String};
    return AppData(
      meds: meds,
      logs: logs,
      snoozes: snoozes,
      rescues: rescues,
      times: {
        for (final x in Slot.timedSlots)
          x: s['time.${x.name}'] == null
              ? defaultTimes[x]!
              : TimeRange(s['time.${x.name}']!.substring(0, 5), s['time.${x.name}']!.substring(6)),
      },
      big: s['big'] == '1',
      onboarded: s['onboarded'] == '1',
      askedExact: s['askedExact'] == '1',
      alarm: s['alarm'] != '0',
      hideNames: s['hideNames'] == '1',
      appLock: s['appLock'] == '1',
      doneAsked: {for (final x in (s['doneAsked'] ?? '').split(',')) ?int.tryParse(x)},
    );
  });

  static DoseLog _log(Map<String, Object?> r) => DoseLog(
    taken: r['taken'] == 1,
    time: r['time'] as String,
    dose: r['dose'] as int,
    unit: r['unit'] as String,
    used: r['used'] as int,
  );

  static RescueLog _rescue(Map<String, Object?> r) => RescueLog(
    id: r['id'] as int,
    medId: r['med_id'] as int,
    at: DateTime.fromMillisecondsSinceEpoch(r['at'] as int),
    name: r['name'] as String,
    dose: r['dose'] as int,
    unit: r['unit'] as String,
    used: r['used'] as int,
    reason: r['reason'] as String?,
  );

  /// 비상약을 [at]에 먹었다고 적고 남은 양을 줄인다. 하루에 여러 번 적을 수 있다.
  Future<RescueLog?> addRescue(int medId, DateTime at, String? reason) => _db.transaction((t) async {
    final meds = await t.query('meds', where: 'id = ?', whereArgs: [medId]);
    if (meds.isEmpty) return null;
    final m = meds.first, dose = m['dose'] as int, stock = m['stock'] as int;
    final row = {
      'med_id': medId,
      'at': at.millisecondsSinceEpoch,
      'name': m['name'],
      'dose': dose,
      'unit': m['unit'],
      'used': dose < stock ? dose : stock,
      'reason': reason,
    };
    final id = await t.insert('rescue_logs', row);
    await t.update('meds', {'stock': stock - (row['used']! as int)}, where: 'id = ?', whereArgs: [medId]);
    return _rescue({...row, 'id': id});
  });

  /// 그 기록을 지우고 그때 뺀 만큼 남은 양을 되돌린다.
  Future<void> removeRescue(RescueLog log) => _db.transaction((t) async {
    if (await t.delete('rescue_logs', where: 'id = ?', whereArgs: [log.id]) == 0) return;
    await t.rawUpdate('UPDATE meds SET stock = stock + ? WHERE id = ?', [log.used, log.medId]);
  });

  /// 지운 기록을 그대로 되살린다(되돌리기).
  Future<void> restoreRescue(RescueLog log) => _db.transaction((t) async {
    await t.insert('rescue_logs', {
      'id': log.id,
      'med_id': log.medId,
      'at': log.at.millisecondsSinceEpoch,
      'name': log.name,
      'dose': log.dose,
      'unit': log.unit,
      'used': log.used,
      'reason': log.reason,
    }, conflictAlgorithm: ConflictAlgorithm.ignore);
    await t.rawUpdate('UPDATE meds SET stock = MAX(stock - ?, 0) WHERE id = ?', [log.used, log.medId]);
  });

  /// 약 채우기: 남은 양에 [amount]를 더한다. 음수면 그만큼 뺀다(되돌리기). 0 아래로는 내려가지 않는다.
  /// [schedules]를 주면 먹는 때의 이력도 함께 바꾼다(다 먹은 뒤 쉬었던 기간을 비워 둘 때).
  Future<void> addStock(int medId, int amount, {List<Schedule>? schedules}) => _db.transaction((t) async {
    await t.rawUpdate('UPDATE meds SET stock = MAX(stock + ?, 0) WHERE id = ?', [amount, medId]);
    if (schedules == null) return;
    await t.delete('schedules', where: 'med_id = ?', whereArgs: [medId]);
    for (final s in schedules) {
      await t.insert('schedules', {
        'med_id': medId,
        'from_day': s.from,
        'slots': _joinSlots(s.slots),
        'days': _joinDays(s.days),
      });
    }
  });

  /// 다 먹었다고 이미 안내한 약들.
  Future<void> setDoneAsked(Set<int> ids) => _setting(_db, 'doneAsked', ids.join(','));

  Future<void> setFlag(String key, bool on) => _setting(_db, key, on ? '1' : '0');
  Future<void> setTime(Slot slot, TimeRange r) {
    if (!r.valid) throw ArgumentError('끝 시간이 시작보다 늦어야 한다');
    return _setting(_db, 'time.${slot.name}', r.text);
  }

  static Future<void> _setting(DatabaseExecutor t, String key, String value) =>
      t.insert('settings', {'key': key, 'value': value}, conflictAlgorithm: ConflictAlgorithm.replace);

  /// 평소 먹는 약을 더하거나([id]가 null) 고치고, 먹는 때·요일·시작하는 날의 이력을 [schedules]로 바꾼다.
  /// [stock]이 null이면 남은 양은 건드리지 않는다.
  ///
  /// [fill]은 먹은 걸로 채울 지난 날의 (날, 시간대, 시간). 이미 기록이 있으면 건너뛴다. 채운 기록은
  /// 남은 양을 줄이지 않는다(used 0). 약 저장과 한 번에 처리해서 반만 채워지는 일이 없다.
  /// 약의 id와 실제로 채운 것을 돌려준다.
  Future<(int, List<(String, Slot)>)> saveDailyMed({
    int? id,
    MedKind kind = MedKind.daily,
    String place = '',
    bool finite = false,
    required String name,
    required int dose,
    required String unit,
    required String meal,
    required int? stock,
    required List<Schedule> schedules,
    List<(String, Slot, String)> fill = const [],
    bool revive = false,
  }) => _db.transaction((t) async {
    // 평소 먹는 약과 영양제는 서로 바꿀 수 있다. 기록과 남은 양은 그대로다.
    final row = {
      'kind': kind.name,
      'name': name,
      'dose': dose,
      'unit': unit,
      'meal': meal,
      'place': place,
      'finite': finite ? 1 : 0,
      'stock': ?stock,
      // 지난 약을 다시 먹는다.
      if (revive) 'ended_on': null,
    };
    final medId = id ?? await t.insert('meds', row);
    if (id != null) await t.update('meds', row, where: 'id = ?', whereArgs: [id]);
    await t.delete('schedules', where: 'med_id = ?', whereArgs: [medId]);
    final batch = t.batch();
    for (final s in schedules) {
      batch.insert('schedules', {
        'med_id': medId,
        'from_day': s.from,
        'slots': _joinSlots(s.slots),
        'days': _joinDays(s.days),
      });
    }
    for (final (day, slot, time) in fill) {
      batch.insert('dose_logs', {
        'med_id': medId,
        'day': day,
        'slot': slot.name,
        'taken': 1,
        'time': time,
        'dose': dose,
        'unit': unit,
        'used': 0,
      }, conflictAlgorithm: ConflictAlgorithm.ignore);
    }
    final results = await batch.commit();
    final filled = <(String, Slot)>[];
    for (final (i, f) in fill.indexed) {
      // 이미 기록이 있던 칸은 0이 돌아온다.
      if (results[schedules.length + i] != 0) filled.add((f.$1, f.$2));
    }
    return (medId, filled);
  });

  /// 한꺼번에 채운 기록만 지운다(되돌리기). 그 뒤에 손으로 고친 기록은 건드리지 않는다.
  Future<void> removeFilled(int medId, List<(String, Slot)> filled) => _db.transaction((t) async {
    final batch = t.batch();
    for (final (day, slot) in filled) {
      batch.delete(
        'dose_logs',
        where: 'med_id = ? AND day = ? AND slot = ? AND taken = 1 AND used = 0',
        whereArgs: [medId, day, slot.name],
      );
    }
    await batch.commit(noResult: true);
  });

  /// 비상약을 더하거나([id]가 null) 고친다. 먹는 때와 요일이 없다.
  Future<void> saveRescueMed({
    int? id,
    required String name,
    required int dose,
    required String unit,
    required int stock,
    required int gap,
    String place = '',
    bool revive = false,
  }) async {
    final row = {
      'name': name,
      'dose': dose,
      'unit': unit,
      'stock': stock,
      'gap': gap,
      'place': place,
      if (revive) 'ended_on': null,
    };
    if (id == null) {
      await _db.insert('meds', {...row, 'kind': MedKind.asNeeded.name, 'meal': ''});
    } else {
      await _db.update('meds', row, where: 'id = ?', whereArgs: [id]);
    }
  }

  /// 종류 바꾸기(비상약 ↔ 평소 먹는 약·영양제): 앞의 약 [oldId]는 [day]부터 지난 약으로 옮기고
  /// 같은 내용으로 새 종류의 약을 만든다. 남은 양은 새 약으로 옮긴다(두 곳에서 세지 않는다).
  /// 한 번에 다 되거나 전혀 안 된다. 새 약의 id를 돌려준다.
  Future<int> convertMed({
    required int oldId,
    required String day,
    required MedKind kind,
    required String name,
    required int dose,
    required String unit,
    required String meal,
    required int stock,
    required int gap,
    String place = '',
    bool finite = false,
    required List<Schedule> schedules,
  }) => _db.transaction((t) async {
    await t.update('meds', {'ended_on': day, 'stock': 0}, where: 'id = ?', whereArgs: [oldId]);
    final id = await t.insert('meds', {
      'kind': kind.name,
      'name': name,
      'dose': dose,
      'unit': unit,
      'meal': meal,
      'stock': stock,
      'gap': gap,
      'place': place,
      'finite': finite ? 1 : 0,
    });
    for (final s in schedules) {
      await t.insert('schedules', {
        'med_id': id,
        'from_day': s.from,
        'slots': _joinSlots(s.slots),
        'days': _joinDays(s.days),
      });
    }
    return id;
  });

  /// 종류 바꾸기를 되돌린다: 새로 만든 약을 지우고 앞의 약을 남은 양과 함께 약통으로 되돌린다.
  Future<void> undoConvert({required int oldId, required int oldStock, required int newId}) =>
      _db.transaction((t) async {
        await t.delete('dose_logs', where: 'med_id = ?', whereArgs: [newId]);
        await t.delete('rescue_logs', where: 'med_id = ?', whereArgs: [newId]);
        await t.delete('schedules', where: 'med_id = ?', whereArgs: [newId]);
        await t.delete('meds', where: 'id = ?', whereArgs: [newId]);
        await t.update('meds', {'ended_on': null, 'stock': oldStock}, where: 'id = ?', whereArgs: [oldId]);
      });

  /// 완전히 지우기: 약과 그 일정, 복용 기록, 비상약 기록을 모두 지운다. 되돌릴 수 없다.
  Future<void> purgeMed(int id) => _db.transaction((t) async {
    await t.delete('dose_logs', where: 'med_id = ?', whereArgs: [id]);
    await t.delete('rescue_logs', where: 'med_id = ?', whereArgs: [id]);
    await t.delete('schedules', where: 'med_id = ?', whereArgs: [id]);
    await t.delete('meds', where: 'id = ?', whereArgs: [id]);
  });

  Future<void> endMed(int id, String? day) => _db.update('meds', {'ended_on': day}, where: 'id = ?', whereArgs: [id]);

  /// 기록을 [next]로 바꾸고(null이면 지움) 남은 양을 맞춘다. 바꾸기 전 기록을 돌려준다.
  Future<DoseLog?> setLog(String day, int medId, Slot slot, DoseLog? next) =>
      _db.transaction((t) => _setLog(t, day, medId, slot, next));

  static Future<DoseLog?> _setLog(Transaction t, String day, int medId, Slot slot, DoseLog? next) async {
    const where = 'med_id = ? AND day = ? AND slot = ?';
    final args = [medId, day, slot.name];
    final rows = await t.query('dose_logs', where: where, whereArgs: args);
    final prev = rows.isEmpty ? null : _log(rows.first);
    final meds = await t.query('meds', columns: ['stock'], where: 'id = ?', whereArgs: [medId]);
    if (meds.isEmpty) return prev;
    var stock = meds.first['stock'] as int;
    if (prev != null) {
      stock += prev.used;
      await t.delete('dose_logs', where: where, whereArgs: args);
    }
    if (next != null) {
      final used = next.taken ? (next.dose < stock ? next.dose : stock) : 0;
      stock -= used;
      await t.insert('dose_logs', {
        'med_id': medId,
        'day': day,
        'slot': slot.name,
        'taken': next.taken ? 1 : 0,
        'time': next.time,
        'dose': next.dose,
        'unit': next.unit,
        'used': used,
      });
    }
    await t.update('meds', {'stock': stock}, where: 'id = ?', whereArgs: [medId]);
    return prev;
  }

  /// 먹은 시간만 고친다. 남은 양과 먹었는지는 그대로다.
  Future<void> setLogTime(String day, int medId, Slot slot, String time) => _db.update(
    'dose_logs',
    {'time': time},
    where: 'med_id = ? AND day = ? AND slot = ?',
    whereArgs: [medId, day, slot.name],
  );

  Future<void> setRescueTime(int id, DateTime at) =>
      _db.update('rescue_logs', {'at': at.millisecondsSinceEpoch}, where: 'id = ?', whereArgs: [id]);

  /// 아직 기록이 없는 것만 한꺼번에 먹은 걸로 남긴다. 새로 남긴 것을 돌려준다.
  Future<List<Dose>> takeAll(String day, List<Dose> doses, String time) => _db.transaction((t) async {
    final done = <Dose>[];
    for (final d in doses) {
      final exists = await t.query(
        'dose_logs',
        where: 'med_id = ? AND day = ? AND slot = ?',
        whereArgs: [d.med.id, day, d.slot.name],
      );
      if (exists.isNotEmpty) continue;
      await _setLog(t, day, d.med.id, d.slot, DoseLog(taken: true, time: time, dose: d.med.dose, unit: d.med.unit));
      done.add(d);
    }
    return done;
  });

  /// 30분 미루기. 두 번을 넘으면 false.
  Future<bool> snooze(String day, Slot slot, DateTime now) => _db.transaction((t) async {
    final rows = await t.query('snoozes', where: 'day = ? AND slot = ?', whereArgs: [day, slot.name]);
    final count = rows.isEmpty ? 0 : rows.first['count'] as int;
    if (count >= Snooze.maxCount) return false;
    await t.insert('snoozes', {
      'day': day,
      'slot': slot.name,
      'count': count + 1,
      'until': now.add(Snooze.delay).millisecondsSinceEpoch,
    }, conflictAlgorithm: ConflictAlgorithm.replace);
    return true;
  });

  /// 처음 상태로. 온보딩부터 다시 나온다. 글씨 크기와 이미 거절한 제시간 알림 안내만 남긴다.
  Future<void> reset() => _db.transaction((t) async {
    for (final table in ['meds', 'schedules', 'dose_logs', 'snoozes', 'rescue_logs']) {
      await t.delete(table);
    }
    await t.delete('settings', where: "key NOT IN ('big', 'askedExact')");
  });
}
