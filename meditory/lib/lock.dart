import 'dart:async';

import 'package:flutter/services.dart';
import 'package:local_auth/local_auth.dart';
import 'package:local_auth_android/local_auth_android.dart';
import 'package:material_ui/material_ui.dart';

import 'store.dart';
import 'theme.dart';
import 'widgets.dart';

/// 다른 앱에 갔다가 이 시간이 지나 돌아오면 다시 잠근다.
const lockAfter = Duration(minutes: 1);

/// 폰의 잠금(지문, 얼굴, 폰 비밀번호·PIN·패턴)으로 확인하는 일. 앱 전용 비밀번호는 없다.
/// 테스트에서는 가짜로 바꾼다.
abstract class Locker {
  /// 폰에 화면 잠금이 만들어져 있는지.
  Future<bool> available();

  /// 폰의 잠금 확인 창을 띄운다. 확인되면 true. 취소하거나 실패하면 false.
  Future<bool> authenticate(String reason);

  /// 최근 앱 목록의 미리보기에서 내용을 가릴지.
  Future<void> setPrivate(bool on);

  /// 폰을 켠 뒤 흐른 시간(잠든 시간 포함). 폰 시계를 바꿔도 달라지지 않는다. 알 수 없으면 null.
  Future<Duration?> uptime();
}

/// 잠금을 쓰지 않을 때(테스트 기본값).
class NoLock implements Locker {
  const NoLock();
  @override
  Future<bool> available() async => false;
  @override
  Future<bool> authenticate(String reason) async => false;
  @override
  Future<void> setPrivate(bool on) async {}
  @override
  Future<Duration?> uptime() async => null;
}

class DeviceLock implements Locker {
  final _auth = LocalAuthentication();
  static const _channel = MethodChannel('meditory/privacy');

  @override
  Future<bool> available() async {
    try {
      return await _auth.isDeviceSupported();
    } catch (_) {
      return false;
    }
  }

  @override
  Future<bool> authenticate(String reason) async {
    try {
      return await _auth.authenticate(
        localizedReason: reason,
        authMessages: const [AndroidAuthMessages(signInTitle: '메디토리', cancelButton: '취소')],
      );
    } catch (_) {
      // 취소, 여러 번 틀림, 잠금 없음 모두 "확인 안 됨"으로 본다.
      return false;
    }
  }

  @override
  Future<void> setPrivate(bool on) async {
    try {
      await _channel.invokeMethod<void>('setPrivate', on);
    } catch (_) {}
  }

  @override
  Future<Duration?> uptime() async {
    try {
      final ms = await _channel.invokeMethod<int>('uptime');
      return ms == null ? null : Duration(milliseconds: ms);
    } catch (_) {
      return null;
    }
  }
}

/// 앱 잠금이 켜져 있으면 내용을 가리고 폰의 잠금 확인을 거친다.
///
/// 화면 전체(팝업, 안내 포함) 위에 놓인다. 가려진 동안에도 아래 화면은 그대로 살아 있어서,
/// 적던 글이나 열어 둔 창이 사라지지 않는다.
class LockGate extends StatefulWidget {
  const LockGate({super.key, required this.child});
  final Widget child;

  @override
  State<LockGate> createState() => _LockGateState();
}

class _LockGateState extends State<LockGate> with WidgetsBindingObserver {
  late Store _store;
  bool _started = false;

  /// 잠겨 있다(확인해야 열린다).
  bool _locked = false;

