import 'dart:async';

import 'package:material_ui/material_ui.dart';

import 'alarms.dart';
import 'app.dart';
import 'lock.dart';
import 'repo.dart';
import 'store.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  final taps = StreamController<AlarmTarget>();
  final alarms = LocalAlarms();
  AlarmTarget? launch;
  try {
    await alarms.init(onTap: taps.add);
    launch = await alarms.launchTarget();
  } catch (e) {
    // 알림이 안 되더라도 기록은 할 수 있어야 한다.
    debugPrint('알림 준비 실패: $e');
  }
  final store = await Store.open(await Repo.open(), alarms, locker: DeviceLock());
  listenForChanges(() => unawaited(store.refresh()));
  runApp(MeditoryApp(store: store, taps: taps.stream, launch: launch));
}
