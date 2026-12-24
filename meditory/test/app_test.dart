import 'package:flutter/foundation.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:meditory/alarms.dart';
import 'package:meditory/app.dart';
import 'package:meditory/lock.dart';
import 'package:meditory/links.dart';
import 'package:meditory/model.dart';
import 'package:meditory/settings_page.dart';
import 'package:meditory/store.dart';
import 'package:meditory/theme.dart';
import 'package:meditory/widgets.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'helpers.dart';

const longName = '혈압약 (암로디핀베실산염 5mg) 아침에 드시는 하얀 약';

/// 약 추가 화면에서 남은 양을 적는다(새 약은 빈칸이라 적어야 저장된다).
Future<void> typeStock(WidgetTester tester, [String amount = '30']) async {
  await tester.enterText(find.byKey(const Key('stock')), amount);
  await tester.pump();
}

/// 접어 둔 "먹는 요일 · 시작하는 날 · 식사"를 펼친다.
Future<void> unfold(WidgetTester tester) async {
  final summary = find.text('먹는 요일 · 시작하는 날 · 식사');
  await tester.ensureVisible(summary);
  await tester.pumpAndSettle();
  await tester.tap(summary);
  await tester.pumpAndSettle();
}

/// 새 약을 저장한 직후의 창에서 [다 했어요]를 누른다.
Future<void> done(WidgetTester tester) async {
  await tester.tap(find.text('다 했어요'));
  await tester.pumpAndSettle();
}

