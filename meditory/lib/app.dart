import 'dart:async';

import 'package:material_ui/material_ui.dart';

import 'alarm_page.dart';
import 'alarms.dart';
import 'history_page.dart';
import 'lock.dart';
import 'meds_page.dart';
import 'onboarding.dart';
import 'refill.dart';
import 'settings_page.dart';
import 'store.dart';
import 'theme.dart';
import 'today_page.dart';
import 'widgets.dart';

class MeditoryApp extends StatelessWidget {
  const MeditoryApp({super.key, required this.store, this.taps = const Stream.empty(), this.launch});
  final Store store;

  /// 앱이 켜져 있을 때 누른 알림.
  final Stream<AlarmTarget> taps;

  /// 이 알림을 눌러 앱을 켰다.
  final AlarmTarget? launch;

  @override
  Widget build(BuildContext context) => StoreScope(
    store: store,
    child: MaterialApp(
      title: '메디토리',
      debugShowCheckedModeBanner: false,
      theme: appTheme(),
      locale: const Locale('ko'),
      supportedLocales: const [Locale('ko')],
      localizationsDelegates: GlobalMaterialLocalizations.delegates,
      // 앱 잠금은 화면 전체(팝업 포함) 위에 놓인다.
      builder: (context, child) => LockGate(child: child!),
      home: Builder(
        builder: (context) =>
            StoreScope.of(context).data.needsOnboarding ? const Onboarding() : Home(taps: taps, launch: launch),
      ),
    ),
  );
}

class Home extends StatefulWidget {
  const Home({super.key, required this.taps, this.launch});
  final Stream<AlarmTarget> taps;
  final AlarmTarget? launch;

  @override
  State<Home> createState() => _HomeState();
}

class _HomeState extends State<Home> with WidgetsBindingObserver {
  int _tab = 0, _historyVisit = 0;
  String? _day; // null이면 오늘
  late String _today;
  late final Store _store;
  late final StreamSubscription<AlarmTarget> _sub;
  late final Timer _clock;
  bool _started = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _sub = widget.taps.listen(_openAlarm);
    _clock = Timer.periodic(const Duration(seconds: 30), (_) => _checkDay());
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_started) return;
    _started = true;
    _store = StoreScope.of(context)..addListener(_watchDone);
    _today = _store.today;
    WidgetsBinding.instance.addPostFrameCallback((_) => _start());
  }

  /// 다 먹었다고 곧 안내할 약(약 id → 기다리는 타이머).
  final _doneTimers = <int, Timer>{};
  bool _opened = false;

  /// 남은 약까지만 먹는 약의 마지막 것을 먹었으면 한 번 안내한다. 복용 직후에는 5초 되돌리기를 쓸 수
  /// 있게 그 안내가 끝난 뒤에 띄운다. 알림 버튼으로 먹었으면 다음에 앱을 열 때 바로 띄운다.
  void _watchDone() {
    final wait = _opened ? const Duration(milliseconds: 5500) : Duration.zero;
    _opened = true;
    for (final m in _store.data.finishedMeds) {
      if (_store.data.doneAsked.contains(m.id) || _doneTimers.containsKey(m.id)) continue;
      if (_store.data.pastUse(m).count == 0) continue; // 처음부터 0개로 담은 약
      _doneTimers[m.id] = Timer(wait, () => unawaited(_askDone(m.id)));
    }
  }

  Future<void> _askDone(int id) async {
    _doneTimers.remove(id);
    // 그사이 되돌렸거나 채웠거나 옮겼으면 묻지 않는다.
    final m = _store.data.finishedMeds.where((x) => x.id == id).firstOrNull;
    if (m == null || !mounted || _store.data.doneAsked.contains(id)) return;
    await _store.markDoneAsked(id);
    if (mounted) await askDone(context, m);
  }

  void _start() {
    unawaited(_store.refresh());
    if (widget.launch != null) _openAlarm(widget.launch!);
  }

  void _openAlarm(AlarmTarget t) {
    if (!mounted) return;
    Navigator.of(context).popUntil((r) => r.isFirst);
    setState(() {
      _tab = 0;
      _day = t.day == _store.today ? null : t.day;
    });
    // 이미 다 챙겼으면 바로 오늘 화면.
    if (_store.data.pendingDoses(t.day, t.slot).isEmpty) return;
    Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => AlarmPage(t)));
  }

  void _checkDay() {
    _store.tick();
    if (_store.today == _today) return;
    _today = _store.today;
    setState(() => _day = null);
    unawaited(_store.refresh());
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state != AppLifecycleState.resumed) return;
    _checkDay();
    unawaited(_store.refresh());
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _store.removeListener(_watchDone);
    for (final t in _doneTimers.values) {
      t.cancel();
    }
    _sub.cancel();
    _clock.cancel();
    super.dispose();
  }

  void _go(int tab) => setState(() {
    _tab = tab;
    _day = null;
    // 기록 탭은 누를 때마다(이미 보고 있어도) 이번 달, 오늘로 돌아온다.
    if (tab == 1) _historyVisit++;
  });

  @override
  Widget build(BuildContext context) {
    final store = StoreScope.of(context);
    return PopScope(
      canPop: _tab == 0 && _day == null,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) _go(0);
      },
      child: Scaffold(
        body: switch (_tab) {
          0 => TodayPage(day: _day ?? store.today, onDay: (d) => setState(() => _day = d == store.today ? null : d)),
          1 => HistoryPage(key: ValueKey(_historyVisit)),
          2 => const MedsPage(),
          _ => const SettingsPage(),
        },
        bottomNavigationBar: _NavBar(tab: _tab, onTab: _go),
      ),
    );
  }
}

class _NavBar extends StatelessWidget {
  const _NavBar({required this.tab, required this.onTab});
  final int tab;
  final ValueChanged<int> onTab;

  @override
  Widget build(BuildContext context) {
    final s = Sz.of(context);
    Widget icon(int i, Color c) => switch (i) {
      0 => Icon(Icons.home_outlined, color: c),
      1 => Icon(Icons.calendar_today_outlined, color: c, size: 22),
      2 => PillIcon(color: c, size: 22),
      _ => Icon(Icons.settings_outlined, color: c),
    };
    return DecoratedBox(
      decoration: const BoxDecoration(
        color: Colors.white,
        border: Border(top: BorderSide(color: C.line, width: 2)),
      ),
      child: SafeArea(
        top: false,
        child: MediaQuery.withClampedTextScaling(
          maxScaleFactor: 1.4,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(8, 6, 8, 8),
            child: Row(
              children: [
                for (final (i, text) in const ['오늘', '기록', '약통', '설정'].indexed)
                  Expanded(
                    child: Tap(
                      selected: i == tab,
                      onTap: () => onTab(i),
                      child: Container(
                        width: 76,
                        constraints: const BoxConstraints(minHeight: 54),
                        padding: const EdgeInsets.symmetric(vertical: 4),
                        decoration: BoxDecoration(
                          color: i == tab ? C.chestnut : null,
                          borderRadius: BorderRadius.circular(20),
                        ),
                        child: Column(
                          mainAxisAlignment: MainAxisAlignment.center,
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            SizedBox(height: 24, child: Center(child: icon(i, i == tab ? Colors.white : C.sub))),
                            Text(
                              text,
                              maxLines: 1,
                              style: ts(
                                s.nav,
                                color: i == tab ? Colors.white : C.sub,
                                weight: i == tab ? bold : FontWeight.w400,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
