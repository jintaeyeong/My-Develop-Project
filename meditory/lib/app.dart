import 'dart:async';

import 'package:material_ui/material_ui.dart';

import 'alarm_page.dart';
import 'alarms.dart';
import 'history_page.dart';
import 'lock.dart';
import 'meds_page.dart';
import 'onboarding.dart';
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
    _store = StoreScope.of(context);
    _today = _store.today;
    WidgetsBinding.instance.addPostFrameCallback((_) => _start());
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