  /// 앱을 떠나 있는 동안 내용을 가려 둔다. 금방 돌아오면 확인 없이 걷는다.
  bool _veil = false;
  bool _asking = false, _resumed = true, _lockOn = false;
  Future<Duration?>? _leftAt;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_started) return;
    _started = true;
    _store = StoreScope.of(context)..addListener(_onStore);
    _lockOn = _wanted;
    unawaited(_store.locker.setPrivate(_lockOn));
    // 앱을 새로 열면 잠근 채 시작하고, 확인 창을 한 번 자동으로 띄운다.
    if (_lockOn) {
      _locked = true;
      WidgetsBinding.instance.addPostFrameCallback((_) => _ask());
    }
  }

  /// 첫 온보딩 중에는 잠그지 않는다.
  bool get _wanted => _store.data.appLock && !_store.data.needsOnboarding;

  void _onStore() {
    if (_wanted == _lockOn) return;
    _lockOn = _wanted;
    unawaited(_store.locker.setPrivate(_lockOn));
    if (!_lockOn && (_locked || _veil)) {
      setState(() {
        _locked = false;
        _veil = false;
      });
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _store.removeListener(_onStore);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    final resumed = state == AppLifecycleState.resumed;
    if (resumed == _resumed) return;
    _resumed = resumed;
    // 폰의 잠금 확인 창이 떠 있는 동안에도 앱은 잠깐 뒤로 간 것처럼 보인다.
    if (_asking || !_lockOn) return;
    if (!resumed) {
      if (_locked) return;
      // 떠나는 순간부터 가려 두어, 돌아왔을 때 내용이 잠깐이라도 비치지 않게 한다.
      FocusManager.instance.primaryFocus?.unfocus();
      _leftAt = _store.locker.uptime();
      setState(() => _veil = true);
    } else if (_locked) {
      unawaited(_ask());
    } else if (_veil) {
      unawaited(_comeBack());
    }
  }

  Future<void> _comeBack() async {
    final left = await _leftAt, now = await _store.locker.uptime();
    if (!mounted) return;
    // 시간을 알 수 없거나 거꾸로 갔으면 잠근다.
    final away = left == null || now == null ? null : now - left;
    if (away != null && !away.isNegative && away < lockAfter) {
      setState(() => _veil = false);
    } else {
      setState(() => _locked = true);
      unawaited(_ask());
    }
  }

  Future<void> _ask() async {
    if (_asking || !_locked || !mounted) return;
    _asking = true;
    final toast = toaster(context);
    try {
      if (!await _store.locker.available()) {
        // 폰의 화면 잠금이 없어졌다. 기록에 못 들어가는 일이 없게 앱 잠금을 끄고 알린다.
        await _store.dropAppLock();
        toast('폰에 화면 잠금이 없어서 앱 잠금을 껐어요. 다시 쓰려면 화면 잠금을 만든 뒤 설정에서 켜 주세요', null);
        return;
      }
      final ok = await _store.locker.authenticate('메디토리를 열려면 확인해 주세요');
      if (ok && mounted) {
        setState(() {
          _locked = false;
          _veil = false;
        });
      }
    } finally {
      _asking = false;
    }
  }

  @override
  Widget build(BuildContext context) {
    final covered = _locked || _veil;
    return Stack(
      children: [
        // 가려진 동안 그리지도, 누르지도, 읽지도 못하게 하되 상태는 그대로 둔다.
        Offstage(
          offstage: covered,
          child: TickerMode(enabled: !covered, child: widget.child),
        ),
        if (covered) _LockScreen(onUnlock: _locked ? _ask : null),
      ],
    );
  }
}

/// 잠금 화면. 약 이름, 개수, 복용 여부는 보이지 않는다.
class _LockScreen extends StatelessWidget {
  const _LockScreen({required this.onUnlock});

  /// null이면 잠깐 가려 둔 것이라 버튼이 없다.
  final VoidCallback? onUnlock;

  @override
  Widget build(BuildContext context) {
    final s = Sz.of(context);
    return Scaffold(
      backgroundColor: C.cream,
      body: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(24),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                const Squirrel('hello', size: 180, label: '알약을 안은 다람쥐'),
                const SizedBox(height: 24),
                if (onUnlock != null) ...[
                  Semantics(
                    header: true,
                    child: Text(
                      '메디토리가 잠겨 있어요',
                      textAlign: TextAlign.center,
                      style: ts(s.hero, weight: bold),
                    ),
                  ),
                  const SizedBox(height: 8),
                  Text(
                    '지문, 얼굴, 폰 비밀번호로 열 수 있어요',
                    textAlign: TextAlign.center,
                    style: ts(s.big ? 18 : 15, color: C.sub),
                  ),
                  const SizedBox(height: 28),
                  WideButton('잠금 풀기', onTap: onUnlock!),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }
}