void main() {
  setUpAll(sqfliteFfiInit);
  // 빗나간 누르기는 그냥 넘어가지 않게 실패로 본다.
  WidgetController.hitTestWarningShouldBeFatal = true;

  Future<Store> start(
    WidgetTester tester, {
    bool big = false,
    double scale = 1,
    List<String> names = const [longName],
    bool onboarded = true,
    bool exact = true,
    double width = 360,
    double height = 760,
    DateTime Function()? clock,
    FakeLock? lock,
    bool appLock = false,
  }) async {
    tester.view
      ..physicalSize = Size(width * 3, height * 3)
      ..devicePixelRatio = 3;
    tester.platformDispatcher.textScaleFactorTestValue = scale;
    addTearDown(tester.view.reset);
    addTearDown(tester.platformDispatcher.clearAllTestValues);
    final store = await Store.open(
      await memoryRepo(),
      FakeAlarms()..exact = exact,
      clock: clock ?? () => at(today, '09:12'),
      locker: lock ?? const NoLock(),
    );
    await store.setBig(big);
    if (onboarded) await store.finishOnboarding();
    for (final n in names) {
      await store.saveMed(null, name: n, dose: 10, unit: '정', meal: '식후', stock: 300, slots: [Slot.morning]);
    }
    // 잠금은 약을 다 담은 뒤에 켠다(켠 화면에서는 잠기지 않는다).
    if (appLock) await store.setAppLock(true);
    await tester.pumpWidget(MeditoryApp(store: store));
    await tester.pumpAndSettle();
    return store;
  }

  testWidgets('복용 → 지우기 확인 창 → 되돌리기, 안내는 5초 뒤 사라진다', (tester) async {
    final store = await start(tester, names: ['비타민D']);
    await tester.tap(find.text('복용'));
    await tester.pumpAndSettle();
    expect(find.text('도토리 1개를 얻었어요!'), findsNWidgets(2)); // 카드와 안내
    expect(find.text('09:12 복용 · 1정'), findsOneWidget);

    await tester.tap(find.text('먹었어요'));
    await tester.pumpAndSettle();
    expect(find.text('먹은 기록을 지울까요?'), findsOneWidget);
    expect(find.text('오늘 09:12에 먹은 기록이 사라져요.\n이날 얻은 도토리 1개도 함께 빠져요.'), findsOneWidget);
    await tester.tap(find.text('그대로 두기'));
    await tester.pumpAndSettle();
    expect(store.data.allTaken(today), isTrue);

    await tester.tap(find.text('먹었어요'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('기록 지우기'));
    await tester.pumpAndSettle();
    expect(store.data.doses(today).single.pending, isTrue);
    await tester.tap(find.text('되돌리기'));
    await tester.pumpAndSettle();
    expect(store.data.allTaken(today), isTrue);

    await tester.tap(find.text('먹었어요'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('기록 지우기'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500)); // 안내가 다 올라온 뒤부터 5초
    await tester.pump(const Duration(seconds: 4));
    expect(find.text('되돌리기'), findsOneWidget);
    await tester.pump(const Duration(seconds: 2));
    await tester.pumpAndSettle();
    expect(find.text('되돌리기'), findsNothing);
  });

  group('온보딩', () {
    Future<void> tap(WidgetTester tester, String text) async {
      await tester.tap(find.text(text));
      await tester.pumpAndSettle();
    }

    testWidgets('건너뛰기는 글씨 크기로 가고, 고르면 바로 커지고, 뒤로 가기는 앞 장으로 간다', (tester) async {
      final store = await start(tester, names: [], onboarded: false);
      final alarms = store.alarms as FakeAlarms..ok = false;
      expect(find.text('약 드실 시간,\n메디토리가 챙겨 드려요'), findsOneWidget);
      expect(find.bySemanticsLabel('4장 중 1장'), findsOneWidget);
      expect(find.text('개인정보 처리방침 보기'), findsOneWidget);
      await tap(tester, '다음');
      expect(find.text('먹고 나서\n[복용]만 누르세요'), findsOneWidget);
      await tap(tester, '건너뛰기');
      expect(find.bySemanticsLabel('4장 중 3장'), findsOneWidget);
      expect(find.text('건너뛰기'), findsNothing);

      double titleSize() => tester.widget<Text>(find.text('글씨 크기를\n골라 주세요')).style!.fontSize!;
      final before = titleSize();
      await tap(tester, '크게');
      expect(store.data.big, isTrue);
      expect(titleSize(), greaterThan(before));

      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(find.bySemanticsLabel('4장 중 2장'), findsOneWidget);
      await tester.fling(find.byType(PageView), const Offset(-300, 0), 1000); // 옆으로 밀기
      await tester.pumpAndSettle();
      await tap(tester, '이 크기로 할게요');
      expect(find.text('약 드실 시간에\n알려 드릴까요?'), findsOneWidget);

      // 나중에 해도 그대로 끝나고, 권한은 묻지 않는다.
      await tap(tester, '나중에 할게요');
      expect((alarms.asked, store.data.onboarded), (0, true));
      expect(find.text('바구니가 비어 있어요'), findsOneWidget);
    });

    testWidgets('[알림 받기]를 눌렀을 때만 알림 권한을 묻고, 초기화하면 다시 나온다', (tester) async {
      final store = await start(tester, names: [], onboarded: false);
      final alarms = store.alarms as FakeAlarms..ok = false;
      await tap(tester, '건너뛰기');
      await tap(tester, '이 크기로 할게요');
      expect(alarms.asked, 0);
      await tap(tester, '알림 받기');
      expect(alarms.asked, 1);
      expect(find.text('바구니가 비어 있어요'), findsOneWidget);

      await tap(tester, '설정');
      await tester.scrollUntilVisible(find.text('초기화'), 200, scrollable: find.byType(Scrollable).first);
      await tester.pumpAndSettle();
      await tap(tester, '초기화');
      await tap(tester, '모두 지우기');
      expect(find.text('약 드실 시간,\n메디토리가 챙겨 드려요'), findsOneWidget);
    });

    testWidgets('이미 약이 있으면 나오지 않는다', (tester) async {
      await start(tester, names: ['비타민D'], onboarded: false);
      expect(find.bySemanticsLabel('4장 중 1장'), findsNothing);
      expect(find.text('비타민D'), findsOneWidget);
    });

    for (final (height, big, gap) in [(760.0, false, 40.0), (760.0, true, 40.0), (568.0, true, 24.0)]) {
      testWidgets('점과 버튼 사이는 네 장 모두 $gap: 화면 높이 $height, 크게 보기 $big', (tester) async {
        await start(tester, names: [], onboarded: false, big: big, width: height == 568 ? 320 : 360, height: height);
        final seen = <double>[];
        for (var page = 1; page <= 4; page++) {
          final dots = tester.getRect(find.bySemanticsLabel('4장 중 $page장'));
          expect(tester.getRect(find.byType(WideButton)).top - dots.bottom, gap);
          seen.add(dots.top);
          if (page < 4) await tap(tester, page == 3 ? '이 크기로 할게요' : '다음');
        }
        expect(seen.toSet(), hasLength(1)); // 네 장 모두 같은 자리
      });
    }

    // 작은 화면(320x568), 크게 보기, 폰 글씨 최대에서도 아래 버튼이 눌린다(가려지면 tap이 실패한다).
    for (final (big, scale) in [(false, 1.0), (true, 1.3), (true, 2.0)]) {
      testWidgets('작은 화면에서도 버튼이 안 가려진다: 크게 보기 $big, 폰 글씨 $scale배', (tester) async {
        final store = await start(tester, names: [], onboarded: false, big: big, scale: scale, width: 320, height: 568);
        await tap(tester, '건너뛰기');
        await tester.binding.handlePopRoute();
        await tester.pumpAndSettle();
        await tester.binding.handlePopRoute();
        await tester.pumpAndSettle();
        expect(find.bySemanticsLabel('4장 중 1장'), findsOneWidget);
        await tap(tester, '다음');
        await tap(tester, '다음');
        await tester.ensureVisible(find.text('기본'));
        await tester.pumpAndSettle();
        await tap(tester, '기본');
        await tap(tester, '이 크기로 할게요');
        await tap(tester, '나중에 할게요');
        expect(store.data.onboarded, isTrue);
      });
    }
  });

  testWidgets('빈 바구니에서 첫 약을 담는다', (tester) async {
    final store = await start(tester, names: [], big: true);
    (store.alarms as FakeAlarms).ok = false;
    expect(find.text('바구니가 비어 있어요'), findsOneWidget);

    await tester.ensureVisible(find.text('+ 첫 약 담기'));

    await tester.pumpAndSettle();
    await tester.tap(find.text('+ 첫 약 담기'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('저장하기'));
    await tester.pump();
    expect(find.text('약 이름을 적어 주세요'), findsOneWidget);
    await tester.enterText(find.byType(TextField).first, longName);
    await tester.pump();
    await tester.ensureVisible(find.text('편할 때'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('편할 때'));
    await tester.pump();
    await tester.tap(find.text('저녁'));
    await tester.pump();
    await typeStock(tester);
    await tester.tap(find.text('저장하기'));
    await tester.pumpAndSettle();
    await done(tester);
    expect(store.data.activeMeds.single.slots, [Slot.evening]);
    expect(find.text(longName), findsOneWidget);
    expect((store.alarms as FakeAlarms).asked, 0); // 알림 권한은 온보딩에서만 묻는다
  });

  testWidgets('첫 약을 담으면 제시간에 알림을 한 번 권하고, 거절하면 설정에만 남는다', (tester) async {
    final store = await start(tester, names: [], exact: false);
    final alarms = store.alarms as FakeAlarms;
    Future<void> add(String name) async {
      final first = find.text('+ 첫 약 담기');
      if (first.evaluate().isEmpty) {
        await tester.tap(find.text('약통'));
        await tester.pumpAndSettle();
      }
      await tester.tap(first.evaluate().isNotEmpty ? first : find.text('+ 평소 먹는 약 추가'));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField).first, name);
      await tester.tap(find.text('아침'));
      await tester.pump();
      await typeStock(tester);
      await tester.tap(find.text('저장하기'));
      await tester.pumpAndSettle();
      await done(tester);
    }

    await add('비타민D');
    expect(find.text('약 시간에 딱 맞춰\n알려 드릴까요?'), findsOneWidget);
    await tester.tap(find.text('나중에 할게요'));
    await tester.pumpAndSettle();
    expect((store.data.askedExact, alarms.exactAsked), (true, 0));

    await tester.pump(const Duration(seconds: 4));
    await tester.pumpAndSettle();
    await add('마그네슘');
    expect(find.text('나중에 할게요'), findsNothing);

    await tester.pump(const Duration(seconds: 4));
    await tester.pumpAndSettle();
    await tester.tap(find.text('설정'));
    await tester.pumpAndSettle();
    expect(find.text('알림이 늦을 수 있어요'), findsOneWidget);
    alarms.onRequestExact = () => alarms.exact = true;
    await tester.tap(find.text('제시간에 울리게 하기'));
    await tester.pumpAndSettle();
    expect(alarms.exactAsked, 1);
    expect(find.text('알림이 늦을 수 있어요'), findsNothing);
    expect(find.text('제시간에 울리게 하기'), findsNothing);
  });

  for (final (big, width) in [(false, 360.0), (true, 320.0)]) {
    testWidgets('약 추가: 반 알, 기타 단위, mL, 직접 입력 (크게 보기 $big, 폭 $width)', (tester) async {
      final store = await start(tester, names: [], big: big, width: width);
      Future<void> tap(Finder f) async {
        await tester.ensureVisible(f);
        await tester.pumpAndSettle();
        await tester.tap(f);
        await tester.pumpAndSettle();
      }

      await tap(find.text('+ 첫 약 담기'));
      await tester.enterText(find.byType(TextField).first, '감기약');
      await tap(find.text('아침'));

      // 정은 반 알씩, 가장 적게는 반 알.
      expect(find.text('한 번에 1정'), findsOneWidget);
      await tap(find.bySemanticsLabel('줄이기'));
      await tap(find.bySemanticsLabel('줄이기'));
      expect(find.text('한 번에 반 알'), findsOneWidget);
      await tap(find.bySemanticsLabel('늘리기'));
      await tap(find.bySemanticsLabel('늘리기'));
      expect(find.text('한 번에 1알 반'), findsOneWidget);
      // 캡슐은 반 개가 없으니 1로 맞춘다.
      await tap(find.text('캡슐'));
      expect(find.text('한 번에 1캡슐'), findsOneWidget);

      // 기타 → mL: 숫자를 직접 적는다.
      await tap(find.text('기타'));
      expect(find.text('단위 고르기'), findsOneWidget);
      await tap(find.text('방울'));
      expect(find.text('한 번에 1방울'), findsOneWidget);
      expect(find.text('기타'), findsNothing); // 그 자리에 고른 단위가 보인다
      await tap(find.text('방울').first); // 남은 양 옆에도 단위가 보이므로 첫째 것
      await tap(find.text('mL'));
      final amount = find.byType(TextField).at(1); // 이름, 먹는 양, 남은 양 순서
      await tester.enterText(amount, '7.5');
      await tester.pump();
      expect(find.text('한 번에 7.5mL'), findsOneWidget);
      await tester.enterText(amount, '0');
      await tester.pump();
      await tester.tap(find.text('저장하기'));
      await tester.pump();
      expect(find.text('한 번에 먹는 양을 0보다 크게 적어 주세요'), findsOneWidget);
      expect(store.data.meds, isEmpty);
      await tester.enterText(amount, '7.5');
      await tester.pump(const Duration(seconds: 6));
      await tester.pumpAndSettle();
      // 남은 양을 안 적으면 저장되지 않고 그 칸을 알려 준다.
      await tester.tap(find.text('저장하기'));
      await tester.pump();
      expect(find.text('지금 남은 양을 적어 주세요'), findsOneWidget);
      expect(store.data.meds, isEmpty);
      await tester.pump(const Duration(seconds: 6));
      await tester.pumpAndSettle();
      await typeStock(tester, '100');
      await tester.tap(find.text('저장하기'));
      await tester.pumpAndSettle();
      await done(tester);
      expect(store.data.meds.single.doseText, '7.5mL');
      expect(find.textContaining('7.5mL'), findsWidgets);
      await tester.pump(const Duration(seconds: 4));
      await tester.pumpAndSettle();

      // 고쳐서 직접 입력: 비어 있으면 안 되고, 앞뒤 공백은 뺀다. 7.5는 안 되는 단위라 1로 맞춘다.
      await tap(find.text('약통'));
      await tap(find.text('감기약'));
      await tap(find.text('mL').first);
      await tap(find.text('직접 입력'));
      await tester.tap(find.text('이 단위로 할게요'));
      await tester.pumpAndSettle();
      expect(find.text('단위 고르기'), findsOneWidget);
      await tester.enterText(find.byType(TextField).last, '  스푼 ');
      await tester.pump();
      await tester.tap(find.text('이 단위로 할게요'));
      await tester.pumpAndSettle();
      expect(find.text('한 번에 1스푼'), findsOneWidget);
      await tester.tap(find.text('저장하기'));
      await tester.pumpAndSettle();
      expect((store.data.activeMeds.single.unit, store.data.activeMeds.single.dose), ('스푼', 10));
    });
  }

  for (final (big, width) in [(false, 360.0), (true, 320.0)]) {
    testWidgets('약 추가: 먹는 요일을 고른다 (크게 보기 $big, 폭 $width)', (tester) async {
      final store = await start(tester, names: [], big: big, width: width); // 오늘은 화요일
      Future<void> tap(Finder f) async {
        await tester.ensureVisible(f);
        await tester.pumpAndSettle();
        await tester.tap(f);
        await tester.pumpAndSettle();
      }

      await tap(find.text('+ 첫 약 담기'));
      await tester.enterText(find.byType(TextField).first, '혈압약');
      await tap(find.text('아침'));
      await typeStock(tester);
      await unfold(tester);
      // 새 약은 일곱 요일 모두, "매일" 스위치가 켜져 있다.
      bool daily() => tester.widget<Switch>(find.byType(Switch)).value;
      expect((find.text('매일').evaluate().length, daily()), (1, true));
      expect(tester.getSize(find.byType(Switch)).height, greaterThanOrEqualTo(48));
      expect(find.bySemanticsLabel('매일'), findsOneWidget);
      // 끄면 모두 해제되고 저장할 수 없다. 켜면 모두 고른다.
      await tap(find.byType(Switch));
      expect((daily(), find.text('요일을 골라 주세요').evaluate().length), (false, 1));
      await tester.tap(find.text('저장하기'));
      await tester.pump();
      expect(find.text('먹는 요일을 하나 이상 골라 주세요'), findsOneWidget);
      expect(store.data.meds, isEmpty);
      await tester.pump(const Duration(seconds: 4));
      await tester.pumpAndSettle();
      await tap(find.text('매일'));
      expect((daily(), find.text('요일을 골라 주세요').evaluate().length), (true, 0));
      // 하나라도 빼면 저절로 꺼지고 나머지는 그대로다.
      for (final d in ['화', '목', '토', '일']) {
        await tap(find.bySemanticsLabel('$d요일'));
      }
      expect((find.text('주 3일').evaluate().length, daily()), (1, false));
      // 다시 다 고르면 저절로 켜진다.
      for (final d in ['화', '목', '토', '일']) {
        await tap(find.bySemanticsLabel('$d요일'));
      }
      expect((daily(), find.text('주 3일').evaluate().length), (true, 0));
      for (final d in ['화', '목', '토', '일']) {
        await tap(find.bySemanticsLabel('$d요일'));
      }
      expect(find.textContaining('먹을 수 있어요'), findsOneWidget);

      // 하나도 없으면 저장되지 않고 이유를 알려 준다.
      for (final d in ['월', '수', '금']) {
        await tap(find.bySemanticsLabel('$d요일'));
      }
      expect(find.text('요일을 골라 주세요'), findsOneWidget);
      await tester.tap(find.text('저장하기'));
      await tester.pump();
      expect(find.text('먹는 요일을 하나 이상 골라 주세요'), findsOneWidget);
      expect(store.data.meds, isEmpty);
      await tester.pump(const Duration(seconds: 4));
      await tester.pumpAndSettle();

      for (final d in ['월', '수', '금']) {
        await tap(find.bySemanticsLabel('$d요일'));
      }
      await tester.tap(find.text('저장하기'));
      await tester.pumpAndSettle();
      await done(tester);
      expect(store.data.meds.single.days, mwf);
      // 약은 있지만 오늘(화)은 쉬는 날.
      expect(find.text('오늘은 드실 약이 없어요'), findsOneWidget);
      expect(find.text('바구니가 비어 있어요'), findsNothing);
      await tester.pump(const Duration(seconds: 4));
      await tester.pumpAndSettle();

      await tester.tap(find.text('약통'));
      await tester.pumpAndSettle();
      expect(find.text('월·수·금 · 하루 1번 · 아침 · 1정'), findsOneWidget);
      expect(find.text('3월 1일까지 먹을 수 있어요 (30일분)'), findsOneWidget);
      // 내 약통은 두 묶음으로 나뉘고, 묶음마다 추가 버튼이 있다.
      expect(find.text('평소 먹는 약', findRichText: true), findsOneWidget);
      expect((find.text('+ 평소 먹는 약 추가').evaluate().length, find.text('+ 새 약 추가').evaluate().length), (1, 0));

      // 내일(수)은 먹는 날.
      expect(store.data.doses('2026-12-23'), hasLength(1));
    });
  }

  group('비상약', () {
    Future<void> tap(WidgetTester tester, Finder f) async {
      await tester.ensureVisible(f);
      await tester.pumpAndSettle();
      await tester.tap(f);
      await tester.pumpAndSettle();
    }

    Future<void> waitToast(WidgetTester tester) async {
      await tester.pump(const Duration(seconds: 4));
      await tester.pumpAndSettle();
    }

    for (final (big, width) in [(false, 360.0), (true, 320.0)]) {
      testWidgets('약 추가에서 종류를 바꾼다: 적던 이름과 양은 남고 칸만 바뀐다 (크게 보기 $big, 폭 $width)', (tester) async {
        final store = await start(tester, names: [], big: big, width: width, exact: false);
        await tap(tester, find.text('+ 첫 약 담기'));
        await tester.enterText(find.byType(TextField).first, '두통약');
        await tap(tester, find.bySemanticsLabel('줄이기'));
        expect(find.text('한 번에 반 알'), findsOneWidget);

        await tap(tester, find.text('비상약'));
        for (final gone in ['먹는 때', '먹는 요일', '먹기 시작하는 날', '식사']) {
          expect(find.text(gone), findsNothing);
        }
        expect(find.text('두통약'), findsOneWidget);
        expect(find.text('한 번에 반 알'), findsOneWidget);
        expect(find.textContaining('다시 먹기까지 간격', findRichText: true), findsOneWidget);

        await tap(tester, find.text('평소 먹는 약'));
        expect((find.text('먹는 때').evaluate().length, find.text('두통약').evaluate().length), (1, 1));
        await tap(tester, find.text('비상약'));
        await tap(tester, find.text('4시간'));
        await typeStock(tester);
        await tester.tap(find.text('저장하기'));
        await tester.pumpAndSettle();
        expect(find.text('두통약\n약통의 비상약에 넣었어요'), findsOneWidget); // 열 때와 다른 종류로 담았다
        await done(tester);

        final m = store.data.rescueMeds.single;
        expect((m.name, m.doseText, m.gap, m.stockText), ('두통약', '반 알', 4, '30정'));
        // 제시간 알림 안내는 평소 먹는 약을 담았을 때만.
        expect(find.text('나중에 할게요'), findsNothing);
        await waitToast(tester);

        // 비상약만 있어도 빈 바구니나 온보딩이 아니라 오늘 화면.
        expect(find.text('평소 먹는 약과 영양제는 없어요'), findsOneWidget);
        expect(find.text('바구니가 비어 있어요'), findsNothing);
        expect(store.data.needsOnboarding, isFalse);

        // 내 약: 비상약이 있으니 두 묶음 제목이 보인다. 고칠 때는 종류를 바꿀 수 없다.
        await tap(tester, find.text('약통'));
        expect(find.text('평소 먹는 약', findRichText: true), findsOneWidget);
        expect(find.text('비상약  필요할 때만', findRichText: true), findsOneWidget);
        expect(find.text('반 알 · 4시간 간격'), findsOneWidget);
        expect(find.text('곧 떨어져요'), findsNothing);
        await tap(tester, find.text('두통약'));
        expect(find.text('비상약 수정'), findsOneWidget);
        expect(find.text('먹는 때'), findsNothing);
      });

      testWidgets('먹고, 간격을 알리고, 또 먹고, 취소하고, 되돌린다 (크게 보기 $big, 폭 $width)', (tester) async {
        var now = at(today, '09:12');
        final store = await start(tester, names: ['비타민D'], big: big, width: width, clock: () => now);
        await store.saveRescueMed(null, name: '두통약', dose: 10, unit: '정', stock: 40, gap: 4);
        await tester.pumpAndSettle();
        Med pill() => store.data.rescueMeds.single;

        await tap(tester, find.bySemanticsLabel('비상약 먹은 것 기록하기'));
        expect(find.text('아직 먹은 기록이 없어요'), findsOneWidget);
        expect(find.textContaining('남은 4정', findRichText: true), findsOneWidget);
        // 이유 버튼의 글자는 칸의 가로세로 한가운데에 있다(고르기 전과 뒤 모두).
        void centered(String reason) {
          final chip = tester.getRect(find.ancestor(of: find.text(reason), matching: find.byType(Container)).first);
          final text = tester.getRect(find.text(reason));
          expect((text.center.dx - chip.center.dx).abs(), lessThan(0.6));
          expect((text.center.dy - chip.center.dy).abs(), lessThan(0.6));
          // 글자 상자가 칸 높이만큼 늘어나 있으면 글자는 그 위쪽에 그려진다. 늘어나지 않았는지도 본다.
          final p = tester.renderObject<RenderParagraph>(
            find.descendant(of: find.text(reason), matching: find.byType(RichText)),
          );
          expect(p.size.height, closeTo(p.getMaxIntrinsicHeight(p.size.width), 0.6));
        }

        rescueReasons.forEach(centered);
        // 이유는 안 골라도 되지만, 고르면 기록에 남는다.
        await tap(tester, find.text('두통'));
        centered('두통');
        await tap(tester, find.text('두통')); // 다시 누르면 해제
        await tap(tester, find.text('두통'));
        await tap(tester, find.text('지금 먹었어요'));
        expect(find.text('두통약 기록했어요'), findsOneWidget);
        expect(find.text('09:12 복용 · 두통 · 1정'), findsOneWidget);
        expect(find.textContaining('오늘 먹은 비상약', findRichText: true), findsOneWidget);
        // 발자국과 먹은 횟수에는 세지 않는다.
        expect(find.text('오늘 0 / 1번 먹었어요'), findsOneWidget);
        await waitToast(tester);

        now = at(today, '11:12');
        await tap(tester, find.bySemanticsLabel('비상약 먹은 것 기록하기'));
        expect(find.text('마지막으로 먹은 때: 오늘 09:12'), findsOneWidget);
        expect(find.text('마지막으로 먹은 지 2시간 됐어요. 정한 간격은 4시간이에요'), findsOneWidget);
        expect(find.textContaining('곧 떨어져요', findRichText: true), findsOneWidget); // 3정 남음
        await tap(tester, find.text('지금 먹었어요')); // 막지 않는다
        expect(find.text('11:12 복용 · 1정'), findsOneWidget);
        expect((store.data.rescuesOn(today).length, pill().stockText), (2, '2정'));
        await waitToast(tester);

        // 취소: 같은 모양의 확인 창을 거친다.
        await tap(tester, find.bySemanticsLabel('두통약 09:12 기록 취소'));
        expect(find.text('먹은 기록을 지울까요?'), findsOneWidget);
        expect(find.text('09:12에 먹은 비상약 기록이 사라져요.\n마지막으로 먹은 시간도 다시 계산돼요.'), findsOneWidget);
        await tester.tap(find.text('그대로 두기'));
        await tester.pumpAndSettle();
        expect(store.data.rescues, hasLength(2));
        await tap(tester, find.bySemanticsLabel('두통약 09:12 기록 취소'));
        await tester.tap(find.text('기록 지우기'));
        await tester.pumpAndSettle();
        expect((store.data.rescues.single.time, pill().stockText), ('11:12', '3정'));
        expect(find.text('비상약 기록을 지웠어요'), findsOneWidget);
        await tester.tap(find.text('되돌리기'));
        await tester.pumpAndSettle();
        expect((store.data.rescues.length, pill().stockText), (2, '2정'));
        await waitToast(tester);

        // 기록: 이번 달 횟수와 그날 비상약 줄. 복용률은 그대로(비타민D 0/1).
        await tap(tester, find.text('기록'));
        expect(find.text('비상약  2번', findRichText: true), findsOneWidget);
        expect(find.bySemanticsLabel('12월 22일 일부 비상약'), findsOneWidget);
        await tap(tester, find.text('22'));
        await tester.scrollUntilVisible(find.text('11:12 복용 · 1정'), 200, scrollable: find.byType(Scrollable).first);
        expect(find.text('09:12 복용 · 두통 · 1정'), findsOneWidget);

        // 내 약: 2정이면 곧 떨어져요.
        await tap(tester, find.text('약통'));
        await tester.scrollUntilVisible(find.text('두통약'), 200, scrollable: find.byType(Scrollable).first);
        expect(find.text('곧 떨어져요'), findsOneWidget);
      });
    }

    testWidgets('등록한 비상약이 없으면 추가를 권하고, 누르면 비상약이 골라진 약 추가가 열린다', (tester) async {
      final store = await start(tester, names: ['비타민D']);
      await tap(tester, find.bySemanticsLabel('비상약 먹은 것 기록하기'));
      expect(find.text('등록한 비상약이 없어요'), findsOneWidget);
      expect(find.text('지금 먹었어요'), findsNothing);
      await tap(tester, find.text('+ 비상약 추가하기'));
      expect(find.textContaining('다시 먹기까지 간격', findRichText: true), findsOneWidget);
      expect(find.text('먹는 때'), findsNothing);
      // 이름과 남은 양만 적으면 저장된다. 간격은 처음에 없음.
      await tester.enterText(find.byType(TextField).first, '알레르기약');
      await typeStock(tester, '0'); // 0도 적은 값이다
      await tester.tap(find.text('저장하기'));
      await tester.pumpAndSettle();
      await done(tester);
      expect((store.data.rescueMeds.single.name, store.data.rescueMeds.single.gap), ('알레르기약', 0));
    });
  });

  group('먹은 시간 고치기', () {
    Future<void> tap(WidgetTester tester, Finder f) async {
      await tester.ensureVisible(f);
      await tester.pumpAndSettle();
      await tester.tap(f);
      await tester.pumpAndSettle();
    }

    Future<void> waitToast(WidgetTester tester) async {
      await tester.pump(const Duration(seconds: 6));
      await tester.pumpAndSettle();
    }

    /// 시계 창에서 숫자로 시간을 적는다.
    Future<void> pickTime(WidgetTester tester, String hour, String minute) async {
      await tester.tap(find.byIcon(Icons.keyboard_outlined));
      await tester.pumpAndSettle();
      final fields = find.descendant(of: find.byType(TimePickerDialog), matching: find.byType(TextField));
      await tester.enterText(fields.first, hour);
      await tester.enterText(fields.last, minute);
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.text('확인'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('확인'));
      await tester.pumpAndSettle();
    }

    for (final (big, width) in [(false, 360.0), (true, 320.0)]) {
      testWidgets('복용한 줄과 안내의 [시간 수정]: 늦은 시간은 막고, 고치고, 되돌린다 (크게 보기 $big, 폭 $width)', (tester) async {
        final store = await start(tester, names: ['비타민D', '마그네슘'], big: big, width: width); // 지금 09:12
        // 복용 전 줄에는 [시간 수정]이 없다.
        expect(find.text('시간 수정'), findsNothing);
        await tap(tester, find.bySemanticsLabel('비타민D 복용'));
        // 줄에 하나, 안내에 하나. 안내에는 [되돌리기]도 같이 있다.
        expect(find.text('시간 수정'), findsNWidgets(2));
        expect(find.text('되돌리기'), findsOneWidget);
        final button = tester.getSize(find.bySemanticsLabel('비타민D 먹은 시간 09:12 수정'));
        expect((button.width >= 48, button.height >= 48), (true, true));

        // 안내의 [시간 수정]으로 창을 연다.
        await tester.tap(find.text('시간 수정').last);
        await tester.pumpAndSettle();
        expect(find.text('먹은 시간'), findsOneWidget);
        expect((find.text('비타민D').evaluate().isNotEmpty, find.text('09:12').evaluate().length), (true, 1));
        await tester.tap(find.bySemanticsLabel('먹은 시간 09:12, 누르면 바꾸기'));
        await tester.pumpAndSettle();
        await pickTime(tester, '10', '30');
        await tester.tap(find.text('저장'));
        await tester.pumpAndSettle();
        expect(find.text('지금보다 늦은 시간은 저장할 수 없어요'), findsOneWidget);
        expect(store.data.doses(today).first.log!.time, '09:12');

        // 시간대(09:00~12:00) 밖이어도 된다.
        await tester.tap(find.bySemanticsLabel('먹은 시간 10:30, 누르면 바꾸기'));
        await tester.pumpAndSettle();
        await pickTime(tester, '08', '05');
        await tester.tap(find.text('저장'));
        await tester.pumpAndSettle();
        expect(find.text('08:05 복용 · 1정'), findsOneWidget);
        expect((store.data.meds.first.stockText, store.data.doses(today).first.slot), ('29정', Slot.morning));
        expect(find.text('오늘 1 / 2번 먹었어요'), findsOneWidget);
        expect(find.text('먹은 시간을 08:05(으)로 고쳤어요'), findsOneWidget);
        await tester.tap(find.text('되돌리기'));
        await tester.pumpAndSettle();
        expect(find.text('09:12 복용 · 1정'), findsOneWidget);

        // 줄의 [시간 수정]으로도 열리고, 그만두면 그대로다. 지우기 확인 창에는 고친 시간이 보인다.
        await tap(tester, find.bySemanticsLabel('비타민D 먹은 시간 09:12 수정'));
        await tester.tap(find.bySemanticsLabel('먹은 시간 09:12, 누르면 바꾸기'));
        await tester.pumpAndSettle();
        await pickTime(tester, '07', '00');
        await tester.tap(find.text('그만두기'));
        await tester.pumpAndSettle();
        expect(store.data.doses(today).first.log!.time, '09:12');
        await tap(tester, find.bySemanticsLabel('비타민D 먹은 시간 09:12 수정'));
        await tester.tap(find.bySemanticsLabel('먹은 시간 09:12, 누르면 바꾸기'));
        await tester.pumpAndSettle();
        await pickTime(tester, '07', '00');
        await tester.tap(find.text('저장'));
        await tester.pumpAndSettle();
        await waitToast(tester);
        await tap(tester, find.bySemanticsLabel('비타민D 먹었어요, 누르면 기록 지우기'));
        expect(find.text('오늘 07:00에 먹은 기록이 사라져요.'), findsOneWidget);
        await tester.tap(find.text('그대로 두기'));
        await tester.pumpAndSettle();

        // 건너뛴 줄에는 [시간 수정]이 없다.
        await tap(tester, find.bySemanticsLabel('마그네슘 건너뛰기'));
        expect(find.text('시간 수정'), findsOneWidget);
      });
    }

    testWidgets('지난 날을 체크하면 먼저 시간을 묻는다. 처음 값은 그 시간대의 시작', (tester) async {
      final store = await start(tester, names: []);
      await store.saveMed(
        null,
        name: '비타민D',
        dose: 10,
        unit: '정',
        meal: '식후',
        stock: 300,
        slots: [Slot.evening],
        start: '2026-12-15',
      );
      await tester.pumpAndSettle();
      await tap(tester, find.text('기록'));
      await tap(tester, find.text('21'));
      await tap(tester, find.bySemanticsLabel('비타민D 복용'));
      expect(find.text('먹은 시간'), findsOneWidget);
      expect(find.text('18:00'), findsOneWidget);
      expect(find.text('12월 21일 월요일'), findsOneWidget);
      // 그만두면 기록하지 않는다.
      await tester.tap(find.text('그만두기'));
      await tester.pumpAndSettle();
      expect(store.data.doses('2026-12-21').single.pending, isTrue);

      await tap(tester, find.bySemanticsLabel('비타민D 복용'));
      await tester.tap(find.bySemanticsLabel('먹은 시간 18:00, 누르면 바꾸기'));
      await tester.pumpAndSettle();
      await pickTime(tester, '21', '40'); // 지난 날은 지금(09:12)보다 늦은 시각도 된다
      await tester.tap(find.text('저장'));
      await tester.pumpAndSettle();
      expect(store.data.doses('2026-12-21').single.log!.time, '21:40');
      expect(find.text('저녁 · 21:40 복용 · 1정'), findsOneWidget);
    });

    testWidgets('비상약: 줄의 [시간 수정]과, 시트에서 먹은 시간을 바꾸면 간격도 다시 본다', (tester) async {
      var now = at(today, '12:00');
      final store = await start(tester, names: ['비타민D'], clock: () => now);
      await store.saveRescueMed(null, name: '두통약', dose: 10, unit: '정', stock: 80, gap: 4);
      await store.takeRescue(store.data.rescueMeds.single, null, at: at(today, '07:00'));
      await tester.pumpAndSettle();

      await tap(tester, find.bySemanticsLabel('비상약 먹은 것 기록하기'));
      expect(find.text('먹은 시간: 지금'), findsOneWidget);
      expect(find.textContaining('정한 간격은'), findsNothing); // 5시간 지남
      await tap(tester, find.text('바꾸기'));
      await pickTime(tester, '13', '00');
      expect(find.text('지금보다 늦은 시간은 저장할 수 없어요'), findsOneWidget);
      await waitToast(tester);
      await tap(tester, find.text('바꾸기'));
      await pickTime(tester, '08', '30');
      expect(find.text('먹은 시간: 오늘 08:30'), findsOneWidget);
      expect(find.text('그 전에 먹은 때(07:00)와 1시간 30분 차이예요. 정한 간격은 4시간이에요'), findsOneWidget);
      await tap(tester, find.text('08:30에 먹었어요'));
      expect(store.data.rescues.map((r) => r.time), ['07:00', '08:30']);
      await waitToast(tester);

      // 줄의 [시간 수정]은 [취소] 왼쪽에 있다.
      final edit = find.bySemanticsLabel('두통약 먹은 시간 08:30 수정'), cancel = find.bySemanticsLabel('두통약 08:30 기록 취소');
      expect(tester.getCenter(edit).dx, lessThan(tester.getCenter(cancel).dx));
      await tap(tester, edit);
      await tester.tap(find.bySemanticsLabel('먹은 시간 08:30, 누르면 바꾸기'));
      await tester.pumpAndSettle();
      await pickTime(tester, '11', '15');
      await tester.tap(find.text('저장'));
      await tester.pumpAndSettle();
      expect(
        (store.data.rescues.last.time, store.data.rescues.last.day, store.data.rescueMeds.single.stockText),
        ('11:15', today, '6정'),
      );
    });
  });

  group('먹기 시작하는 날과 지난 날 채우기', () {
    Future<void> tap(WidgetTester tester, Finder f) async {
      await tester.ensureVisible(f);
      await tester.pumpAndSettle();
      await tester.tap(f);
      await tester.pumpAndSettle();
    }

    /// 달력 창에서 이번 달의 [day]일을 고른다.
    Future<void> pickDay(WidgetTester tester, String day) async {
      await tester.tap(find.descendant(of: find.byType(DatePickerDialog), matching: find.text(day)));
      await tester.pumpAndSettle();
      await tester.tap(find.text('확인'));
      await tester.pumpAndSettle();
    }

    for (final (big, width) in [(false, 360.0), (true, 320.0)]) {
      testWidgets('새 약을 지난 날부터: 채울지 묻고, 창 밖을 누르면 저장하지 않는다 (크게 보기 $big, 폭 $width)', (tester) async {
        final store = await start(tester, names: [], big: big, width: width); // 오늘은 12월 22일 화요일
        await tap(tester, find.text('+ 첫 약 담기'));
        await tester.enterText(find.byType(TextField).first, '혈압약');
        await tap(tester, find.text('아침'));
        await typeStock(tester);
        await unfold(tester);
        await tap(tester, find.bySemanticsLabel('먹기 시작하는 날, 오늘 (12월 22일), 누르면 바꾸기'));
        await pickDay(tester, '15');
        expect(find.text('12월 15일 화요일'), findsOneWidget);

        await tester.tap(find.text('저장하기'));
        await tester.pumpAndSettle();
        expect(find.text('12월 15일부터 어제까지 드셨나요?'), findsOneWidget);
        expect(find.text('지난 날 7번을 먹은 걸로 채울 수 있어요.\n지금 남은 양은 줄지 않아요.'), findsOneWidget);
        // 뒤로 가기: 저장하지 않고 적던 화면으로.
        await tester.binding.handlePopRoute();
        await tester.pumpAndSettle();
        expect((store.data.meds.length, find.text('저장하기').evaluate().length), (0, 1));

        await tester.tap(find.text('저장하기'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('모두 먹었어요'));
        await tester.pumpAndSettle();
        await done(tester);
        expect((store.data.meds.single.stockText, store.data.logs.length, store.data.streak(today)), ('30정', 7, 7));
        expect(find.text('지난 날을 먹은 걸로 채웠어요'), findsOneWidget);
        // 되돌리기는 채운 기록만 지우고 약은 남긴다.
        await tester.tap(find.text('되돌리기'));
        await tester.pumpAndSettle();
        expect((store.data.meds.length, store.data.logs.length), (1, 0));
      });
    }

    testWidgets('하루뿐이면 "어제 드셨나요?", [직접 체크할게요]는 비워 둔다', (tester) async {
      final store = await start(tester, names: []);
      await tap(tester, find.text('+ 첫 약 담기'));
      await tester.enterText(find.byType(TextField).first, '혈압약');
      await tap(tester, find.text('아침'));
      await typeStock(tester);
      await unfold(tester);
      await tap(tester, find.bySemanticsLabel('먹기 시작하는 날, 오늘 (12월 22일), 누르면 바꾸기'));
      await pickDay(tester, '21');
      await tester.tap(find.text('저장하기'));
      await tester.pumpAndSettle();
      expect(find.text('어제 드셨나요?'), findsOneWidget);
      await tester.tap(find.text('직접 체크할게요'));
      await tester.pumpAndSettle();
      await done(tester);
      expect(store.data.meds.single.startDay, '2026-12-21');
      expect(store.data.logs, isEmpty);
      expect(store.data.mark('2026-12-21', today), DayMark.missed);
    });

    testWidgets('약 수정에서 시작하는 날을 미루고 당긴다', (tester) async {
      final store = await start(tester, names: []);
      await store.saveMed(
        null,
        name: '혈압약',
        dose: 10,
        unit: '정',
        meal: '식후',
        stock: 300,
        slots: [Slot.morning],
        start: '2026-12-18',
      );
      await tester.pumpAndSettle();
      Future<void> openStart(String now) async {
        await tap(tester, find.text('약통'));
        await tap(tester, find.text('혈압약'));
        // 약 수정에서도 접혀 있고, 요약에 실제 값이 보인다.
        expect(find.text('매일 · 12월 18일부터 · 식후'), findsOneWidget);
        await unfold(tester);
        await tap(tester, find.bySemanticsLabel('먹기 시작하는 날, $now, 누르면 바꾸기'));
      }

      // 미루기: 묻지 않고 저장한다. 남은 양은 그대로.
      await openStart('12월 18일 금요일');
      await pickDay(tester, '20');
      await tester.tap(find.text('저장하기'));
      await tester.pumpAndSettle();
      expect((store.data.meds.single.startDay, store.data.meds.single.stock), ('2026-12-20', 300));
      expect(store.data.doses('2026-12-19'), isEmpty);
      await tester.pump(const Duration(seconds: 6));
      await tester.pumpAndSettle();

      // 당기기: 새로 생기는 날(16~19일)만 묻는다.
      await tap(tester, find.text('혈압약'));
      await unfold(tester);
      await tap(tester, find.bySemanticsLabel('먹기 시작하는 날, 12월 20일 일요일, 누르면 바꾸기'));
      await pickDay(tester, '16');
      await tester.tap(find.text('저장하기'));
      await tester.pumpAndSettle();
      expect(find.text('12월 16일부터 12월 19일까지 드셨나요?'), findsOneWidget);
      await tester.tap(find.text('모두 먹었어요'));
      await tester.pumpAndSettle();
      expect(store.data.logs.keys.toList()..sort(), ['2026-12-16', '2026-12-17', '2026-12-18', '2026-12-19']);
      expect(store.data.doses('2026-12-20').single.pending, isTrue);
      expect(store.data.meds.single.stock, 300);
    });
  });

  group('아직 오지 않은 날에 먹을 약', () {
    Future<void> tap(WidgetTester tester, Finder f) async {
      await tester.ensureVisible(f);
      await tester.pumpAndSettle();
      await tester.tap(f);
      await tester.pumpAndSettle();
    }

    Future<void> see(WidgetTester tester, String text) async {
      await tester.scrollUntilVisible(find.text(text), 150, scrollable: find.byType(Scrollable).first);
      await tester.pumpAndSettle();
    }

    void noButtons() {
      for (final b in ['복용', '건너뛰기', '먹었어요', '시간 수정', '취소']) {
        expect(find.text(b), findsNothing);
      }
    }

    for (final (big, width) in [(false, 360.0), (true, 320.0)]) {
      testWidgets('기록 달력의 앞날: 먹는 요일과 시작하는 날을 따라 보여 주고 버튼은 없다 (크게 보기 $big, 폭 $width)', (tester) async {
        var now = at(today, '09:12'); // 12월 22일 화요일
        final store = await start(tester, names: [], big: big, width: width, clock: () => now);
        Future<void> add(String name, List<Slot> slots, {List<int> days = everyDay, String? start}) => store.saveMed(
          null,
          name: name,
          dose: 10,
          unit: '정',
          meal: '식후',
          stock: 300,
          slots: slots,
          days: days,
          start: start,
        );
        await add('혈압약', [Slot.evening, Slot.morning]);
        await add('월수금약', [Slot.lunch], days: mwf);
        await add('새해약', [Slot.anytime], start: '2027-01-01');
        await store.saveRescueMed(null, name: '두통약', dose: 10, unit: '정', stock: 80, gap: 0);
        await tester.pumpAndSettle();
        final logsBefore = store.data.logs.length;

        await tap(tester, find.text('기록'));
        // 토요일: 매일 먹는 약만, 아침이 저녁보다 먼저. 비상약은 나오지 않는다.
        await tap(tester, find.text('26'));
        await see(tester, '2026년 12월 26일 토요일에 먹을 약');
        expect(find.text('예정'), findsOneWidget);
        await see(tester, '저녁 18:00~21:00 · 1정');
        expect(find.text('아침 09:00~12:00 · 1정'), findsOneWidget);
        expect(
          tester.getTopLeft(find.text('아침 09:00~12:00 · 1정')).dy,
          lessThan(tester.getTopLeft(find.text('저녁 18:00~21:00 · 1정')).dy),
        );
        expect((find.text('월수금약').evaluate().length, find.text('두통약').evaluate().length), (0, 0));
        noButtons();

        // 연말: 12월 31일은 목요일이라 월수금약이 없다.
        await tap(tester, find.text('31'));
        await see(tester, '2026년 12월 31일 목요일에 먹을 약');
        expect(find.text('월수금약'), findsNothing);

        // 다음 달(새해 1월 1일 금요일): 월수금약과, 그날 시작하는 약까지.
        await tap(tester, find.bySemanticsLabel('다음 달'));
        expect(find.text('2027년 1월'), findsOneWidget);
        await tap(tester, find.text('1').first);
        await see(tester, '2027년 1월 1일 금요일에 먹을 약');
        await see(tester, '편할 때 시간 자유 · 1정');
        expect(find.text('점심 12:00~15:00 · 1정'), findsOneWidget);
        noButtons();

        // 약을 지우거나 요일을 고치면 바로 바뀐다.
        await store.stopMed(store.data.meds.firstWhere((m) => m.name == '새해약'));
        final m = store.data.meds.firstWhere((m) => m.name == '월수금약');
        await store.saveMed(
          m,
          name: m.name,
          dose: 10,
          unit: '정',
          meal: '식후',
          stock: 300,
          slots: m.slots,
          days: [DateTime.monday],
        );
        await tester.pumpAndSettle();
        expect((find.text('새해약').evaluate().length, find.text('월수금약').evaluate().length), (0, 0));

        // 앞날을 미리 저장해 두지 않고, 놓침이나 도토리로 세지도 않는다.
        expect(store.data.logs.length, logsBefore);
        expect(store.data.mark('2026-12-26', store.today), DayMark.none);
        expect(store.data.month(2026, 12, store.today).total, 2); // 오늘(화)의 혈압약 2번뿐
      });
    }

    testWidgets('먹을 약이 없는 앞날, 그리고 자정이 지나 그날이 오늘이 되면 체크할 수 있다', (tester) async {
      var now = at(today, '09:12');
      final store = await start(tester, names: [], clock: () => now);
      await store.saveMed(
        null,
        name: '월수금약',
        dose: 10,
        unit: '정',
        meal: '식후',
        stock: 300,
        slots: [Slot.morning],
        days: mwf,
      );
      await tester.pumpAndSettle();
      await tap(tester, find.text('기록'));
      await tap(tester, find.text('24')); // 목요일
      await see(tester, '이날은 드실 약이 없어요');
      expect(find.text('2026년 12월 24일 목요일에 먹을 약'), findsOneWidget);

      await tap(tester, find.text('23')); // 수요일
      await see(tester, '아침 09:00~12:00 · 1정');
      noButtons();
      // 날이 바뀌어 23일이 오늘이 되면 예정이 아니라 체크하는 줄이 된다.
      now = at('2026-12-23', '00:05');
      await store.refresh();
      await tester.pumpAndSettle();
      expect(find.text('예정'), findsNothing);
      await see(tester, '복용');
      expect(find.text('2026년 12월 23일 수요일'), findsOneWidget);
    });

    testWidgets('오늘 화면의 주간 날짜에서도 앞날은 보기만 한다', (tester) async {
      final store = await start(tester, names: ['비타민D']);
      await tap(tester, find.text('23'));
      expect(find.text('먹을 약 · 예정'), findsOneWidget);
      expect(find.text('이날 먹을 약은 1번이에요'), findsOneWidget);
      expect(find.text('비타민D'), findsOneWidget);
      noButtons();
      expect(store.data.logs, isEmpty);
      // 오늘로 돌아오면 그대로 체크할 수 있다.
      await tap(tester, find.text('22'));
      expect(find.text('복용'), findsOneWidget);
    });
  });

  group('기록 탭을 누르면 오늘 기록이 바로 보인다', () {
    Future<void> tap(WidgetTester tester, Finder f) async {
      await tester.ensureVisible(f);
      await tester.pumpAndSettle();
      await tester.tap(f);
      await tester.pumpAndSettle();
    }

    Finder nav(String label) => find.descendant(of: find.byType(Scaffold).first, matching: find.text(label)).last;
    bool selected(WidgetTester tester, String label) =>
        tester.getSemantics(find.bySemanticsLabel(RegExp('^$label')).first).flagsCollection.isSelected.toBoolOrNull() ??
        false;

    testWidgets('탭을 누르면 이번 달과 오늘이 골라져 있고, 다시 눌러도 오늘로 돌아온다', (tester) async {
      var now = at(today, '09:12');
      final store = await start(tester, names: [], clock: () => now);
      await store.saveMed(
        null,
        name: '비타민D',
        dose: 10,
        unit: '정',
        meal: '식후',
        stock: 300,
        slots: [Slot.morning],
        start: '2026-12-15',
      );
      await tester.pumpAndSettle();
      await tap(tester, nav('기록'));
      expect(find.text('2026년 12월'), findsOneWidget);
      expect(selected(tester, '12월 22일'), isTrue);
      await tester.scrollUntilVisible(find.text('2026년 12월 22일 화요일'), 150, scrollable: find.byType(Scrollable).first);
      expect(find.text('0 / 1 복용'), findsOneWidget);

      // 다른 날을 보다가 시간 창을 닫아도 그 날짜 그대로.
      await tap(tester, find.text('21'));
      await tap(tester, find.bySemanticsLabel('비타민D 복용'));
      await tester.tap(find.text('그만두기'));
      await tester.pumpAndSettle();
      expect((selected(tester, '12월 21일'), selected(tester, '12월 22일')), (true, false));
      // 앱을 잠깐 나갔다 와도 그대로.
      for (final state in [
        AppLifecycleState.inactive,
        AppLifecycleState.hidden,
        AppLifecycleState.paused,
        AppLifecycleState.hidden,
        AppLifecycleState.inactive,
        AppLifecycleState.resumed,
      ]) {
        tester.binding.handleAppLifecycleStateChanged(state);
      }
      await tester.pumpAndSettle();
      expect(selected(tester, '12월 21일'), isTrue);

      // 달을 넘기면 지금처럼 아무 날도 골라져 있지 않다.
      await tap(tester, find.bySemanticsLabel('지난달'));
      expect(find.text('2026년 11월'), findsOneWidget);
      expect(find.text('0 / 1 복용'), findsNothing); // 그날 기록이 안 보인다

      // 기록 탭을 다시 누르면 이번 달, 오늘.
      await tap(tester, nav('기록'));
      expect(find.text('2026년 12월'), findsOneWidget);
      expect(selected(tester, '12월 22일'), isTrue);

      // 오늘을 고른 채 자정이 지나면 새 오늘로. 직접 고른 다른 날은 그대로.
      now = at('2026-12-23', '00:05');
      await store.refresh();
      await tester.pumpAndSettle();
      expect((selected(tester, '12월 23일'), selected(tester, '12월 22일')), (true, false));
      await tap(tester, find.text('20'));
      now = at('2026-12-24', '00:05');
      await store.refresh();
      await tester.pumpAndSettle();
      expect(selected(tester, '12월 20일'), isTrue);

      // 다른 탭에 갔다 와도 오늘.
      await tap(tester, nav('설정'));
      await tap(tester, nav('기록'));
      expect(selected(tester, '12월 24일'), isTrue);
    });

    testWidgets('오늘 먹을 약이 없거나 담은 약이 없을 때의 글', (tester) async {
      final store = await start(tester, names: []);
      await store.saveRescueMed(null, name: '두통약', dose: 10, unit: '정', stock: 80, gap: 0);
      await tester.pumpAndSettle();
      await tap(tester, nav('기록'));
      await tester.scrollUntilVisible(find.text('아직 담은 약이 없어요'), 150, scrollable: find.byType(Scrollable).first);
      // 화요일인 오늘은 쉬는 날인 약만 있을 때.
      await store.saveMed(
        null,
        name: '월수금약',
        dose: 10,
        unit: '정',
        meal: '식후',
        stock: 300,
        slots: [Slot.morning],
        days: mwf,
      );
      await tester.pumpAndSettle();
      expect(find.text('오늘은 드실 약이 없어요'), findsOneWidget);
      expect(find.text('2026년 12월 22일 화요일'), findsOneWidget);
    });
  });

  for (final big in [false, true]) {
    testWidgets('내 약통: 묶음마다 추가 버튼이 있고 그 종류가 골라진 채 열린다 (크게 보기 $big)', (tester) async {
      final store = await start(tester, names: [], big: big, width: big ? 320 : 360);
      // 한쪽만 있어도(여기서는 비상약만) 두 묶음의 제목과 버튼이 모두 보인다.
      await store.saveRescueMed(null, name: '두통약', dose: 10, unit: '정', stock: 80, gap: 0);
      await tester.pumpAndSettle();
      await tester.tap(find.text('약통'));
      await tester.pumpAndSettle();
      expect(find.text('평소 먹는 약', findRichText: true), findsOneWidget);
      expect(find.text('비상약  필요할 때만', findRichText: true), findsOneWidget);
      final daily = find.text('+ 평소 먹는 약 추가'), rescue = find.text('+ 비상약 추가');
      // 버튼은 자기 묶음 바로 아래에 있고, 누르는 영역은 48 이상이다.
      expect(tester.getCenter(daily).dy, lessThan(tester.getCenter(find.text('두통약')).dy));
      expect(tester.getCenter(rescue).dy, greaterThan(tester.getCenter(find.text('두통약')).dy));
      for (final b in [daily, rescue]) {
        expect(tester.getSize(find.ancestor(of: b, matching: find.byType(Tap))).height, greaterThanOrEqualTo(48));
      }

      await tester.ensureVisible(rescue);
      await tester.pumpAndSettle();
      await tester.tap(rescue);
      await tester.pumpAndSettle();
      expect(find.textContaining('다시 먹기까지 간격', findRichText: true), findsOneWidget);
      // 화면 안에서 종류를 바꿀 수도 있다.
      await tester.tap(find.text('평소 먹는 약'));
      await tester.pumpAndSettle();
      expect(find.text('먹는 때'), findsOneWidget);
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      await tester.tap(find.text('나가기')); // 종류를 바꿨으니 나가기 전에 묻는다
      await tester.pumpAndSettle();

      await tester.ensureVisible(daily);
      await tester.pumpAndSettle();
      await tester.tap(daily);
      await tester.pumpAndSettle();
      expect(
        (find.text('먹는 때').evaluate().length, find.textContaining('다시 먹기까지 간격', findRichText: true).evaluate().length),
        (1, 0),
      );
    });
  }

  testWidgets('기록의 그날 줄에는 먹는 때가 보여서 하루 두 번 먹는 약의 두 줄을 구분할 수 있다', (tester) async {
    final store = await start(tester, names: []);
    await store.saveMed(
      null,
      name: '혈압약',
      dose: 10,
      unit: '정',
      meal: '식후',
      stock: 300,
      slots: [Slot.morning, Slot.evening],
      start: '2026-12-15',
    );
    await tester.pumpAndSettle();
    Future<void> tap(Finder f) async {
      await tester.ensureVisible(f);
      await tester.pumpAndSettle();
      await tester.tap(f);
      await tester.pumpAndSettle();
    }

    await tap(find.text('기록'));
    await tap(find.text('21')); // 지난 날: 둘 다 안 먹음(놓침)
    await tester.scrollUntilVisible(find.text('저녁 · 1정 · 식후'), 150, scrollable: find.byType(Scrollable).first);
    expect(find.text('아침 · 1정 · 식후'), findsOneWidget);
    expect(find.textContaining('하루 2번'), findsNothing);

    // 저녁 줄을 먹음으로, 아침 줄을 건너뜀으로.
    final evening = tester.getCenter(find.text('저녁 · 1정 · 식후')).dy;
    final buttons = find.bySemanticsLabel('혈압약 복용');
    await tap(tester.getCenter(buttons.first).dy > evening - 60 ? buttons.first : buttons.last);
    await tester.tap(find.text('저장'));
    await tester.pumpAndSettle();
    expect(store.data.doses('2026-12-21').map((d) => (d.slot, d.taken)), [(Slot.morning, false), (Slot.evening, true)]);
    expect(find.text('저녁 · 18:00 복용 · 1정'), findsOneWidget);
    await tester.pump(const Duration(seconds: 6));
    await tester.pumpAndSettle();
    await tap(find.bySemanticsLabel('혈압약 건너뛰기'));
    expect(find.text('아침 · 1정 · 식후 · 건너뜀'), findsOneWidget);

    // 오늘 화면은 시간대 제목 아래에 있으니 전처럼 하루 몇 번인지 보여 준다.
    await tester.pump(const Duration(seconds: 6));
    await tester.pumpAndSettle();
    await tap(find.text('오늘'));
    expect(find.text('하루 2번 · 1정 · 식후'), findsNWidgets(2));
  });

  group('앱 잠금', () {
    Future<void> tap(WidgetTester tester, Finder f) async {
      await tester.ensureVisible(f);
      await tester.pumpAndSettle();
      await tester.tap(f);
      await tester.pumpAndSettle();
    }

    void states(WidgetTester tester, List<AppLifecycleState> list) {
      for (final state in list) {
        tester.binding.handleAppLifecycleStateChanged(state);
      }
    }

    const away = [AppLifecycleState.inactive, AppLifecycleState.hidden, AppLifecycleState.paused];
    const back = [AppLifecycleState.hidden, AppLifecycleState.inactive, AppLifecycleState.resumed];

    /// 앱이 뒤로 갔다가(다른 앱, 홈, 화면 끔) 돌아온다. 얼마나 있다 오는지는 상관없다.
    Future<void> leave(WidgetTester tester) async {
      states(tester, away);
      await tester.pumpAndSettle();
      states(tester, back);
      await tester.pumpAndSettle();
    }

    /// 잠금을 켜 둔 채 앱을 새로 연다.
    Future<Store> reopen(WidgetTester tester, FakeLock lock, {AlarmTarget? launch}) async {
      final repo = await memoryRepo();
      final first = await Store.open(repo, FakeAlarms(), clock: () => at(today, '09:12'), locker: lock);
      await first.finishOnboarding();
      await first.saveMed(null, name: '비타민D', dose: 10, unit: '정', meal: '식후', stock: 300, slots: [Slot.morning]);
      await first.setAppLock(true);
      lock
        ..pass = false
        ..asked = 0;
      final store = await Store.open(repo, FakeAlarms(), clock: () => at(today, '09:12'), locker: lock);
      await tester.pumpWidget(MeditoryApp(store: store, launch: launch));
      await tester.pumpAndSettle();
      return store;
    }

    const locked = '메디토리가 잠겨 있어요';
    Finder appLockSwitch() => find.descendant(
      of: find.ancestor(of: find.text('앱 잠금'), matching: find.byType(MergeSemantics)),
      matching: find.byType(Switch),
    );

    for (final big in [false, true]) {
      testWidgets('설정에서 켜고 끈다: 폰 잠금 확인을 거치고, 취소하면 그대로다 (크게 보기 $big)', (tester) async {
        final lock = FakeLock();
        final store = await start(tester, names: ['비타민D'], big: big, width: big ? 320 : 360, lock: lock);
        expect(lock.private, isFalse);
        await tester.tap(find.text('설정'));
        await tester.pumpAndSettle();
        await tester.scrollUntilVisible(find.text('앱 잠금'), 150, scrollable: find.byType(Scrollable).first);
        await tester.pumpAndSettle();
        bool on() => tester.widget<Switch>(appLockSwitch()).value;
        expect(on(), isFalse); // 처음엔 꺼짐

        // 폰에 화면 잠금이 없으면 켜지지 않고 안내한다.
        lock.hasDeviceLock = false;
        await tap(tester, find.text('앱 잠금'));
        expect(find.text('폰에 화면 잠금이 없어요'), findsOneWidget);
        expect((on(), lock.asked), (false, 0));
        await tester.tap(find.text('알겠어요'));
        await tester.pumpAndSettle();

        // 취소하면 스위치는 원래대로.
        lock
          ..hasDeviceLock = true
          ..pass = false;
        await tap(tester, find.text('앱 잠금'));
        expect((on(), store.data.appLock, lock.asked), (false, false, 1));

        // 확인되면 켜지고, 약 이름 숨기기 설정도 알려 준다(자동으로 켜지는 않는다).
        lock.pass = true;
        await tap(tester, find.text('앱 잠금'));
        expect((on(), store.data.appLock, lock.private, store.data.hideNames), (true, true, true, false));
        expect(find.textContaining('앱 잠금을 켰어요'), findsOneWidget);
        expect(find.text(locked), findsNothing); // 켠 직후에는 잠기지 않는다
        await tester.pump(const Duration(seconds: 6));
        await tester.pumpAndSettle();

        // 끌 때도 확인을 거친다.
        lock.pass = false;
        await tap(tester, find.text('앱 잠금'));
        expect((on(), store.data.appLock), (true, true));
        lock.pass = true;
        await tap(tester, find.text('앱 잠금'));
        expect((on(), store.data.appLock, lock.private), (false, false, false));
        expect(lock.reasons.toSet(), {'앱 잠금을 켜려면 확인해 주세요', '앱 잠금을 끄려면 확인해 주세요'});
      });
    }

    testWidgets('앱을 열면 잠금 화면이 먼저 나오고 약은 보이지 않는다. 취소하면 버튼으로 다시 시도한다', (tester) async {
      final lock = FakeLock();
      await reopen(tester, lock);
      expect(find.text(locked), findsOneWidget);
      expect(lock.asked, 1); // 확인 창이 자동으로 한 번
      for (final hidden in ['비타민D', '오늘 0 / 1번 먹었어요', '복용', '오늘']) {
        expect(find.text(hidden), findsNothing);
      }
      await tester.tap(find.text('잠금 풀기'));
      await tester.pumpAndSettle();
      expect((find.text(locked).evaluate().length, lock.asked), (1, 2));

      lock.pass = true;
      await tester.tap(find.text('잠금 풀기'));
      await tester.pumpAndSettle();
      expect(find.text(locked), findsNothing);
      expect(find.text('비타민D'), findsOneWidget);
    });

    testWidgets('앱을 나갔다 오면 바로 다시 묻는다. 적던 글과 열어 둔 창은 그대로다', (tester) async {
      final lock = FakeLock();
      final store = await start(tester, names: ['비타민D'], lock: lock, appLock: true);
      expect(find.text(locked), findsNothing); // 켠 화면에서는 안 잠김
      await tester.tap(find.text('약통'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('+ 평소 먹는 약 추가'));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField).first, '적던 약 이름');
      await tester.pumpAndSettle();
      final asked = lock.asked;

      // 1초 만에 돌아와도 잠기고, 확인 창이 한 번 뜬다. 뒤로 간 동안에도 이미 잠겨 있다.
      lock.pass = false;
      states(tester, away);
      await tester.pumpAndSettle();
      expect((find.text(locked).evaluate().length, find.text('적던 약 이름').evaluate().length, lock.asked), (1, 0, asked));
      await tester.pump(const Duration(seconds: 1));
      states(tester, back);
      await tester.pumpAndSettle();
      expect((find.text(locked).evaluate().length, lock.asked), (1, asked + 1));
      // 잠긴 동안에는 아래 화면이 비치지 않는다.
      expect((find.text('적던 약 이름').evaluate().length, find.text('약 추가').evaluate().length), (0, 0));

      // 확인을 취소한 뒤에는 저절로 다시 묻지 않고, 버튼을 눌러야 다시 묻는다.
      await tester.pump(const Duration(seconds: 3));
      expect(lock.asked, asked + 1);
      await tester.tap(find.text('잠금 풀기'));
      await tester.pumpAndSettle();
      expect((find.text(locked).evaluate().length, lock.asked), (1, asked + 2));
      lock.pass = true;
      await tester.tap(find.text('잠금 풀기'));
      await tester.pumpAndSettle();
      expect(find.text('적던 약 이름'), findsOneWidget);
      expect(store.data.meds, hasLength(1));

      // 열어 둔 확인 창도 잠긴 동안 안 보이고, 풀면 그대로 있다.
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      await tester.tap(find.text('나가기')); // 적던 게 있어서 묻는다
      await tester.pumpAndSettle();
      await tester.tap(find.text('오늘'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('복용'));
      await tester.pumpAndSettle();
      // 되돌리기 안내가 떠 있을 때 나갔다 와도 안내는 그대로다.
      expect(find.text('되돌리기'), findsOneWidget);
      await leave(tester);
      expect(find.text('되돌리기'), findsOneWidget);
      await tester.pump(const Duration(seconds: 6));
      await tester.pumpAndSettle();
      await tester.tap(find.text('먹었어요'));
      await tester.pumpAndSettle();
      expect(find.text('먹은 기록을 지울까요?'), findsOneWidget);
      lock.pass = false;
      await leave(tester);
      expect((find.text(locked).evaluate().length, find.text('먹은 기록을 지울까요?').evaluate().length), (1, 0));
      lock.pass = true;
      await tester.tap(find.text('잠금 풀기'));
      await tester.pumpAndSettle();
      expect(find.text('먹은 기록을 지울까요?'), findsOneWidget);
      await tester.tap(find.text('그대로 두기'));
      await tester.pumpAndSettle();

      // 비상약 시트를 연 채 나갔다 와도 시트가 그대로 있다.
      await tester.tap(find.bySemanticsLabel('비상약 먹은 것 기록하기'));
      await tester.pumpAndSettle();
      expect(find.text('등록한 비상약이 없어요'), findsOneWidget);
      await leave(tester);
      expect(find.text('등록한 비상약이 없어요'), findsOneWidget);
    });

    testWidgets('알림 센터를 내렸다 올리는 것처럼 잠깐 비활성이면 묻지 않는다. 그동안은 가린다', (tester) async {
      final lock = FakeLock();
      await start(tester, names: ['비타민D'], lock: lock, appLock: true);
      final asked = lock.asked;
      for (var i = 0; i < 2; i++) {
        states(tester, [AppLifecycleState.inactive]);
        await tester.pumpAndSettle();
        // 앱 전환 화면이나 알림 센터 뒤로 내용이 비치지 않는다.
        expect(find.text('비타민D'), findsNothing);
        expect(find.text('잠금 풀기'), findsNothing); // 잠근 것은 아니다
        states(tester, [AppLifecycleState.resumed]);
        await tester.pumpAndSettle();
        expect((find.text(locked).evaluate().length, find.text('비타민D').evaluate().length, lock.asked), (0, 1, asked));
      }
    });

    testWidgets('폰의 확인 창 때문에 앱이 뒤로 간 것처럼 보여도 되풀이해서 묻지 않는다', (tester) async {
      final lock = FakeLock();
      await start(tester, names: ['비타민D'], lock: lock, appLock: true);
      // 폰 비밀번호 창은 따로 뜨는 화면이라, 떠 있는 동안 앱은 뒤로 갔다가 돌아온다.
      lock.whileAsking = () async {
        states(tester, away);
        states(tester, back);
      };
      lock.pass = false;
      final asked = lock.asked;
      await leave(tester);
      await tester.pump(const Duration(seconds: 3));
      expect((find.text(locked).evaluate().length, lock.asked), (1, asked + 1)); // 취소: 한 번만 물었다
      lock.pass = true;
      await tester.tap(find.text('잠금 풀기'));
      await tester.pumpAndSettle();
      await tester.pump(const Duration(seconds: 3));
      expect((find.text(locked).evaluate().length, lock.asked), (0, asked + 2)); // 풀렸고 다시 묻지 않는다
      expect(find.text('비타민D'), findsOneWidget);
    });

    testWidgets('켜자마자 나갔다 와도, 껐다가 다시 켠 뒤에도 똑같이 잠근다', (tester) async {
      final lock = FakeLock();
      final store = await start(tester, names: ['비타민D'], lock: lock);
      lock.whileAsking = () async {
        states(tester, away);
        states(tester, back);
      };
      await tester.tap(find.text('설정'));
      await tester.pumpAndSettle();
      await tester.scrollUntilVisible(find.text('앱 잠금'), 150, scrollable: find.byType(Scrollable).first);
      await tester.pumpAndSettle();
      expect(find.text('앱을 열 때마다 지문, 얼굴, 폰 비밀번호로 확인해요'), findsOneWidget);

      // 켠다: 켜는 확인 창 때문에 잠기거나 한 번 더 묻지 않는다.
      await tap(tester, find.text('앱 잠금'));
      expect((store.data.appLock, lock.asked, find.text(locked).evaluate().length), (true, 1, 0));
      // 켜자마자 나갔다 오면 잠긴다.
      lock.pass = false;
      await leave(tester);
      expect((find.text(locked).evaluate().length, lock.asked), (1, 2));
      lock.pass = true;
      await tester.tap(find.text('잠금 풀기'));
      await tester.pumpAndSettle();
      expect(find.text(locked), findsNothing);
      await tester.pump(const Duration(seconds: 6));
      await tester.pumpAndSettle();

      // 끈다: 나갔다 와도 묻지 않는다.
      await tap(tester, find.text('앱 잠금'));
      expect(store.data.appLock, isFalse);
      final asked = lock.asked;
      await leave(tester);
      expect((find.text(locked).evaluate().length, lock.asked), (0, asked));
      // 다시 켠다: 똑같이 잠근다.
      await tap(tester, find.text('앱 잠금'));
      expect((store.data.appLock, find.text(locked).evaluate().length), (true, 0));
      lock.pass = false;
      await leave(tester);
      expect(find.text(locked), findsOneWidget);
    });

    testWidgets('알림을 눌러 들어와도 풀기 전에는 약 화면이 안 보이고, 푼 뒤에는 그 화면으로 간다', (tester) async {
      final lock = FakeLock();
      await reopen(tester, lock, launch: (day: today, slot: Slot.morning));
      expect(find.text(locked), findsOneWidget);
      expect((find.text('아침 약 드실 시간이에요').evaluate().length, find.text('비타민D').evaluate().length), (0, 0));
      lock.pass = true;
      await tester.tap(find.text('잠금 풀기'));
      await tester.pumpAndSettle();
      expect(find.text('아침 약 드실 시간이에요'), findsOneWidget);
      expect(find.text('모두 먹었어요'), findsOneWidget);
    });

    testWidgets('켠 뒤 폰의 화면 잠금을 없애면 앱 잠금을 끄고 알린다. 기록은 그대로다', (tester) async {
      final lock = FakeLock();
      final store = await start(tester, names: ['비타민D'], lock: lock, appLock: true);
      lock.hasDeviceLock = false;
      await leave(tester);
      expect(find.text(locked), findsNothing);
      expect(find.textContaining('폰에 화면 잠금이 없어서 앱 잠금을 껐어요'), findsOneWidget);
      expect((store.data.appLock, store.data.meds.single.name, lock.private), (false, '비타민D', false));
    });

    testWidgets('첫 온보딩 중에는 잠그지 않고, 처음 상태로 되돌리면 잠금도 꺼진다', (tester) async {
      final lock = FakeLock();
      final store = await start(tester, names: [], onboarded: false, lock: lock);
      expect(find.text(locked), findsNothing);
      expect(find.bySemanticsLabel('4장 중 1장'), findsOneWidget);
      await store.finishOnboarding();
      await store.setAppLock(true);
      await store.reset();
      await tester.pumpAndSettle();
      expect((store.data.appLock, lock.private), (false, false));
      await leave(tester);
      expect(find.text(locked), findsNothing);
    });
  });

  // 시험용 글꼴은 모든 글자가 정사각형이라 실제보다 넓다. 보통 크기는 넓은 폭에서 한 줄인지 본다.
  for (final (big, width) in [(false, 480.0), (true, 360.0), (true, 320.0)]) {
    testWidgets('오늘 머리글: "비상약 복용" 버튼 하나만 있고, 앞날에는 숨긴다 (크게 보기 $big, 폭 $width)', (tester) async {
      final store = await start(tester, names: ['비타민D'], big: big, width: width);
      await tester.pumpAndSettle();
      final rescue = find.bySemanticsLabel('비상약 먹은 것 기록하기');
      // 글자가 있고 누르는 영역은 48 이상이다. 약을 추가하는 버튼은 머리글에 없다.
      final label = find.descendant(of: rescue, matching: find.text('비상약 복용'));
      expect(label, findsOneWidget);
      expect(tester.getSize(rescue).height, greaterThanOrEqualTo(48));
      expect(find.bySemanticsLabel('약 추가'), findsNothing);
      expect(find.byIcon(Icons.add), findsNothing);
      // 버튼 안에서 글자가 세로 한가운데에 있다.
      expect((tester.getCenter(label).dy - tester.getCenter(rescue).dy).abs(), lessThan(0.6));
      expect(find.textContaining('발자국에는', findRichText: true), findsNothing);

      // 날짜는 줄이거나 자르지 않는다. 보통 크기에서는 날짜와 한 줄, 크게 보기나 좁은 폭에서는 아랫줄.
      final dateText = find.text('12월 22일 화요일');
      final date = tester.getRect(dateText), at = tester.getRect(rescue);
      final p = tester.renderObject<RenderParagraph>(find.descendant(of: dateText, matching: find.byType(RichText)));
      expect((p.didExceedMaxLines, p.maxLines), (false, null));
      expect(at.overlaps(date), isFalse);
      expect(at.right, lessThanOrEqualTo(width - 20 + .5));
      if (big) {
        expect(at.top, greaterThanOrEqualTo(date.bottom - 8)); // 아랫줄
      } else {
        expect(at.center.dy, inInclusiveRange(date.top, date.bottom)); // 한 줄
      }

      // 앞날: 보이지도 눌리지도 않고, 자리는 남아 머리글 높이가 그대로다.
      await tester.tap(find.text('26'));
      await tester.pumpAndSettle();
      expect(find.text('12월 26일 토요일'), findsOneWidget);
      expect(rescue.hitTestable(), findsNothing);
      expect(tester.getRect(rescue), at);
      // 가장 긴 날짜(27일 일요일)에서도 같은 자리.
      await tester.tap(find.text('27'));
      await tester.pumpAndSettle();
      expect(tester.getRect(rescue), at);

      // 오늘로 돌아오면 다시 보인다. 비상약이 없으면 바로 등록하는 길을 보여 준다.
      await tester.tap(find.text('22'));
      await tester.pumpAndSettle();
      expect(tester.getRect(rescue), at);
      await tester.tap(rescue);
      await tester.pumpAndSettle();
      expect(find.text('등록한 비상약이 없어요'), findsOneWidget);
      await tester.tap(find.text('+ 비상약 추가하기'));
      await tester.pumpAndSettle();
      expect(find.textContaining('다시 먹기까지 간격', findRichText: true), findsOneWidget);
      await tester.enterText(find.byType(TextField).first, '두통약');
      await typeStock(tester, '8');
      await tester.tap(find.text('저장하기'));
      await tester.pumpAndSettle();
      await done(tester);
      expect(store.data.rescueMeds.single.name, '두통약');
      // 비상약이 있으면 기록하는 시트가 열린다.
      await tester.tap(rescue);
      await tester.pumpAndSettle();
      expect(find.text('지금 먹었어요'), findsOneWidget);
    });
  }

  testWidgets('약이 없으면 첫 약 담기가 있고, 비상약만 있거나 오늘 먹을 약이 없어도 길이 보인다', (tester) async {
    final store = await start(tester, names: []);
    expect(find.text('+ 첫 약 담기'), findsOneWidget);
    // 비상약만 있을 때: 비상약 버튼과, 평소 약을 넣는 곳 안내.
    await store.saveRescueMed(null, name: '두통약', dose: 10, unit: '정', stock: 80, gap: 0);
    await tester.pumpAndSettle();
    expect(find.text('평소 먹는 약과 영양제는 없어요'), findsOneWidget);
    expect(find.bySemanticsLabel('비상약 먹은 것 기록하기').hitTestable(), findsOneWidget);
    expect(find.textContaining('아래 "약통"에서'), findsOneWidget);
    // 평소 약이 있지만 오늘은 먹는 날이 아닐 때: 안내는 없고 탭과 비상약 버튼이 그대로 있다.
    await store.saveMed(
      null,
      name: '골다공증약',
      dose: 10,
      unit: '정',
      meal: '식후',
      stock: 40,
      slots: [Slot.morning],
      days: mwf,
    );
    await tester.pumpAndSettle();
    expect(find.text('오늘은 드실 약이 없어요'), findsOneWidget);
    expect(find.textContaining('아래 "약통"에서'), findsNothing);
    expect(find.bySemanticsLabel('비상약 먹은 것 기록하기').hitTestable(), findsOneWidget);
    expect(find.text('약통'), findsOneWidget);
  });

  group('약 등록 화면', () {
    Future<void> tap(WidgetTester tester, Finder f) async {
      await tester.ensureVisible(f);
      await tester.pumpAndSettle();
      await tester.tap(f);
      await tester.pumpAndSettle();
    }

    Future<void> clearToast(WidgetTester tester) async {
      await tester.pump(const Duration(seconds: 6));
      await tester.pumpAndSettle();
    }

    Future<void> pressSave(WidgetTester tester) async {
      await tester.tap(find.text('저장하기'));
      await tester.pumpAndSettle();
    }

    bool chosen(WidgetTester tester, String label) =>
        tester.getSemantics(find.bySemanticsLabel(RegExp('^$label')).first).flagsCollection.isSelected.toBoolOrNull() ??
        false;

    for (final (big, width) in [(false, 360.0), (true, 320.0)]) {
      testWidgets('꼭 적을 칸에는 별표가 있고, 빠진 칸이 있으면 저장되지 않고 그 칸을 알려 준다 (크게 보기 $big, 폭 $width)', (tester) async {
        final store = await start(tester, names: [], big: big, width: width);
        await tap(tester, find.text('+ 첫 약 담기'));
        expect(find.text('* 표시는 꼭 적어 주세요', findRichText: true), findsOneWidget);
        // 화면 읽기에서는 별표 대신 "필수".
        for (final must in ['약 이름', '한 번에 먹는 양', '먹는 때', '지금 남은 양']) {
          expect(find.bySemanticsLabel('$must, 필수'), findsOneWidget);
        }
        // 남은 양은 빈칸으로 시작한다.
        expect(
          tester
              .widget<TextField>(find.descendant(of: find.byKey(const Key('stock')), matching: find.byType(TextField)))
              .controller!
              .text,
          '',
        );

        // 흐린 저장하기를 누르면 저장하지 않고, 빠진 칸을 하나씩 알려 준다.
        await pressSave(tester);
        expect(find.text('약 이름을 적어 주세요'), findsOneWidget);
        await clearToast(tester);
        await tester.enterText(find.byType(TextField).first, '혈압약');
        await pressSave(tester);
        expect(find.text('먹는 때를 하나 이상 골라 주세요'), findsOneWidget);
        await clearToast(tester);
        await tap(tester, find.text('아침'));
        await pressSave(tester);
        expect(find.text('지금 남은 양을 적어 주세요'), findsOneWidget);
        expect(store.data.meds, isEmpty);
        await clearToast(tester);

        // 요일이 빠졌으면 접힌 곳을 펼치고 알려 준다.
        await typeStock(tester, '0'); // 0도 적은 값이다
        await unfold(tester);
        expect(find.bySemanticsLabel('먹는 요일, 필수'), findsOneWidget);
        await tap(tester, find.byType(Switch)); // 매일을 끈다: 모두 해제
        await unfold(tester); // 다시 접는다
        expect(find.bySemanticsLabel('월요일'), findsNothing);
        expect(find.text('요일을 골라 주세요 · 오늘부터 · 식후'), findsOneWidget);
        await pressSave(tester);
        expect(find.text('먹는 요일을 하나 이상 골라 주세요'), findsOneWidget);
        expect(find.bySemanticsLabel('월요일'), findsOneWidget);
        expect(store.data.meds, isEmpty);
        await clearToast(tester);

        await tap(tester, find.bySemanticsLabel('월요일'));
        await pressSave(tester);
        expect(store.data.meds.single.stock, 0);
        expect(store.data.meds.single.days, [DateTime.monday]);
      });
    }

    testWidgets('비상약의 별표와, 약 수정에서 남은 양을 비우면 저장되지 않는 것', (tester) async {
      final store = await start(tester, names: []);
      await store.saveRescueMed(null, name: '두통약', dose: 10, unit: '정', stock: 80, gap: 0);
      await tester.pumpAndSettle();
      await tap(tester, find.text('약통'));
      await tap(tester, find.text('+ 비상약 추가'));
      for (final must in ['약 이름', '한 번에 먹는 양', '지금 남은 양']) {
        expect(find.bySemanticsLabel('$must, 필수'), findsOneWidget);
      }
      expect(find.bySemanticsLabel('먹는 때, 필수'), findsNothing);
      expect(find.textContaining('(선택)', findRichText: true), findsNWidgets(2)); // 간격과 처방받은 곳
      await tester.enterText(find.byType(TextField).first, '알레르기약');
      await pressSave(tester);
      expect(find.text('지금 남은 양을 적어 주세요'), findsOneWidget);
      expect(store.data.rescueMeds, hasLength(1));
      await clearToast(tester);
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      await tester.tap(find.text('나가기'));
      await tester.pumpAndSettle();

      // 약 수정: 전에 적은 양이 그대로 있고, 비우면 저장되지 않는다.
      await tap(tester, find.text('두통약'));
      final stock = find.descendant(of: find.byKey(const Key('stock')), matching: find.byType(TextField));
      expect(tester.widget<TextField>(stock).controller!.text, '8');
      await tester.enterText(stock, '');
      await pressSave(tester);
      expect(find.text('지금 남은 양을 적어 주세요'), findsOneWidget);
      expect(store.data.rescueMeds.single.stock, 80);
    });

    testWidgets('적은 게 있으면 나가기 전에 묻고, 바뀐 게 없으면 묻지 않는다', (tester) async {
      final store = await start(tester, names: ['비타민D']);
      const ask = '저장하지 않고 나갈까요?';
      await tap(tester, find.text('약통'));

      // 새 약: 아무것도 안 적었으면 그냥 나간다.
      await tap(tester, find.text('+ 평소 먹는 약 추가'));
      await tap(tester, find.bySemanticsLabel('뒤로'));
      expect((find.text(ask).evaluate().length, find.text('저장하기').evaluate().length), (0, 0));

      // 적었으면 묻는다: 화면의 뒤로 버튼도, 폰의 뒤로 가기도.
      await tap(tester, find.text('+ 평소 먹는 약 추가'));
      await tester.enterText(find.byType(TextField).first, '혈압약');
      await tester.pump();
      await tap(tester, find.bySemanticsLabel('뒤로'));
      expect(find.text(ask), findsOneWidget);
      await tester.tap(find.text('계속 적기'));
      await tester.pumpAndSettle();
      expect(find.text('혈압약'), findsOneWidget); // 적던 것은 그대로
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(find.text(ask), findsOneWidget);
      await tester.tap(find.text('나가기'));
      await tester.pumpAndSettle();
      expect((find.text('저장하기').evaluate().length, store.data.meds.length), (0, 1));

      // 고쳤다가 원래 값으로 되돌렸으면 바뀐 게 없는 것이다.
      await tap(tester, find.text('+ 평소 먹는 약 추가'));
      await tester.enterText(find.byType(TextField).first, '혈압약');
      await tap(tester, find.text('저녁'));
      await tap(tester, find.text('저녁'));
      await tester.enterText(find.byType(TextField).first, '');
      await tester.pump();
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect((find.text(ask).evaluate().length, find.text('저장하기').evaluate().length), (0, 0));

      // 약 수정도 같다.
      await tap(tester, find.text('비타민D'));
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(find.text('저장하기'), findsNothing);
      await tap(tester, find.text('비타민D'));
      await tap(tester, find.text('저녁'));
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(find.text(ask), findsOneWidget);
      await tester.tap(find.text('나가기'));
      await tester.pumpAndSettle();
      expect(store.data.meds.single.slots, [Slot.morning]);
    });

    testWidgets('먹는 요일, 시작하는 날, 식사는 한 줄 요약으로 접혀 있고 누르면 펼쳐진다', (tester) async {
      final store = await start(tester, names: [], big: true, width: 320);
      await store.saveMed(
        null,
        name: '골다공증약',
        dose: 10,
        unit: '정',
        meal: '식전',
        stock: 40,
        slots: [Slot.morning],
        days: mwf,
        start: '2026-12-20',
      );
      await tester.pumpAndSettle();
      await tap(tester, find.text('약통'));
      await tap(tester, find.text('+ 평소 먹는 약 추가'));
      // 새 약: 기본값 요약. 요일 버튼과 매일 스위치는 접힌 안에 그대로 있다.
      expect(find.text('매일 · 오늘부터 · 식후'), findsOneWidget);
      expect((find.bySemanticsLabel('월요일').evaluate().length, find.byType(Switch).evaluate().length), (0, 0));
      // 먼저 보이는 것은 이름, 양, 먹는 때, 남은 양.
      for (final shown in ['약 이름', '한 번에 먹는 양', '먹는 때', '지금 남은 양']) {
        expect(find.text(shown), findsOneWidget);
      }
      await unfold(tester);
      expect((find.bySemanticsLabel('월요일').evaluate().length, find.byType(Switch).evaluate().length), (1, 1));
      expect((find.text('먹기 시작하는 날').evaluate().length, find.text('식사').evaluate().length), (1, 1));
      // 고르면 요약도 바뀐다.
      await tap(tester, find.text('상관없음'));
      await tap(tester, find.bySemanticsLabel('일요일'));
      expect(find.text('월·화·수·목·금·토 · 오늘부터 · 상관없음'), findsOneWidget);
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      await tester.tap(find.text('나가기'));
      await tester.pumpAndSettle();

      // 약 수정: 접혀 있고 요약은 실제 값. 길면 줄을 바꾸고 자르지 않는다.
      await tap(tester, find.text('골다공증약'));
      final summary = find.text('월·수·금 · 12월 20일부터 · 식전');
      expect(summary, findsOneWidget);
      final p = tester.renderObject<RenderParagraph>(find.descendant(of: summary, matching: find.byType(RichText)));
      expect((p.didExceedMaxLines, p.maxLines), (false, null));
      expect(find.bySemanticsLabel('월요일'), findsNothing);
    });

    for (final rescue in [false, true]) {
      testWidgets('새 약을 저장한 뒤 하나 더 추가: 종류와 먹는 때는 그대로, 나머지는 비운다 (비상약 $rescue)', (tester) async {
        final store = await start(tester, names: [], exact: false);
        final alarms = store.alarms as FakeAlarms;
        await tap(tester, find.text('+ 첫 약 담기'));
        if (rescue) await tap(tester, find.text('비상약'));
        await tester.enterText(find.byType(TextField).first, '첫째 약');
        await tap(tester, find.bySemanticsLabel('늘리기'));
        if (!rescue) {
          await tap(tester, find.text('아침'));
          await tap(tester, find.text('저녁'));
          await unfold(tester);
          await tap(tester, find.text('식전'));
          await tap(tester, find.bySemanticsLabel('일요일'));
        }
        await typeStock(tester, '12');
        await pressSave(tester);
        // 약은 바로 저장됐고, 이어서 담을지 고른다. 제시간 안내는 아직 나오지 않는다.
        expect(store.data.meds.single.name, '첫째 약');
        expect(find.text(rescue ? '첫째 약\n약통의 비상약에 넣었어요' : '첫째 약\n저장했어요'), findsOneWidget);
        expect(find.text('나중에 할게요'), findsNothing);
        await tester.tap(find.text('하나 더 추가'));
        await tester.pumpAndSettle();

        // 같은 화면에서 다음 약: 이름과 남은 양은 비고, 양과 요일·식사는 기본값으로.
        expect(find.text('약 추가'), findsOneWidget);
        expect(find.text('첫째 약'), findsNothing);
        expect(
          tester
              .widget<TextField>(find.descendant(of: find.byKey(const Key('stock')), matching: find.byType(TextField)))
              .controller!
              .text,
          '',
        );
        expect(find.text('한 번에 1정'), findsOneWidget);
        if (rescue) {
          expect(find.textContaining('다시 먹기까지 간격', findRichText: true), findsOneWidget); // 종류 유지
        } else {
          expect((chosen(tester, '아침'), chosen(tester, '저녁'), chosen(tester, '점심')), (true, true, false));
          expect(find.text('매일 · 오늘부터 · 식후'), findsOneWidget);
        }
        // 아무것도 안 적었으니 묻지 않고 나갈 수 있다(첫째 약은 이미 저장됨).
        await tester.enterText(find.byType(TextField).first, '둘째 약');
        await typeStock(tester, '5');
        await pressSave(tester);
        expect(find.text(rescue ? '둘째 약\n약통의 비상약에 넣었어요' : '둘째 약\n저장했어요'), findsOneWidget);
        await done(tester);
        expect(store.data.meds.map((m) => (m.name, m.rescue, m.stock)), [('첫째 약', rescue, 120), ('둘째 약', rescue, 50)]);
        if (!rescue) {
          expect(store.data.meds.map((m) => (m.slots.length, m.days.length, m.meal)), [(2, 6, '식전'), (2, 7, '식후')]);
          // 제시간 안내는 다 담은 뒤에 한 번만.
          expect(find.text('약 시간에 딱 맞춰\n알려 드릴까요?'), findsOneWidget);
          await tester.tap(find.text('나중에 할게요'));
          await tester.pumpAndSettle();
          expect(alarms.exactAsked, 0);
        } else {
          expect(find.text('나중에 할게요'), findsNothing);
        }
        expect(find.text('저장하기'), findsNothing);
      });
    }

    testWidgets('하나 더 추가를 고르고 그냥 나와도 제시간 안내는 나온다. 약 수정에는 고르는 창이 없다', (tester) async {
      final store = await start(tester, names: [], exact: false);
      await tap(tester, find.text('+ 첫 약 담기'));
      await tester.enterText(find.byType(TextField).first, '혈압약');
      await tap(tester, find.text('아침'));
      await typeStock(tester);
      await pressSave(tester);
      await tester.tap(find.text('하나 더 추가'));
      await tester.pumpAndSettle();
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(find.text('저장하지 않고 나갈까요?'), findsNothing);
      expect(find.text('약 시간에 딱 맞춰\n알려 드릴까요?'), findsOneWidget);
      await tester.tap(find.text('나중에 할게요'));
      await tester.pumpAndSettle();
      await clearToast(tester);

      await tap(tester, find.text('약통'));
      await tap(tester, find.text('혈압약'));
      await tap(tester, find.text('저녁'));
      await pressSave(tester);
      expect(find.textContaining('저장했어요'), findsNothing);
      expect(find.text('수정했어요'), findsOneWidget);
      expect(store.data.meds.single.slots, [Slot.morning, Slot.evening]);
    });
  });

  for (final (big, width) in [(false, 360.0), (true, 320.0)]) {
    testWidgets('언제까지 먹을 수 있는지: 내 약 카드와 약 수정 화면이 같은 말을 한다 (크게 보기 $big, 폭 $width)', (tester) async {
      final store = await start(tester, names: [], big: big, width: width);
      await store.saveMed(
        null,
        name: '혈압약',
        dose: 10,
        unit: '정',
        meal: '식후',
        stock: 40,
        slots: [Slot.morning, Slot.evening],
      );
      await tester.pumpAndSettle();
      Future<void> tap(Finder f) async {
        await tester.ensureVisible(f);
        await tester.pumpAndSettle();
        await tester.tap(f);
        await tester.pumpAndSettle();
      }

      // 문구가 길어도 자르지 않고 줄을 바꾼다.
      void whole(String text) {
        final p = tester.renderObject<RenderParagraph>(
          find.descendant(of: find.text(text), matching: find.byType(RichText)),
        );
        expect((p.didExceedMaxLines, p.maxLines), (false, null));
      }

      // 오늘 아침을 먹었다: 남은 3정은 오늘 저녁, 내일 아침·저녁.
      await tap(find.text('복용').first);
      await tester.pump(const Duration(seconds: 6));
      await tester.pumpAndSettle();
      const text = '12월 23일 저녁까지 먹을 수 있어요 (2일분)';
      await tap(find.text('약통'));
      expect(find.text(text), findsOneWidget);
      whole(text);
      await tap(find.text('혈압약'));
      expect(find.text(text), findsOneWidget);
      whole(text);

      // 고치는 중인 먹는 때와 양도 바로 반영한다: 점심을 더하면 오늘 점심·저녁, 내일 아침.
      await tap(find.text('점심'));
      expect(find.text('12월 23일 아침까지 먹을 수 있어요'), findsOneWidget);
      await tap(find.text('점심'));
      expect(find.text(text), findsOneWidget);
      await typeStock(tester, '2');
      expect(find.text('12월 23일 아침까지 먹을 수 있어요'), findsOneWidget);
      await tester.tap(find.text('저장하기'));
      await tester.pumpAndSettle();
      expect(find.text('12월 23일 아침까지 먹을 수 있어요'), findsOneWidget); // 내 약 카드
      whole('12월 23일 아침까지 먹을 수 있어요');
      expect(find.text('곧 떨어져요'), findsOneWidget);
    });
  }

  for (final (big, width) in [(false, 360.0), (true, 320.0)]) {
    testWidgets('약 추가 화면: 하루에 먹는 양과 언제까지인지, 칸을 바꾸면 바로 다시 계산한다 (크게 보기 $big, 폭 $width)', (tester) async {
      await start(tester, names: [], big: big, width: width);
      Future<void> tap(Finder f) async {
        await tester.ensureVisible(f);
        await tester.pumpAndSettle();
        await tester.tap(f);
        await tester.pumpAndSettle();
      }

      void shows(String perDay, String until) {
        expect(find.text('하루 $perDay씩 ·'), findsOneWidget);
        expect(find.text(until), findsOneWidget);
        expect(find.textContaining('남았어요'), findsNothing);
      }

      await tap(find.text('+ 첫 약 담기'));
      await tester.enterText(find.byType(TextField).first, '감기약');
      await tap(find.text('아침'));
      expect(find.textContaining('먹을 수 있어요'), findsNothing); // 남은 양을 적기 전
      await typeStock(tester, '2');
      shows('1정', '12월 23일까지 먹을 수 있어요 (2일분)');
      // 먹는 때: 하루 2번이 되면 하루 2정, 오늘 하루치.
      await tap(find.text('저녁'));
      shows('2정', '12월 22일 저녁까지 먹을 수 있어요 (1일분)');
      // 남은 양.
      await typeStock(tester, '3');
      shows('2정', '12월 23일 아침까지 먹을 수 있어요');
      // 먹는 양: 반 알씩 하루 2번 = 하루 1정, 3정이면 3일분.
      await tap(find.bySemanticsLabel('줄이기'));
      shows('1정', '12월 24일 저녁까지 먹을 수 있어요 (3일분)');
      await tap(find.text('저녁'));
      shows('반 알', '12월 27일까지 먹을 수 있어요 (6일분)');
      // 요일: 일요일을 빼면 먹는 날은 그대로 6일, 끝나는 날이 하루 밀린다.
      await unfold(tester);
      await tap(find.bySemanticsLabel('일요일'));
      shows('반 알', '12월 28일까지 먹을 수 있어요 (6일분)');
      await tap(find.bySemanticsLabel('일요일'));
      // mL: 7.5 mL씩 하루 2번 = 하루 15mL.
      await tap(find.text('저녁'));
      await tap(find.text('기타'));
      await tap(find.text('mL'));
      await tester.enterText(find.byType(TextField).at(1), '7.5');
      await tester.pump();
      await typeStock(tester, '30');
      shows('15mL', '12월 23일 저녁까지 먹을 수 있어요 (2일분)');
    });
  }

  testWidgets('약 추가 화면: 시작하는 날이 내일이면 그날부터 센다', (tester) async {
    final store = await start(tester, names: []);
    await store.saveMed(
      null,
      name: '감기약',
      dose: 10,
      unit: '정',
      meal: '식후',
      stock: 20,
      slots: [Slot.morning],
      start: '2026-12-23',
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('약통'));
    await tester.pumpAndSettle();
    expect(find.text('12월 23일부터 · 12월 24일까지 먹을 수 있어요 (2일분)'), findsOneWidget);
    await tester.tap(find.text('감기약'));
    await tester.pumpAndSettle();
    expect(find.text('하루 1정씩 ·'), findsOneWidget);
    expect(find.text('12월 24일까지 먹을 수 있어요 (2일분)'), findsOneWidget);
  });

  group('약 채우기', () {
    Future<void> tap(WidgetTester tester, Finder f) async {
      await tester.ensureVisible(f);
      await tester.pumpAndSettle();
      await tester.tap(f);
      await tester.pumpAndSettle();
    }

    Future<void> typeNew(WidgetTester tester, String amount) async {
      await tester.enterText(find.byKey(const Key('refill')), amount);
      await tester.pump();
    }

    for (final (big, width) in [(false, 360.0), (true, 320.0)]) {
      testWidgets('0개인 약: 오늘 줄과 내 약 카드에서 채우고, 되돌릴 수 있다 (크게 보기 $big, 폭 $width)', (tester) async {
        final store = await start(tester, names: [], big: big, width: width);
        await store.saveMed(null, name: '혈압약', dose: 10, unit: '정', meal: '식후', stock: 0, slots: [Slot.morning]);
        await store.saveMed(null, name: '비타민D', dose: 10, unit: '정', meal: '식후', stock: 300, slots: [Slot.morning]);
        await tester.pumpAndSettle();
        Med m() => store.data.meds.first;

        // 오늘: 다 떨어진 약 줄에만 안내와 채우기가 있다. 체크는 막지 않는다.
        expect(find.text('약이 다 떨어졌어요'), findsOneWidget);
        expect(find.bySemanticsLabel('혈압약 약 채우기'), findsOneWidget);
        expect(find.bySemanticsLabel('비타민D 약 채우기'), findsNothing);
        expect(find.bySemanticsLabel('혈압약 복용'), findsOneWidget);
        await tap(tester, find.bySemanticsLabel('혈압약 약 채우기'));

        // 창: 빈칸으로 시작하고, 값이 없거나 0이면 채워지지 않는다.
        expect(find.text('약 채우기'), findsOneWidget);
        expect(find.text('새로 받은 양'), findsOneWidget);
        expect(find.text('0정 + 0정 = 0정'), findsOneWidget);
        await tester.tap(find.text('채우기').last);
        await tester.pumpAndSettle();
        await typeNew(tester, '0');
        await tester.tap(find.text('채우기').last);
        await tester.pumpAndSettle();
        expect((find.text('약 채우기').evaluate().length, m().stock), (1, 0));
        await typeNew(tester, '30');
        expect(find.text('0정 + 30정 = 30정'), findsOneWidget);
        expect(find.text('1월 20일까지 먹을 수 있어요 (30일분)'), findsOneWidget);
        expect(tester.takeException(), isNull);
        await tester.tap(find.text('채우기').last);
        await tester.pumpAndSettle();
        expect(m().stock, 300);
        expect(find.text('약이 다 떨어졌어요'), findsNothing);
        expect(find.text('혈압약 30정 채웠어요'), findsOneWidget);

        // 되돌리기: 그사이 먹은 것은 그대로 두고 채운 양만 뺀다.
        await tap(tester, find.bySemanticsLabel('혈압약 복용'));
        expect(m().stock, 290);
        await tester.pump(const Duration(seconds: 6));
        await tester.pumpAndSettle();
        await store.clear(today, store.data.doses(today).first);
        await store.refill(m(), -300);
        await tester.pumpAndSettle();
        expect(m().stock, 0);

        // 내 약 카드: 0개이거나 곧 떨어지는 약에만 "약 채우기"가 있다.
        await tap(tester, find.text('약통'));
        expect(find.text('남은 약이 모자라요'), findsOneWidget);
        expect(find.text('약 채우기'), findsOneWidget);
        await tap(tester, find.text('약 채우기'));
        expect(find.text('약 채우기'), findsNWidgets(2)); // 카드의 버튼과 창 제목
        await tester.tap(find.text('그만두기'));
        await tester.pumpAndSettle();
        expect(m().stock, 0);
        await tap(tester, find.text('약 채우기'));
        await typeNew(tester, '2.5');
        expect(find.text('0정 + 2.5정 = 2.5정'), findsOneWidget);
        await tester.tap(find.text('채우기').last);
        await tester.pumpAndSettle();
        expect((m().stock, m().name), (25, '혈압약'));
        expect(find.text('약 채우기'), findsOneWidget); // 이틀치라 아직 곧 떨어진다
        expect(find.text('12월 23일까지 먹을 수 있어요 (2일분)'), findsOneWidget);
        // 안내의 되돌리기.
        await tester.tap(find.text('되돌리기'));
        await tester.pumpAndSettle();
        expect(m().stock, 0);
        // 넉넉히 채우면 경고와 버튼이 사라진다.
        await tap(tester, find.text('약 채우기'));
        await typeNew(tester, '60');
        await tester.tap(find.text('채우기').last);
        await tester.pumpAndSettle();
        expect((m().stock, find.text('약 채우기').evaluate().length, find.text('곧 떨어져요').evaluate().length), (600, 0, 0));
        expect(store.data.meds, hasLength(2));
      });
    }

    testWidgets('약 수정의 + 채우기: 남은 양 칸에 더해지고, 적던 다른 수정은 그대로이며 저장해야 반영된다', (tester) async {
      final store = await start(tester, names: []);
      await store.saveMed(null, name: '시럽', dose: 75, unit: 'mL', meal: '식후', stock: 150, slots: [Slot.morning]);
      await store.saveRescueMed(null, name: '두통약', dose: 10, unit: '정', stock: 10, gap: 0);
      await tester.pumpAndSettle();
      await tap(tester, find.text('약통'));
      await tap(tester, find.text('시럽'));
      await tester.enterText(find.byType(TextField).first, '기침 시럽');
      await tap(tester, find.text('저녁'));
      await tap(tester, find.text('+ 채우기'));
      expect(find.text('기침 시럽'), findsNWidgets(2)); // 창에도 고치던 이름
      await typeNew(tester, '120.5');
      expect(find.text('15mL + 120.5mL = 135.5mL'), findsOneWidget);
      // 고치는 중인 먹는 때(하루 2번)로 계산한다: 135.5 / 7.5 = 18번 → 9일분.
      expect(find.text('12월 30일 저녁까지 먹을 수 있어요 (9일분)'), findsNWidgets(1));
      await tester.tap(find.text('채우기').last);
      await tester.pumpAndSettle();
      final stock = find.descendant(of: find.byKey(const Key('stock')), matching: find.byType(TextField));
      expect(tester.widget<TextField>(stock).controller!.text, '135.5');
      expect(find.text('기침 시럽'), findsOneWidget);
      expect((store.data.meds.first.stock, store.data.meds.first.name), (150, '시럽')); // 아직 저장 전
      await tester.tap(find.text('저장하기'));
      await tester.pumpAndSettle();
      final m = store.data.meds.first;
      expect((m.stock, m.name, m.slots.length), (1355, '기침 시럽', 2));

      // 비상약: 카드와 수정 화면 모두. 날짜 안내는 없다.
      await tester.pump(const Duration(seconds: 6));
      await tester.pumpAndSettle();
      await tap(tester, find.bySemanticsLabel('두통약 약 채우기'));
      await typeNew(tester, '9');
      expect(find.text('1정 + 9정 = 10정'), findsOneWidget);
      expect(find.textContaining('먹을 수 있어요'), findsOneWidget); // 뒤의 시럽 카드뿐
      await tester.tap(find.text('채우기').last);
      await tester.pumpAndSettle();
      expect(store.data.rescueMeds.single.stock, 100);
      expect(find.bySemanticsLabel('두통약 약 채우기'), findsNothing);
      await tap(tester, find.text('두통약'));
      expect(find.text('+ 채우기'), findsOneWidget);
    });

    testWidgets('새 약을 추가할 때는 + 채우기가 없다', (tester) async {
      await start(tester, names: []);
      await tap(tester, find.text('+ 첫 약 담기'));
      expect(find.text('+ 채우기'), findsNothing);
    });
  });

  testWidgets('맨 위에서 아래로 당기면 도토리 모자가 늘어나 위쪽에 바탕색이 보이지 않는다', (tester) async {
    debugDefaultTargetPlatformOverride = TargetPlatform.iOS; // 당기면 튕기는 폰
    try {
      await start(tester, names: ['비타민D']);
      for (final tab in ['오늘', '기록', '약통', '설정']) {
        await tester.tap(find.text(tab).last);
        await tester.pumpAndSettle();
        final cap = find.byKey(const Key('cap'));
        expect(cap, findsOneWidget, reason: tab);
        final before = tester.getRect(cap);
        expect(before.top, 0);

        final list = find.ancestor(of: cap, matching: find.byType(ListView)).first;
        final gesture = await tester.startGesture(tester.getCenter(list));
        await gesture.moveBy(const Offset(0, 30));
        await gesture.moveBy(const Offset(0, 200));
        await tester.pump();
        // 당긴 만큼 내용은 내려오고, 모자는 화면 맨 위부터 그 아래까지 이어진다.
        final pulled = tester.getRect(cap);
        expect(pulled.top, closeTo(0, .01), reason: tab);
        expect(pulled.bottom, greaterThan(before.bottom + 20), reason: tab);
        expect(pulled.height, greaterThan(before.height + 20), reason: tab);
        expect(tester.takeException(), isNull);

        // 놓으면 제자리로 돌아온다.
        await gesture.up();
        await tester.pumpAndSettle();
        expect(tester.getRect(cap), before, reason: tab);
      }
    } finally {
      debugDefaultTargetPlatformOverride = null;
    }
  });

  group('영양제', () {
    Future<void> tap(WidgetTester tester, Finder f) async {
      await tester.ensureVisible(f);
      await tester.pumpAndSettle();
      await tester.tap(f);
      await tester.pumpAndSettle();
    }

    String hint(WidgetTester tester) => tester.widget<TextField>(find.byType(TextField).first).decoration!.hintText!;

    for (final (big, width) in [(false, 360.0), (true, 320.0)]) {
      testWidgets('약 추가: 세 종류를 어떤 순서로 오가도 적은 내용이 그대로다 (크게 보기 $big, 폭 $width)', (tester) async {
        final store = await start(tester, names: [], big: big, width: width);
        await tap(tester, find.text('+ 첫 약 담기'));
        // 세 종류가 모두 보이고 글자가 잘리지 않는다.
        for (final kind in ['평소 먹는 약', '영양제', '비상약']) {
          final p = tester.renderObject<RenderParagraph>(
            find.descendant(of: find.text(kind), matching: find.byType(RichText)),
          );
          expect((p.didExceedMaxLines, p.maxLines), (false, null), reason: kind);
        }
        expect(hint(tester), '예: 혈압약');

        // 평소 먹는 약으로 적는다.
        await tester.enterText(find.byType(TextField).first, '오메가3');
        await tap(tester, find.bySemanticsLabel('늘리기'));
        await tap(tester, find.text('아침'));
        await tap(tester, find.text('저녁'));
        await typeStock(tester, '60');
        await unfold(tester);
        await tap(tester, find.text('식전'));
        await tap(tester, find.bySemanticsLabel('일요일'));
        const summary = '월·화·수·목·금·토 · 오늘부터 · 식전';
        expect(find.text(summary), findsOneWidget);

        void kept() {
          expect(find.text('오메가3'), findsOneWidget);
          expect(find.text('한 번에 1알 반'), findsOneWidget);
          expect(
            tester
                .widget<TextField>(
                  find.descendant(of: find.byKey(const Key('stock')), matching: find.byType(TextField)),
                )
                .controller!
                .text,
            '60',
          );
        }

        // 영양제: 예시만 바뀌고 모두 그대로.
        await tap(tester, find.text('영양제'));
        expect(hint(tester), '예: 비타민D');
        kept();
        expect(find.text(summary), findsOneWidget);
        expect(find.text('하루 3정씩 ·'), findsOneWidget);
        // 비상약: 먹는 때 대신 간격. 이름, 양, 남은 양은 그대로.
        await tap(tester, find.text('비상약'));
        expect(hint(tester), '예: 두통약');
        kept();
        expect(find.text(summary), findsNothing);
        await tap(tester, find.text('4시간'));
        // 평소 먹는 약으로 돌아오면 먹는 때, 요일, 식사가 그대로.
        await tap(tester, find.text('평소 먹는 약'));
        kept();
        expect(find.text(summary), findsOneWidget);
        expect(find.text('하루 3정씩 ·'), findsOneWidget);
        // 비상약으로 다시 가면 간격도 그대로.
        await tap(tester, find.text('비상약'));
        expect(
          tester.getSemantics(find.bySemanticsLabel(RegExp('^4시간')).first).flagsCollection.isSelected.toBoolOrNull(),
          isTrue,
        );
        await tap(tester, find.text('영양제'));
        kept();
        expect(find.text(summary), findsOneWidget);
        expect(tester.takeException(), isNull);

        // 저장: 지금 고른 종류(영양제)에 해당하는 값만 저장한다.
        await tester.tap(find.text('저장하기'));
        await tester.pumpAndSettle();
        await done(tester);
        final m = store.data.meds.single;
        expect((m.kind, m.name, m.dose, m.stock, m.meal, m.gap), (MedKind.supplement, '오메가3', 15, 600, '식전', 0));
        expect(m.slots, [Slot.morning, Slot.evening]);
        expect(m.days.length, 6);
      });

      testWidgets('약통은 세 묶음, 오늘은 같은 때에 약 먼저. 영양제는 글자로도 구분한다 (크게 보기 $big, 폭 $width)', (tester) async {
        final store = await start(tester, names: [], big: big, width: width);
        Future<void> add(MedKind kind, String name) => store.saveMed(
          null,
          kind: kind,
          name: name,
          dose: 10,
          unit: '정',
          meal: '식후',
          stock: 300,
          slots: [Slot.morning],
        );
        await add(MedKind.supplement, '비타민D');
        await add(MedKind.daily, '혈압약');
        await tester.pumpAndSettle();

        // 오늘: 아침 한 묶음 안에 약이 위, 영양제가 아래. 영양제 줄에는 "영양제" 글자.
        expect(find.text('오늘 0 / 2번 먹었어요'), findsOneWidget);
        expect(tester.getTopLeft(find.text('혈압약')).dy, lessThan(tester.getTopLeft(find.text('비타민D')).dy));
        expect(find.text('영양제 · 하루 1번 · 1정 · 식후'), findsOneWidget);
        expect(find.text('하루 1번 · 1정 · 식후'), findsOneWidget);
        await tap(tester, find.bySemanticsLabel('비타민D 복용'));
        expect(find.textContaining(RegExp(r'^영양제 · \d\d:\d\d 복용 · 1정$')), findsOneWidget);
        expect(find.text('오늘 1 / 2번 먹었어요'), findsOneWidget);
        await tester.pump(const Duration(seconds: 6));
        await tester.pumpAndSettle();
        // 앞날과 기록에도 같은 표시.
        await tap(tester, find.text('26'));
        expect(find.text('영양제 · 하루 1번 · 1정 · 식후'), findsOneWidget);
        await tap(tester, find.text('기록'));
        expect(find.textContaining(RegExp(r'^영양제 · 아침 · \d\d:\d\d 복용')), findsOneWidget);

        // 약통: 평소 먹는 약, 영양제, 비상약 순서.
        await tap(tester, find.text('약통'));
        final tops = [
          for (final t in ['평소 먹는 약', '혈압약', '+ 평소 먹는 약 추가', '영양제', '비타민D', '+ 영양제 추가', '+ 비상약 추가'])
            tester.getTopLeft(find.text(t, findRichText: true)).dy,
        ];
        expect(tops, [...tops]..sort());
        expect(tester.takeException(), isNull);

        // "+ 영양제 추가"는 영양제가 골라진 화면을 연다.
        await tap(tester, find.text('+ 영양제 추가'));
        expect(hint(tester), '예: 비타민D');
        await tester.enterText(find.byType(TextField).first, '유산균');
        await tap(tester, find.text('편할 때'));
        await typeStock(tester);
        await tester.tap(find.text('저장하기'));
        await tester.pumpAndSettle();
        await done(tester);
        expect(store.data.supplements.map((m) => m.name), ['비타민D', '유산균']);

        // 약 수정: 평소 먹는 약과 영양제는 확인 없이 서로 바꾼다.
        await tap(tester, find.text('혈압약'));
        expect(find.text('약 수정'), findsOneWidget);
        expect((find.text('평소 먹는 약').evaluate().length, find.text('비상약').evaluate().length), (1, 1));
        await tap(tester, find.text('영양제'));
        expect(find.text('영양제 수정'), findsOneWidget);
        await tester.tap(find.text('저장하기'));
        await tester.pumpAndSettle();
        expect(store.data.supplements.map((m) => m.name), ['비타민D', '혈압약', '유산균']);
        expect(store.data.dailyMeds, isEmpty);
      });
    }
  });

  group('지난 약', () {
    Future<void> tap(WidgetTester tester, Finder f) async {
      await tester.ensureVisible(f);
      await tester.pumpAndSettle();
      await tester.tap(f);
      await tester.pumpAndSettle();
    }

    for (final (big, width) in [(false, 360.0), (true, 320.0)]) {
      testWidgets('그만 먹기 → 지난 약 → 다시 먹기, 완전히 지우기 (크게 보기 $big, 폭 $width)', (tester) async {
        final store = await start(tester, names: [], big: big, width: width);
        await store.saveMed(
          null,
          name: '혈압약',
          dose: 10,
          unit: '정',
          meal: '식전',
          stock: 100,
          slots: [Slot.morning, Slot.evening],
          days: mwf,
          start: '2026-12-01',
        );
        await store.saveMed(
          null,
          name: '비타민D',
          dose: 10,
          unit: '정',
          meal: '식후',
          stock: 300,
          slots: [Slot.morning],
          kind: MedKind.supplement,
        );
        await store.saveRescueMed(null, name: '두통약', dose: 10, unit: '정', stock: 80, gap: 4);
        await store.takeRescue(store.data.rescueMeds.single, '두통');
        await tester.pumpAndSettle();
        await tap(tester, find.text('약통'));

        // 지난 약이 없으면 머리글 버튼이 보이지 않지만, 제목 자리는 같다.
        final past = find.bySemanticsLabel(RegExp(r'^지난 약 \d+개 보기$'));
        expect(past.hitTestable(), findsNothing);
        // 목록을 내려도 비교할 수 있게 머리글 안에서의 자리로 본다.
        Offset titlePlace() => tester.getTopLeft(find.text('내 약통')) - tester.getTopLeft(find.byKey(const Key('cap')));
        final titleAt = titlePlace();

        // 약 수정의 "그만 먹기": 확인하고 옮긴다. 어디로 갔는지와 되돌리기를 알려 준다.
        await tap(tester, find.text('혈압약'));
        expect(find.text('이 약 삭제하기'), findsNothing);
        await tap(tester, find.text('그만 먹기'));
        expect(find.text('지난 약으로 옮길까요?'), findsOneWidget);
        expect(find.textContaining('알림은 멈추고 기록은 남아요'), findsOneWidget);
        await tester.tap(find.text('그대로 두기'));
        await tester.pumpAndSettle();
        expect(store.data.pastMeds, isEmpty);
        await tap(tester, find.text('그만 먹기'));
        await tester.tap(find.text('지난 약으로 옮기기'));
        await tester.pumpAndSettle();
        expect(find.text('혈압약 지난 약으로 옮겼어요'), findsOneWidget);
        expect(store.data.pastMeds.single.name, '혈압약');
        await tester.tap(find.text('되돌리기'));
        await tester.pumpAndSettle();
        expect(store.data.pastMeds, isEmpty);

        // 다시 옮기고, 비상약도 옮긴다(비상약은 "지난 약으로 옮기기").
        await store.stopMed(store.data.meds.first);
        await tester.pump(const Duration(seconds: 6));
        await tester.pumpAndSettle();
        await tap(tester, find.text('두통약'));
        expect(find.text('그만 먹기'), findsNothing);
        await tap(tester, find.text('지난 약으로 옮기기'));
        await tester.tap(find.text('지난 약으로 옮기기').last);
        await tester.pumpAndSettle();
        await tester.pump(const Duration(seconds: 6));
        await tester.pumpAndSettle();
        expect(find.text('혈압약'), findsNothing);

        // 머리글 오른쪽 버튼: 글자가 있고, 누르는 영역 48 이상, 제목과 겹치지 않는다.
        expect(find.text('지난 약 2개'), findsOneWidget);
        expect(tester.getSize(past).height, greaterThanOrEqualTo(48));
        expect(titlePlace(), titleAt);
        for (final t in ['내 약통', '약이 떨어지기 전에 미리 알려 드려요']) {
          expect(tester.getRect(past).overlaps(tester.getRect(find.text(t))), isFalse);
        }
        final label = find.text('지난 약 2개');
        expect((tester.getCenter(label).dy - tester.getCenter(past).dy).abs(), lessThan(0.6));
        expect(tester.takeException(), isNull);

        // 목록: 최근에 그만둔 것부터(같은 날이면 나중에 옮긴 것), 기간과 함께.
        await tap(tester, past);
        expect(find.text('지난 약'), findsOneWidget);
        expect(tester.getTopLeft(find.text('두통약')).dy, lessThan(tester.getTopLeft(find.text('혈압약')).dy));
        expect(find.text('2026년 12월 1일 ~ 12월 22일'), findsOneWidget);
        expect(find.text('2026년 12월 22일 ~ 12월 22일'), findsOneWidget); // 비상약은 처음 먹은 날부터

        // 상세(비상약): 이유가 있고, 값이 없는 줄(먹던 때, 식사)은 없다.
        await tap(tester, find.text('두통약'));
        for (final t in ['한 번에 먹던 양', '다시 먹기까지 간격', '4시간', '먹은 횟수', '1번', '먹은 이유', '두통']) {
          expect(find.text(t), findsOneWidget, reason: t);
        }
        expect((find.text('먹던 때').evaluate().length, find.text('식사').evaluate().length), (0, 0));
        await tester.binding.handlePopRoute();
        await tester.pumpAndSettle();

        // 상세(평소 먹는 약): 먹은 적이 없으면 횟수와 마지막으로 먹은 때 줄이 없다.
        await tap(tester, find.text('혈압약'));
        for (final t in ['먹던 때', '아침, 저녁', '먹던 요일', '월·수·금', '식사', '식전', '1정']) {
          expect(find.text(t), findsOneWidget, reason: t);
        }
        expect((find.text('먹은 횟수').evaluate().length, find.text('마지막으로 먹은 때').evaluate().length), (0, 0));
        expect(tester.takeException(), isNull);

        // 다시 먹기: 같은 설정으로 열리고 남은 양은 빈칸, 시작은 오늘. 저장하지 않고 나오면 그대로 지난 약.
        await tap(tester, find.text('다시 먹기'));
        expect(find.text('다시 먹기'), findsOneWidget); // 화면 제목
        expect(find.text('월·수·금 · 오늘부터 · 식전'), findsOneWidget);
        expect(
          tester
              .widget<TextField>(find.descendant(of: find.byKey(const Key('stock')), matching: find.byType(TextField)))
              .controller!
              .text,
          '',
        );
        expect((find.text('그만 먹기').evaluate().length, find.text('+ 채우기').evaluate().length), (0, 0));
        await tester.binding.handlePopRoute();
        await tester.pumpAndSettle();
        expect(find.text('저장하지 않고 나갈까요?'), findsNothing);
        expect((store.data.pastMeds.length, find.text('완전히 지우기').evaluate().length), (2, 1));

        await tap(tester, find.text('다시 먹기'));
        await typeStock(tester, '30');
        await tester.tap(find.text('저장하기'));
        await tester.pumpAndSettle();
        // 약통으로 돌아오고, 지난 약 목록에서 빠진다.
        expect(find.text('혈압약 약통으로 돌아왔어요'), findsOneWidget);
        final back = store.data.activeMeds.firstWhere((m) => m.name == '혈압약');
        expect((back.stock, back.startDay), (300, '2026-12-01'));
        expect(back.days, mwf);
        expect((store.data.pastMeds.single.name, find.text('혈압약').evaluate().length), ('두통약', 0));
        await tester.pump(const Duration(seconds: 6));
        await tester.pumpAndSettle();

        // 완전히 지우기: 되돌릴 수 없다고 알리고, 고르면 기록까지 지운다.
        await tap(tester, find.text('두통약'));
        await tap(tester, find.text('완전히 지우기'));
        expect(find.text('완전히 지울까요?'), findsOneWidget);
        expect(find.textContaining('먹은 기록도 모두 사라지고 되돌릴 수 없어요'), findsOneWidget);
        expect(find.textContaining('달력, 도토리, 복용률도'), findsOneWidget);
        await tester.tap(find.text('그대로 두기'));
        await tester.pumpAndSettle();
        expect(store.data.rescues, hasLength(1));
        await tap(tester, find.text('완전히 지우기'));
        await tester.tap(find.text('완전히 지우기').last);
        await tester.pumpAndSettle();
        expect((store.data.pastMeds.length, store.data.rescues.length, store.data.meds.length), (0, 0, 2));
        expect(find.text('지난 약이 없어요'), findsOneWidget);
        expect(find.text('되돌리기'), findsNothing);
        // 약통으로 돌아가면 버튼이 다시 숨는다.
        await tester.binding.handlePopRoute();
        await tester.pumpAndSettle();
        expect(past.hitTestable(), findsNothing);
        expect(find.text('혈압약'), findsOneWidget);
      });
    }

    testWidgets('앱 잠금은 지난 약 화면에도 똑같이 걸린다', (tester) async {
      final lock = FakeLock();
      final store = await start(tester, names: ['비타민D'], lock: lock, appLock: true);
      await store.stopMed(store.data.meds.single);
      await tester.pumpAndSettle();
      await tap(tester, find.text('약통'));
      await tap(tester, find.text('지난 약 1개'));
      await tap(tester, find.text('비타민D'));
      expect(find.text('다시 먹기'), findsOneWidget);
      lock.pass = false;
      for (final state in [AppLifecycleState.inactive, AppLifecycleState.hidden, AppLifecycleState.paused]) {
        tester.binding.handleAppLifecycleStateChanged(state);
      }
      for (final state in [AppLifecycleState.hidden, AppLifecycleState.inactive, AppLifecycleState.resumed]) {
        tester.binding.handleAppLifecycleStateChanged(state);
      }
      await tester.pumpAndSettle();
      expect(find.text('메디토리가 잠겨 있어요'), findsOneWidget);
      expect((find.text('다시 먹기').evaluate().length, find.text('비타민D').evaluate().length), (0, 0));
    });
  });

  group('저장한 약의 종류 바꾸기', () {
    Future<void> tap(WidgetTester tester, Finder f) async {
      await tester.ensureVisible(f);
      await tester.pumpAndSettle();
      await tester.tap(f);
      await tester.pumpAndSettle();
    }

    testWidgets('약 → 비상약: 확인하고 바꾼다. 기록은 남고 알림은 멈추며, 되돌릴 수 있다', (tester) async {
      final store = await start(tester, names: []);
      await store.saveMed(
        null,
        name: '진통제',
        dose: 10,
        unit: '정',
        meal: '식후',
        stock: 100,
        slots: [Slot.morning, Slot.evening],
        start: '2026-12-20',
      );
      await store.take(today, store.data.doses(today).first);
      await tester.pumpAndSettle();
      final oldId = store.data.meds.single.id;
      final now = store.now();
      expect(planAlarms(store.data, now), isNotEmpty);

      await tap(tester, find.text('약통'));
      await tap(tester, find.text('진통제'));
      // 수정 화면에도 세 종류가 보인다. 바꾸려다 저장하지 않고 나가면 아무것도 안 바뀐다.
      await tap(tester, find.text('비상약'));
      expect(find.textContaining('다시 먹기까지 간격', findRichText: true), findsOneWidget);
      expect(find.text('진통제'), findsOneWidget); // 적은 값은 그대로
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      await tester.tap(find.text('나가기'));
      await tester.pumpAndSettle();
      expect((store.data.meds.single.kind, store.data.pastMeds.length), (MedKind.daily, 0));

      await tap(tester, find.text('진통제'));
      await tap(tester, find.text('비상약'));
      await tap(tester, find.text('4시간'));
      await tester.tap(find.text('저장하기'));
      await tester.pumpAndSettle();
      expect(find.text('오늘부터 비상약으로 바꿀까요?'), findsOneWidget);
      expect(find.textContaining('지금까지의 기록은 그대로 남아요'), findsOneWidget);
      await tester.tap(find.text('그대로 두기'));
      await tester.pumpAndSettle();
      expect(store.data.rescueMeds, isEmpty);
      await tester.tap(find.text('저장하기'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('비상약으로 바꾸기'));
      await tester.pumpAndSettle();
      expect(find.text('진통제 비상약으로 바꿨어요'), findsOneWidget);

      // 새 비상약: 이름, 양, 단위, 남은 양을 옮겼다. 앞의 약은 지난 약에 남고 남은 양을 두 번 세지 않는다.
      final rescue = store.data.rescueMeds.single, past = store.data.pastMeds.single;
      expect((rescue.name, rescue.dose, rescue.unit, rescue.stock, rescue.gap), ('진통제', 10, '정', 90, 4));
      expect((past.id, past.name, past.stock, past.endedOn), (oldId, '진통제', 0, today));
      expect(store.data.activeMeds, isEmpty);
      // 정해진 시간 알림은 멈춘다.
      expect(planAlarms(store.data, now), isEmpty);
      // 바꾼 날: 먹은 아침 기록은 남고, 안 먹은 저녁은 놓침이나 발자국으로 세지 않는다 → 도토리.
      expect(store.data.doses(today).map((d) => (d.slot, d.taken)), [(Slot.morning, true)]);
      expect((store.data.allTaken(today), store.data.mark(today, today)), (true, DayMark.full));
      // 지난 날의 기록(놓친 날)은 달력에 그대로다.
      expect(store.data.doses('2026-12-21'), hasLength(2));
      expect(find.text('지난 약 1개'), findsOneWidget);
      expect(find.text('1정 · 4시간 간격'), findsOneWidget);

      // 되돌리기: 종류, 남은 양, 알림이 모두 바꾸기 전으로.
      await tester.tap(find.text('되돌리기'));
      await tester.pumpAndSettle();
      final back = store.data.meds.single;
      expect(
        (back.id, back.kind, back.stock, back.active, store.data.pastMeds.length),
        (oldId, MedKind.daily, 90, true, 0),
      );
      expect(store.data.doses(today), hasLength(2));
      expect(planAlarms(store.data, now), isNotEmpty);
    });

    testWidgets('비상약 → 영양제: 먹는 때를 새로 골라야 하고, 비상약으로 먹은 기록은 남는다. 완전히 지워도 새 약은 그대로', (tester) async {
      final store = await start(tester, names: []);
      await store.saveRescueMed(null, name: '마그네슘', dose: 10, unit: '정', stock: 80, gap: 4);
      await store.takeRescue(store.data.rescueMeds.single, '기타');
      await tester.pumpAndSettle();
      final now = store.now();
      expect(planAlarms(store.data, now), isEmpty);

      await tap(tester, find.text('약통'));
      await tap(tester, find.text('마그네슘'));
      await tap(tester, find.text('영양제'));
      expect(find.text('영양제 수정'), findsOneWidget);
      // 먹는 때를 고르기 전에는 저장되지 않는다.
      await tester.tap(find.text('저장하기'));
      await tester.pumpAndSettle();
      expect(find.text('먹는 때를 하나 이상 골라 주세요'), findsOneWidget);
      await tester.pump(const Duration(seconds: 6));
      await tester.pumpAndSettle();
      await tap(tester, find.text('저녁'));
      expect(find.text('매일 · 오늘부터 · 식후'), findsOneWidget); // 요일, 시작하는 날, 식사는 기본값
      expect(find.text('하루 1정씩 ·'), findsOneWidget);
      await tester.tap(find.text('저장하기'));
      await tester.pumpAndSettle();
      expect(find.text('오늘부터 영양제로 바꿀까요?'), findsOneWidget);
      await tester.tap(find.text('영양제로 바꾸기'));
      await tester.pumpAndSettle();
      expect(find.text('마그네슘 영양제로 바꿨어요'), findsOneWidget);

      final m = store.data.supplements.single, past = store.data.pastMeds.single;
      expect((m.name, m.stock, m.startDay, m.meal, m.kind), ('마그네슘', 70, today, '식후', MedKind.supplement));
      expect(m.slots, [Slot.evening]);
      expect((past.rescue, past.stock, store.data.rescueMeds.length), (true, 0, 0));
      // 비상약으로 먹은 기록과 이유는 그대로 남는다.
      expect((store.data.rescues.single.name, store.data.rescues.single.reason), ('마그네슘', '기타'));
      expect(store.data.pastUse(past).reasons, ['기타']);
      // 새 알림이 잡히고, 오늘 저녁부터 먹을 약에 나온다.
      expect(planAlarms(store.data, now).map((a) => a.slot).toSet(), {Slot.evening});
      expect(store.data.doses(today).single.med.id, m.id);
      await tester.pump(const Duration(seconds: 6));
      await tester.pumpAndSettle();

      // 새 약을 먹고, 지난 약을 완전히 지워도 새 약과 그 기록은 그대로다.
      await store.take(today, store.data.doses(today).single);
      await store.purgeMed(past);
      await tester.pumpAndSettle();
      expect((store.data.meds.single.id, store.data.rescues.length, store.data.pastMeds.length), (m.id, 0, 0));
      expect((store.data.doses(today).single.taken, store.data.meds.single.stock), (true, 60));
    });

    testWidgets('비상약 시트에서 연 화면은 비상약이 골라져 있고, 종류를 바꿔 담으면 어디에 넣었는지 알려 준다', (tester) async {
      final store = await start(tester, names: ['비타민D']);
      await tester.tap(find.bySemanticsLabel('비상약 먹은 것 기록하기'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('+ 비상약 추가하기'));
      await tester.pumpAndSettle();
      expect(find.textContaining('다시 먹기까지 간격', findRichText: true), findsOneWidget);
      await tester.enterText(find.byType(TextField).first, '유산균');
      await tap(tester, find.text('영양제'));
      await tap(tester, find.text('아침'));
      await typeStock(tester);
      await tester.tap(find.text('저장하기'));
      await tester.pumpAndSettle();
      expect(find.text('유산균\n약통의 영양제에 넣었어요'), findsOneWidget);
      await done(tester);
      expect(store.data.supplements.single.name, '유산균');
    });
  });

  group('처방받은 곳', () {
    Future<void> tap(WidgetTester tester, Finder f) async {
      await tester.ensureVisible(f);
      await tester.pumpAndSettle();
      await tester.tap(f);
      await tester.pumpAndSettle();
    }

    final place = find.byKey(const Key('place'));
    String typed(WidgetTester tester) =>
        tester.widget<TextField>(find.descendant(of: place, matching: find.byType(TextField))).controller!.text;

    testWidgets('안 적어도 저장되고, 적으면 펼쳤을 때와 지난 약 상세에서만 보인다', (tester) async {
      final store = await start(tester, names: []);
      await tap(tester, find.text('+ 첫 약 담기'));
      // 접혀 있을 때는 칸이 없고 별표도 없다.
      expect(place, findsNothing);
      await tester.enterText(find.byType(TextField).first, '혈압약');
      await tap(tester, find.text('아침'));
      await typeStock(tester);
      await unfold(tester);
      expect(find.text('처방받은 곳 (선택)'), findsOneWidget);
      expect(find.bySemanticsLabel('처방받은 곳, 필수'), findsNothing);
      expect(
        tester.widget<TextField>(find.descendant(of: place, matching: find.byType(TextField))).decoration!.hintText,
        '예: 튼튼내과',
      );
      // 접히는 부분의 맨 아래(식사 아래).
      expect(tester.getTopLeft(place).dy, greaterThan(tester.getTopLeft(find.text('식사')).dy));
      // 40자까지만.
      await tester.ensureVisible(place);
      await tester.enterText(place, '가' * 50);
      await tester.pump();
      expect(typed(tester).length, 40);
      await tester.enterText(place, '  튼튼내과 ');
      await tester.pump();
      // 요약에는 넣지 않는다.
      await unfold(tester);
      expect(find.text('매일 · 오늘부터 · 식후'), findsOneWidget);
      expect(find.textContaining('튼튼내과'), findsNothing);
      await tester.tap(find.text('저장하기'));
      await tester.pumpAndSettle();
      expect(store.data.meds.single.place, '튼튼내과');

      // 하나 더 추가: 비운다. 비워 둔 채로도 저장된다.
      await tester.tap(find.text('하나 더 추가'));
      await tester.pumpAndSettle();
      await unfold(tester);
      expect(typed(tester), '');
      await tester.enterText(find.byType(TextField).first, '비타민D');
      await typeStock(tester);
      await tester.tap(find.text('저장하기'));
      await tester.pumpAndSettle();
      await done(tester);
      if (find.text('나중에 할게요').evaluate().isNotEmpty) {
        await tester.tap(find.text('나중에 할게요'));
        await tester.pumpAndSettle();
      }
      expect(store.data.meds.last.place, '');

      // 오늘, 기록, 약통 카드, 알림에는 나오지 않는다.
      for (final tab in ['오늘', '기록', '약통']) {
        await tap(tester, find.text(tab));
        expect(find.textContaining('튼튼내과'), findsNothing, reason: tab);
      }
      expect(planAlarms(store.data, store.now()).any((a) => '${a.title}${a.body}'.contains('튼튼내과')), isFalse);

      // 약 수정: 펼치면 적어 둔 값이 있다. 비상약으로 바꿔도 이어진다(남은 양 아래).
      await tap(tester, find.text('혈압약'));
      expect(find.textContaining('튼튼내과'), findsNothing);
      await unfold(tester);
      expect(typed(tester), '튼튼내과');
      await tap(tester, find.text('비상약'));
      expect(typed(tester), '튼튼내과');
      expect(tester.getTopLeft(place).dy, greaterThan(tester.getTopLeft(find.byKey(const Key('stock'))).dy));
      await tester.tap(find.text('저장하기'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('비상약으로 바꾸기'));
      await tester.pumpAndSettle();
      expect((store.data.rescueMeds.single.place, store.data.pastMeds.single.place), ('튼튼내과', '튼튼내과'));
      await tester.pump(const Duration(seconds: 6));
      await tester.pumpAndSettle();

      // 지난 약: 목록에는 없고 상세에만 있다.
      await tap(tester, find.text('지난 약 1개'));
      expect(find.textContaining('튼튼내과'), findsNothing);
      await tap(tester, find.text('혈압약'));
      expect((find.text('처방받은 곳').evaluate().length, find.text('튼튼내과').evaluate().length), (1, 1));
      // 다시 먹기에서도 이어진다.
      await tap(tester, find.text('다시 먹기'));
      await unfold(tester);
      expect(typed(tester), '튼튼내과');
    });

    testWidgets('적지 않은 약의 지난 약 상세에는 그 줄이 없다', (tester) async {
      final store = await start(tester, names: ['비타민D']);
      await store.stopMed(store.data.meds.single);
      await tester.pumpAndSettle();
      await tap(tester, find.text('약통'));
      await tap(tester, find.text('지난 약 1개'));
      await tap(tester, find.text('비타민D'));
      expect(find.text('처방받은 곳'), findsNothing);
    });
  });

  testWidgets('"비상약 복용" 버튼은 오늘에서만 보인다. 지난 날과 앞날에는 숨긴다', (tester) async {
    final store = await start(tester, names: ['비타민D']);
    final rescue = find.bySemanticsLabel('비상약 먹은 것 기록하기');
    final at = tester.getRect(rescue);
    expect(rescue.hitTestable(), findsOneWidget);
    for (final day in ['21', '23']) {
      await tester.tap(find.text(day));
      await tester.pumpAndSettle();
      expect(rescue.hitTestable(), findsNothing, reason: day);
      expect(tester.getRect(rescue), at); // 자리는 그대로라 머리글이 움직이지 않는다
      await tester.tapAt(at.center);
      await tester.pumpAndSettle();
      expect(find.text('등록한 비상약이 없어요'), findsNothing);
    }
    await tester.tap(find.text('22'));
    await tester.pumpAndSettle();
    expect(rescue.hitTestable(), findsOneWidget);
    expect(store.data.rescues, isEmpty);
  });

  testWidgets('종류 바꾸기 확인 창은 바꾸는 쪽이 큰 버튼이고 빨간색을 쓰지 않는다. 완전히 지우기는 안전한 쪽이 크다', (tester) async {
    final store = await start(tester, names: ['비타민D']);
    Finder big(String text) => find.widgetWithText(WideButton, text);
    await tester.tap(find.text('약통'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('비타민D'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('비상약'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('저장하기'));
    await tester.pumpAndSettle();
    expect((big('비상약으로 바꾸기').evaluate().length, big('그대로 두기').evaluate().length), (1, 0));
    expect(tester.getTopLeft(find.text('비상약으로 바꾸기')).dy, lessThan(tester.getTopLeft(find.text('그대로 두기')).dy));
    expect(tester.widget<Text>(find.text('그대로 두기')).style!.color, isNot(C.red));
    // 글자 버튼(그대로 두기)을 누르면 바뀌지 않는다.
    await tester.tap(find.text('그대로 두기'));
    await tester.pumpAndSettle();
    expect((store.data.rescueMeds.length, find.text('저장하기').evaluate().length), (0, 1));
    await tester.tap(find.text('저장하기'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('비상약으로 바꾸기'));
    await tester.pumpAndSettle();
    expect(store.data.rescueMeds.single.name, '비타민D');
    await tester.pump(const Duration(seconds: 6));
    await tester.pumpAndSettle();

    // 완전히 지우기: 되돌릴 수 없으니 안전한 쪽이 크고, 지우는 쪽은 빨간 글자다.
    await tester.tap(find.text('지난 약 1개'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('비타민D'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('완전히 지우기'));
    await tester.pumpAndSettle();
    expect(big('그대로 두기'), findsOneWidget);
    expect(tester.widget<Text>(find.text('완전히 지우기').last).style!.color, C.red);
  });

  testWidgets('잠금 화면과 가려 두는 화면은 상태 표시줄 글자가 어두운 색이다', (tester) async {
    final lock = FakeLock();
    await start(tester, names: ['비타민D'], lock: lock, appLock: true);
    lock.pass = false;
    Brightness? icons() => SystemChrome.latestStyle?.statusBarIconBrightness;
    await tester.pumpAndSettle();
    expect(icons(), Brightness.light); // 갈색 머리글 위
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    await tester.pumpAndSettle();
    expect(icons(), Brightness.dark); // 가려 둔 화면
    for (final state in [
      AppLifecycleState.hidden,
      AppLifecycleState.paused,
      AppLifecycleState.hidden,
      AppLifecycleState.inactive,
      AppLifecycleState.resumed,
    ]) {
      tester.binding.handleAppLifecycleStateChanged(state);
    }
    await tester.pumpAndSettle();
    expect(find.text('메디토리가 잠겨 있어요'), findsOneWidget);
    expect(icons(), Brightness.dark);
  });

  for (final (big, still) in [(false, false), (true, false), (false, true)]) {
    testWidgets('접힌 칸을 펼치면 새로 나온 칸이 보이게 아래로 내린다 (크게 보기 $big, 움직임 줄이기 $still)', (tester) async {
      final store = await start(tester, names: [], big: big, height: 640);
      await store.saveMed(
        null,
        name: '혈압약',
        dose: 10,
        unit: '정',
        meal: '식후',
        stock: 100,
        slots: [Slot.morning],
        start: '2026-12-15',
      );
      await tester.pumpAndSettle();
      if (still) {
        tester.platformDispatcher.accessibilityFeaturesTestValue = const FakeAccessibilityFeatures(
          disableAnimations: true,
        );
        addTearDown(tester.platformDispatcher.clearAccessibilityFeaturesTestValue);
      }
      await tester.tap(find.text('약통'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('혈압약'));
      await tester.pumpAndSettle();
      final summary = find.text('매일 · 12월 15일부터 · 식후');
      final scroll = tester.widget<SingleChildScrollView>(find.byType(SingleChildScrollView).last).controller!;
      final view = tester.getRect(find.byType(SingleChildScrollView).last);
      await tester.ensureVisible(summary);
      await tester.pumpAndSettle();
      final before = scroll.offset;

      await tester.tap(summary);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 50));
      if (still) {
        expect(scroll.offset, greaterThan(before)); // 바로 이동
      } else {
        expect(scroll.offset, lessThan(scroll.position.maxScrollExtent + 1)); // 부드럽게 가는 중
      }
      await tester.pumpAndSettle();
      expect(scroll.offset, greaterThan(before));
      // 누른 요약 칸은 화면 안(위쪽)에 남아 바로 다시 접을 수 있다.
      final at = tester.getRect(summary);
      expect(at.top, greaterThanOrEqualTo(view.top));
      expect(at.bottom, lessThan(view.center.dy));
      // 요일 칸이 저장하기 버튼에 가리지 않고 보인다.
      expect(tester.getRect(find.bySemanticsLabel('월요일')).bottom, lessThanOrEqualTo(view.bottom));
      expect(find.bySemanticsLabel('월요일').hitTestable(), findsOneWidget);

      // 접을 때는 따로 스크롤하지 않는다(내용이 줄어 끝에 맞춰지는 것만).
      final opened = scroll.offset;
      await tester.tap(summary);
      await tester.pumpAndSettle();
      expect(scroll.offset, lessThanOrEqualTo(opened));
      expect(summary.hitTestable(), findsOneWidget);
    });
  }

  testWidgets('펼친 내용이 이미 다 보이면 움직이지 않는다. 빠진 칸 때문에 펼쳐질 때는 그 칸으로 간다', (tester) async {
    final store = await start(tester, names: [], height: 1800);
    await store.saveMed(null, name: '혈압약', dose: 10, unit: '정', meal: '식후', stock: 100, slots: [Slot.morning]);
    await tester.pumpAndSettle();
    await tester.tap(find.text('약통'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('혈압약'));
    await tester.pumpAndSettle();
    final scroll = tester.widget<SingleChildScrollView>(find.byType(SingleChildScrollView).last).controller!;
    await unfold(tester);
    expect(scroll.offset, 0);
  });

  for (final (big, width) in [(false, 360.0), (true, 320.0)]) {
    testWidgets('앞날 목록: 남은 양으로 그때 먹을 것이 없으면 "이때는 약이 모자라요", 채우면 사라진다 (크게 보기 $big, 폭 $width)', (tester) async {
      final store = await start(tester, names: [], big: big, width: width);
      // 3정, 하루 2번: 내일(23일) 아침까지 있다.
      await store.saveMed(
        null,
        name: '혈압약',
        dose: 10,
        unit: '정',
        meal: '식후',
        stock: 30,
        slots: [Slot.morning, Slot.evening],
      );
      await store.saveMed(null, name: '비타민D', dose: 10, unit: '정', meal: '식후', stock: 300, slots: [Slot.morning]);
      await tester.pumpAndSettle();
      const note = '이때는 약이 모자라요';
      expect(find.text(note), findsNothing); // 오늘 화면에는 없다

      // 오늘 화면의 앞날: 23일은 저녁만, 24일은 아침과 저녁 모두.
      await tester.tap(find.text('23'));
      await tester.pumpAndSettle();
      expect(find.text(note), findsOneWidget);
      final p = tester.renderObject<RenderParagraph>(
        find.descendant(of: find.text(note), matching: find.byType(RichText)),
      );
      expect((p.didExceedMaxLines, p.maxLines), (false, null));
      // 저녁 줄에 붙는다(아침의 두 줄보다 아래).
      expect(tester.getTopLeft(find.text(note)).dy, greaterThan(tester.getTopLeft(find.text('비타민D')).dy));
      await tester.tap(find.text('24'));
      await tester.pumpAndSettle();
      expect(find.text(note), findsNWidgets(2));
      expect(tester.takeException(), isNull);

      // 기록 달력의 앞날도 같다.
      await tester.tap(find.text('기록'));
      await tester.pumpAndSettle();
      await tester.tap(find.bySemanticsLabel(RegExp('^12월 23일')).first);
      await tester.pumpAndSettle();
      expect(find.text(note), findsOneWidget);

      // 채우면 바로 사라진다.
      await store.refill(store.data.meds.first, 600);
      await tester.pumpAndSettle();
      expect(find.text(note), findsNothing);
    });
  }

  testWidgets('오후에 새 약을 담으면 이미 지난 아침은 세지 않는다. 약통 카드도 같은 말을 한다', (tester) async {
    final store = await start(tester, names: [], clock: () => at(today, '16:00'));
    await tester.tap(find.text('+ 첫 약 담기'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField).first, '감기약');
    await tester.tap(find.text('아침'));
    await tester.tap(find.text('저녁'));
    await typeStock(tester, '3');
    // 오늘 저녁, 내일 아침·저녁.
    const text = '12월 23일 저녁까지 먹을 수 있어요 (2일분)';
    expect(find.text(text), findsOneWidget);
    await tester.tap(find.text('저장하기'));
    await tester.pumpAndSettle();
    await done(tester);
    if (find.text('나중에 할게요').evaluate().isNotEmpty) {
      await tester.tap(find.text('나중에 할게요'));
      await tester.pumpAndSettle();
    }
    // 오늘 목록에는 지난 아침 줄도 지금처럼 보인다(늦게라도 누를 수 있게).
    expect(find.bySemanticsLabel('감기약 복용'), findsNWidgets(2));
    expect(store.data.doses(today), hasLength(2));
    await tester.tap(find.text('약통'));
    await tester.pumpAndSettle();
    expect(find.text(text), findsOneWidget);
  });

  group('남은 약까지만 먹는 약', () {
    Future<void> tap(WidgetTester tester, Finder f) async {
      await tester.ensureVisible(f);
      await tester.pumpAndSettle();
      await tester.tap(f);
      await tester.pumpAndSettle();
    }

    const ask = '다 드셨네요!\n지난 약으로 옮길까요?';
    Future<void> addFinite(Store store, {int stock = 10, List<Slot> slots = const [Slot.morning]}) =>
        store.saveMed(null, name: '감기약', dose: 10, unit: '포', meal: '식후', stock: stock, slots: slots, finite: true);

    for (final (big, width) in [(false, 360.0), (true, 320.0)]) {
      testWidgets('약 등록: "먹는 기간"을 고르면 문구가 바뀌고, 약통 카드는 곧 떨어져도 경고하지 않는다 (크게 보기 $big, 폭 $width)', (tester) async {
        final store = await start(tester, names: [], big: big, width: width);
        await tap(tester, find.text('+ 첫 약 담기'));
        await tester.enterText(find.byType(TextField).first, '감기약');
        for (final slot in ['아침', '점심', '저녁']) {
          await tap(tester, find.text(slot));
        }
        await typeStock(tester, '5');
        // 처음에는 계속 먹기. 지금 남은 양과 언제까지 문구 바로 아래, 접히지 않는 곳에 있다.
        expect(find.text('먹는 기간'), findsOneWidget);
        expect(find.text('12월 23일 점심까지 먹을 수 있어요'), findsOneWidget);
        expect(
          tester.getTopLeft(find.text('먹는 기간')).dy,
          inExclusiveRange(
            tester.getTopLeft(find.byKey(const Key('stock'))).dy,
            tester.getTopLeft(find.text('먹는 요일 · 시작하는 날 · 식사')).dy,
          ),
        );
        for (final t in ['계속 먹기', '남은 약까지만']) {
          final p = tester.renderObject<RenderParagraph>(
            find.descendant(of: find.text(t), matching: find.byType(RichText)),
          );
          expect((p.didExceedMaxLines, p.maxLines), (false, null), reason: t);
        }
        await tap(tester, find.text('남은 약까지만'));
        expect(find.text('12월 23일 점심까지 먹고 끝나요'), findsOneWidget);
        expect(find.textContaining('먹을 수 있어요'), findsNothing);
        // 비상약에는 없다. 돌아오면 고른 것이 그대로다.
        await tap(tester, find.text('비상약'));
        expect(find.text('먹는 기간'), findsNothing);
        await tap(tester, find.text('평소 먹는 약'));
        expect(find.text('12월 23일 점심까지 먹고 끝나요'), findsOneWidget);
        expect(tester.takeException(), isNull);
        await tester.tap(find.text('저장하기'));
        await tester.pumpAndSettle();
        expect(store.data.meds.single.finite, isTrue);
        // 하나 더 추가는 계속 먹기로 돌아간다.
        await tester.tap(find.text('하나 더 추가'));
        await tester.pumpAndSettle();
        await tester.enterText(find.byType(TextField).first, '혈압약');
        await typeStock(tester, '30');
        expect(find.textContaining('먹을 수 있어요'), findsOneWidget);
        await tester.tap(find.text('저장하기'));
        await tester.pumpAndSettle();
        await done(tester);
        if (find.text('나중에 할게요').evaluate().isNotEmpty) {
          await tester.tap(find.text('나중에 할게요'));
          await tester.pumpAndSettle();
        }
        expect(store.data.meds.last.finite, isFalse);

        // 오늘: 떨어진 뒤의 앞날에는 감기약이 나오지 않고, 모자람 표시도 없다.
        await tester.tap(find.text('24'));
        await tester.pumpAndSettle();
        expect((find.text('감기약').evaluate().length, find.text('이때는 약이 모자라요').evaluate().length), (0, 0));
        expect(find.text('혈압약'), findsNWidgets(3));

        // 약통 카드: 이틀이면 끝나지만 정상이라 경고와 채우기 강조가 없다.
        await tap(tester, find.text('약통'));
        expect(find.text('12월 23일 점심까지 먹고 끝나요'), findsOneWidget);
        expect((find.text('곧 떨어져요').evaluate().length, find.text('약 채우기').evaluate().length), (0, 0));
        // 수정 화면의 채우기는 그대로 있다.
        await tap(tester, find.text('감기약'));
        expect(find.text('+ 채우기'), findsOneWidget);
        expect(tester.takeException(), isNull);
      });

      testWidgets('마지막 것을 먹으면 되돌리기 안내가 끝난 뒤에 한 번 묻는다. 나중에를 고르면 옮기기와 채우기가 남는다 (크게 보기 $big, 폭 $width)', (tester) async {
        final store = await start(tester, names: [], big: big, width: width);
        await addFinite(store);
        await tester.pumpAndSettle();
        Med m() => store.data.meds.single;

        // 마지막 복용의 5초 되돌리기는 안내와 겹치지 않는다. 되돌리면 묻지 않는다.
        await tap(tester, find.bySemanticsLabel('감기약 복용'));
        expect((m().stock, find.text(ask).evaluate().length, find.text('되돌리기').evaluate().length), (0, 0, 1));
        await tester.pump(const Duration(seconds: 3));
        expect(find.text(ask), findsNothing);
        await tester.tap(find.text('되돌리기'));
        await tester.pumpAndSettle();
        expect(m().stock, 10);
        await tester.pump(const Duration(seconds: 7));
        await tester.pumpAndSettle();
        expect((find.text(ask).evaluate().length, store.data.doneAsked.length), (0, 0));

        // 다시 먹고 기다리면 한 번 묻는다.
        await tap(tester, find.bySemanticsLabel('감기약 복용'));
        await tester.pump(const Duration(seconds: 6));
        await tester.pumpAndSettle();
        expect(find.text(ask), findsOneWidget);
        expect(find.widgetWithText(WideButton, '지난 약으로 옮기기'), findsOneWidget);
        expect((find.text('약 채우기').evaluate().length, find.text('나중에').evaluate().length), (2, 1)); // 뒤의 카드와 창
        expect(tester.takeException(), isNull);
        await tester.tap(find.text('나중에'));
        await tester.pumpAndSettle();
        // 저절로 옮기지 않는다. 오늘 화면에 "다 드셨어요"와 두 가지 길이 남는다. 도토리도 받았다.
        expect((m().active, store.data.allTaken(today)), (true, true));
        expect(find.text('다 드셨어요'), findsOneWidget);
        expect(find.bySemanticsLabel('감기약 지난 약으로 옮기기'), findsOneWidget);
        expect(find.bySemanticsLabel('감기약 약 채우기'), findsOneWidget);
        expect(find.text('약이 다 떨어졌어요'), findsNothing);
        expect(tester.takeException(), isNull);
        // 다시 묻지 않는다.
        await tester.pump(const Duration(seconds: 7));
        await tester.pumpAndSettle();
        expect(find.text(ask), findsNothing);

        // 약통 카드에도 남는다. 채우면 사라지고 다시 먹을 약에 나온다.
        await tap(tester, find.text('약통'));
        expect(find.text('다 드셨어요'), findsOneWidget);
        expect(find.text('곧 떨어져요'), findsNothing);
        await tap(tester, find.bySemanticsLabel('감기약 약 채우기'));
        await tester.enterText(find.byKey(const Key('refill')), '2');
        await tester.pump();
        await tester.tap(find.text('채우기').last);
        await tester.pumpAndSettle();
        expect((m().stock, find.text('다 드셨어요').evaluate().length), (20, 0));
        // 오늘 것은 이미 먹었으니 내일과 모레.
        expect(find.text('12월 24일까지 먹고 끝나요 (2일분)'), findsOneWidget);
        // 채우기를 되돌리면 다시 다 먹은 상태이고, 이미 한 번 물었으니 또 묻지 않는다.
        await tester.tap(find.text('되돌리기'));
        await tester.pumpAndSettle();
        await tester.pump(const Duration(seconds: 7));
        await tester.pumpAndSettle();
        expect((m().stock, find.text('다 드셨어요').evaluate().length, find.text(ask).evaluate().length), (0, 1, 0));

        // 옮기기: 지난 약으로 가고 되돌릴 수 있다.
        await tap(tester, find.bySemanticsLabel('감기약 지난 약으로 옮기기'));
        expect(find.text('감기약 지난 약으로 옮겼어요'), findsOneWidget);
        expect((store.data.pastMeds.single.name, find.text('지난 약 1개').evaluate().length), ('감기약', 1));
      });
    }

    testWidgets('안내에서 바로 옮기거나 채울 수 있다', (tester) async {
      final store = await start(tester, names: []);
      await addFinite(store);
      await tester.pumpAndSettle();
      await tap(tester, find.bySemanticsLabel('감기약 복용'));
      await tester.pump(const Duration(seconds: 6));
      await tester.pumpAndSettle();
      await tester.tap(find.text('약 채우기').last);
      await tester.pumpAndSettle();
      expect(find.text('새로 받은 양'), findsOneWidget);
      await tester.enterText(find.byKey(const Key('refill')), '3');
      await tester.pump();
      await tester.tap(find.text('채우기').last);
      await tester.pumpAndSettle();
      expect((store.data.meds.single.stock, store.data.finishedMeds.length, store.data.doneAsked.length), (30, 0, 0));
      await tester.pump(const Duration(seconds: 6));
      await tester.pumpAndSettle();

      // 다음 날들에 다 먹으면 다시 묻고, 거기서 옮길 수 있다.
      for (final day in ['2026-12-23', '2026-12-24', '2026-12-25']) {
        await store.take(day, Dose(store.data.meds.single, Slot.morning, null), time: '09:00');
      }
      await tester.pump(const Duration(seconds: 6));
      await tester.pumpAndSettle();
      expect(find.text(ask), findsOneWidget);
      await tester.tap(find.widgetWithText(WideButton, '지난 약으로 옮기기'));
      await tester.pumpAndSettle();
      expect(find.text('감기약 지난 약으로 옮겼어요'), findsOneWidget);
      expect((store.data.pastMeds.length, store.data.activeMeds.length), (1, 0));
    });

    testWidgets('알림의 "모두 먹었어요"로 마지막을 먹었으면 다음에 앱을 열 때 묻는다', (tester) async {
      final repo = await memoryRepo();
      DateTime now() => at(today, '09:12');
      final first = await Store.open(repo, FakeAlarms(), clock: now);
      await first.finishOnboarding();
      await addFinite(first);
      await applyAlarmAction(repo, actionTakeAll, (day: today, slot: Slot.morning), now());
      final store = await Store.open(repo, FakeAlarms(), clock: now);
      tester.view
        ..physicalSize = const Size(1080, 2280)
        ..devicePixelRatio = 3;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(MeditoryApp(store: store));
      await tester.pumpAndSettle();
      expect(find.text(ask), findsOneWidget);
      await tester.tap(find.text('나중에'));
      await tester.pumpAndSettle();
      expect((store.data.doneAsked.length, find.text('다 드셨어요').evaluate().length), (1, 1));
    });
  });

  group('설정의 약 시간 알림', () {
    Future<Store> open(WidgetTester tester, {bool alarm = true, bool allowed = true, bool exact = true}) async {
      final store = await start(tester, big: true, width: 320, names: ['비타민D'], exact: exact);
      (store.alarms as FakeAlarms).ok = allowed;
      if (!alarm) await store.setAlarm(false);
      await store.refresh();
      await tester.tap(find.text('설정'));
      await tester.pumpAndSettle();
      await tester.scrollUntilVisible(find.text('잠금 화면에 약 이름 숨기기'), 200, scrollable: find.byType(Scrollable).first);
      await tester.pumpAndSettle();
      // 알림 줄은 하나, 스위치도 하나(크게 보기, 약 이름 숨기기, 앱 잠금과 합쳐 넷).
      expect(find.text('약 시간 알림'), findsOneWidget);
      expect(find.text('약 드실 시간에 알려 드려요'), findsOneWidget);
      expect(find.byType(Switch), findsNWidgets(4));
      return store;
    }

    const late = '알림이 늦을 수 있어요', fix = '제시간에 울리게 하기', off = '폰 설정에서 알림이 꺼져 있어요';
    void shows(List<String> texts, {List<String> not = const []}) {
      for (final t in texts) {
        expect(find.text(t), findsOneWidget);
      }
      for (final t in not) {
        expect(find.text(t), findsNothing);
      }
    }

    testWidgets('권한이 다 있으면 안내가 없다', (tester) async {
      await open(tester);
      shows([], not: [late, fix, off]);
    });

    testWidgets('알람 및 리마인더 권한이 없으면 늦을 수 있다고 알리고 폰 설정으로 보낸다', (tester) async {
      final store = await open(tester, exact: false);
      shows([late, fix], not: [off]);
      await tester.tap(find.text(fix));
      await tester.pumpAndSettle();
      expect((store.alarms as FakeAlarms).exactAsked, 1);
    });

    testWidgets('알림을 끄면 안내를 숨기고, 다시 켜면 보인다', (tester) async {
      final store = await open(tester, alarm: false, exact: false);
      shows([], not: [late, fix, off]);
      await tester.ensureVisible(find.text('약 시간 알림'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('약 시간 알림'));
      await tester.pumpAndSettle();
      expect(store.data.alarm, isTrue);
      shows([late, fix], not: [off]);
    });

    testWidgets('폰의 알림 권한이 꺼져 있으면 그 안내만 보인다', (tester) async {
      await open(tester, allowed: false, exact: false);
      shows([off, '켜러 가기'], not: [late, fix]);
    });
  });

  testWidgets('알림을 껐거나 폰에서 거절했으면 첫 약을 담아도 제시간 안내 창을 띄우지 않는다', (tester) async {
    for (final denied in [true, false]) {
      final store = await start(tester, names: [], exact: false);
      final alarms = store.alarms as FakeAlarms;
      if (denied) {
        alarms.ok = false;
      } else {
        await store.setAlarm(false);
      }
      await store.refresh();
      await tester.pumpAndSettle();
      await tester.tap(find.text('+ 첫 약 담기'));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField).first, '비타민D');
      await tester.tap(find.text('아침'));
      await tester.pump();
      await typeStock(tester);
      await tester.tap(find.text('저장하기'));
      await tester.pumpAndSettle();
      await done(tester);
      expect(find.text('비타민D'), findsOneWidget);
      expect(find.text('나중에 할게요'), findsNothing);
      expect((store.data.askedExact, alarms.exactAsked), (false, 0));
      await tester.pump(const Duration(seconds: 4));
      await tester.pumpAndSettle();
    }
  });

  group('앱 정보', () {
    final opened = <Uri>[];
    var canOpen = true;
    setUp(() {
      final real = openOutside;
      opened.clear();
      canOpen = true;
      openOutside = (uri) async {
        opened.add(uri);
        return canOpen;
      };
      addTearDown(() => openOutside = real);
    });
    Future<void> tap(WidgetTester tester, String text) async {
      await tester.scrollUntilVisible(find.text(text), 200, scrollable: find.byType(Scrollable).first);
      await tester.pumpAndSettle();
      await tester.tap(find.text(text));
      await tester.pumpAndSettle();
    }

    testWidgets('처리방침은 브라우저로, 문의는 메일 앱으로 연다. 메일 앱이 없으면 주소를 복사한다', (tester) async {
      await start(tester, big: true, width: 320, names: []);
      await tester.tap(find.text('설정'));
      await tester.pumpAndSettle();
      await tap(tester, '개인정보 처리방침');
      await tap(tester, '문의하기');
      expect(opened.map((u) => '$u'), [
        privacyUrl,
        'mailto:jtytkfkd19@gmail.com?subject=%EB%A9%94%EB%94%94%ED%86%A0%EB%A6%AC%20%EB%AC%B8%EC%9D%98',
      ]);
      expect(privacyUrl, startsWith('https://'));
      expect(find.text('앱 버전'), findsOneWidget);

      canOpen = false;
      String? copied;
      tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(SystemChannels.platform, (call) async {
        if (call.method == 'Clipboard.setData') copied = (call.arguments as Map)['text'] as String?;
        return null;
      });
      await tap(tester, '문의하기');
      expect(find.text('메일 앱을 열 수 없어요'), findsOneWidget);
      await tester.tap(find.text('주소 복사'));
      await tester.pumpAndSettle();
      expect(copied, 'jtytkfkd19@gmail.com');
      expect(find.text('메일 앱을 열 수 없어요'), findsNothing);
    });

    testWidgets('처리방침 주소가 비어 있으면 줄을 숨기고, 있으면 보인다. 브라우저를 못 열면 안내한다', (tester) async {
      final store = await Store.open(await memoryRepo(), FakeAlarms(), clock: () => at(today, '09:12'));
      await store.setBig(true);
      Widget page(String privacy) => StoreScope(
        store: store,
        child: MaterialApp(
          theme: appTheme(),
          home: Scaffold(body: SettingsPage(privacy: privacy)),
        ),
      );
      await tester.pumpWidget(page(''));
      await tester.scrollUntilVisible(find.text('앱 버전'), 200, scrollable: find.byType(Scrollable).first);
      expect(find.text('문의하기'), findsOneWidget);
      expect(find.text('개인정보 처리방침'), findsNothing);

      await tester.pumpWidget(page('https://example.com/privacy'));
      await tap(tester, '개인정보 처리방침');
      expect(opened.single, Uri.parse('https://example.com/privacy'));

      canOpen = false;
      await tap(tester, '개인정보 처리방침');
      expect(find.text('인터넷 브라우저를 열 수 없어요'), findsOneWidget);
      await tester.pump(const Duration(seconds: 4));
      await tester.pumpAndSettle();
    });
  });

  for (final (big, scale) in [(false, 1.0), (true, 1.0), (true, 1.6)]) {
    testWidgets('좁은 화면(폭 320)에서도 날짜가 안 잘린다: 크게 보기 $big, 폰 글씨 $scale배', (tester) async {
      await start(tester, big: big, scale: scale, width: 320, names: ['비타민D']);
      void whole(String text) {
        final p = tester.renderObject<RenderParagraph>(
          find.descendant(of: find.text(text), matching: find.byType(RichText)),
        );
        expect((p.didExceedMaxLines, p.maxLines), (false, null));
      }

      expect(find.text('오늘의 약'), findsOneWidget);
      whole('12월 22일 화요일');
      await tester.tap(find.text('기록'));
      await tester.pumpAndSettle();
      whole('복용 기록');
      whole('2026년 12월');
      await tester.tap(find.bySemanticsLabel('지난달'));
      await tester.pumpAndSettle();
      whole('2026년 11월');
      await tester.tap(find.bySemanticsLabel('다음 달'));
      await tester.pumpAndSettle();
      expect(tester.getSize(find.bySemanticsLabel('다음 달')), const Size(48, 48));
      await tester.ensureVisible(find.text('22'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('22'));
      await tester.pumpAndSettle();
      whole('2026년 12월 22일 화요일');
    });
  }

  // 넘치면 Flutter가 오류를 내므로, 모든 탭을 열어 보는 것만으로 잘림을 잡는다.
  for (final (big, scale) in [(false, 1.0), (true, 1.0), (false, 1.6), (true, 1.6), (true, 2.0)]) {
    testWidgets('긴 이름이 안 잘린다: 크게 보기 $big, 폰 글씨 $scale배', (tester) async {
      final store = await start(tester, big: big, scale: scale, names: [longName, '비타민D'], exact: false);
      void nameIsWhole() {
        final p = tester.renderObject<RenderParagraph>(
          find.descendant(of: find.text(longName).first, matching: find.byType(RichText)),
        );
        expect(p.didExceedMaxLines, isFalse);
        expect(p.maxLines, isNull);
      }

      // 글씨가 아주 크면 머리글이 길어져 약 줄이 화면 아래에 있다.
      await tester.scrollUntilVisible(find.text(longName), 100, scrollable: find.byType(Scrollable).first);
      await tester.pumpAndSettle();
      nameIsWhole();
      await tester.ensureVisible(find.text('복용').first);
      await tester.pumpAndSettle();
      await tester.tap(find.text('복용').first);
      await tester.pumpAndSettle();
      nameIsWhole();
      await tester.pump(const Duration(seconds: 6)); // 안내가 버튼을 가리지 않게 사라진 뒤에
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.text('먹었어요').first);
      await tester.pumpAndSettle();
      await tester.tap(find.text('먹었어요').first);
      await tester.pumpAndSettle();
      expect(find.text('먹은 기록을 지울까요?'), findsOneWidget);
      await tester.ensureVisible(find.text('그대로 두기'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('그대로 두기'));
      await tester.pumpAndSettle();
      await tester.pump(const Duration(seconds: 4)); // 안내가 사라질 때까지
      await tester.pumpAndSettle();
      for (final tab in ['기록', '약통', '설정']) {
        await tester.tap(find.text(tab));
        await tester.pumpAndSettle();
        if (tab == '기록') {
          await tester.ensureVisible(find.text('22'));
          await tester.pumpAndSettle();
          await tester.tap(find.text('22'));
          await tester.pumpAndSettle();
        }
        if (tab == '약통') {
          nameIsWhole();
          await tester.tap(find.text(longName));
          await tester.pumpAndSettle();
          await unfold(tester);
          await tester.drag(find.byType(SingleChildScrollView).last, const Offset(0, -900));
          await tester.pumpAndSettle();
          await tester.pageBack2();
        }
        await tester.drag(find.byType(ListView), const Offset(0, -900));
        await tester.pumpAndSettle();
      }
      expect(find.text('제시간에 울리게 하기'), findsOneWidget); // 설정의 알림 줄 아래 안내
      expect(store.data.doses(today).where((d) => d.taken), hasLength(1));
    });
  }
}

extension on WidgetTester {
  Future<void> pageBack2() async {
    await binding.handlePopRoute();
    await pumpAndSettle();
  }
}
