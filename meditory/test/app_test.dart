import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:meditory/app.dart';
import 'package:meditory/links.dart';
import 'package:meditory/model.dart';
import 'package:meditory/settings_page.dart';
import 'package:meditory/store.dart';
import 'package:meditory/theme.dart';
import 'package:meditory/widgets.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'helpers.dart';

const longName = '혈압약 (암로디핀베실산염 5mg) 아침에 드시는 하얀 약';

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
  }) async {
    tester.view
      ..physicalSize = Size(width * 3, height * 3)
      ..devicePixelRatio = 3;
    tester.platformDispatcher.textScaleFactorTestValue = scale;
    addTearDown(tester.view.reset);
    addTearDown(tester.platformDispatcher.clearAllTestValues);
    final store = await Store.open(await memoryRepo(), FakeAlarms()..exact = exact, clock: () => at(today, '09:12'));
    await store.setBig(big);
    if (onboarded) await store.finishOnboarding();
    for (final n in names) {
      await store.saveMed(null, name: n, dose: 10, unit: '정', meal: '식후', stock: 300, slots: [Slot.morning]);
    }
    await tester.pumpWidget(MeditoryApp(store: store));
    await tester.pumpAndSettle();
    return store;
  }

  testWidgets('복용 → 지우기 확인 창 → 되돌리기, 안내는 3초 뒤 사라진다', (tester) async {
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
    await tester.pump(const Duration(seconds: 1));
    expect(find.text('되돌리기'), findsOneWidget);
    await tester.pump(const Duration(seconds: 3));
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
    await tester.tap(find.text('저장하기'));
    await tester.pumpAndSettle();
    expect(store.data.activeMeds.single.slots, [Slot.evening]);
    expect(find.text(longName), findsOneWidget);
    expect((store.alarms as FakeAlarms).asked, 0); // 알림 권한은 온보딩에서만 묻는다
  });

  testWidgets('첫 약을 담으면 제시간에 알림을 한 번 권하고, 거절하면 설정에만 남는다', (tester) async {
    final store = await start(tester, names: [], exact: false);
    final alarms = store.alarms as FakeAlarms;
    Future<void> add(String name) async {
      final first = find.text('+ 첫 약 담기');
      await tester.tap(first.evaluate().isNotEmpty ? first : find.byIcon(Icons.add));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField).first, name);
      await tester.tap(find.text('아침'));
      await tester.pump();
      await tester.tap(find.text('저장하기'));
      await tester.pumpAndSettle();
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
        if (f.evaluate().isEmpty) {
          // 목록 위쪽으로 밀려나 그려지지 않은 칸은 다시 내려서 찾는다.
          await tester.drag(find.byType(ListView).first, const Offset(0, 400));
          await tester.pumpAndSettle();
        }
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
      await tester.pump(const Duration(seconds: 4));
      await tester.pumpAndSettle();
      await tester.tap(find.text('저장하기'));
      await tester.pumpAndSettle();
      expect(store.data.meds.single.doseText, '7.5mL');
      expect(find.textContaining('7.5mL'), findsWidgets);
      await tester.pump(const Duration(seconds: 4));
      await tester.pumpAndSettle();

      // 고쳐서 직접 입력: 비어 있으면 안 되고, 앞뒤 공백은 뺀다. 7.5는 안 되는 단위라 1로 맞춘다.
      await tap(find.text('내 약'));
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
      expect(find.text('매일'), findsOneWidget); // 새 약은 일곱 요일 모두
      for (final d in ['화', '목', '토', '일']) {
        await tap(find.bySemanticsLabel('$d요일'));
      }
      expect(find.text('주 3일'), findsOneWidget);
      expect(find.textContaining('남았어요'), findsOneWidget);

      // 하나도 없으면 저장되지 않고 이유를 알려 준다.
      for (final d in ['월', '수', '금']) {
        await tap(find.bySemanticsLabel('$d요일'));
      }
      expect(find.text('골라 주세요'), findsOneWidget);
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
      expect(store.data.meds.single.days, mwf);
      // 약은 있지만 오늘(화)은 쉬는 날.
      expect(find.text('오늘은 드실 약이 없어요'), findsOneWidget);
      expect(find.text('바구니가 비어 있어요'), findsNothing);
      await tester.pump(const Duration(seconds: 4));
      await tester.pumpAndSettle();

      await tester.tap(find.text('내 약'));
      await tester.pumpAndSettle();
      expect(find.text('월·수·금 · 하루 1번 · 아침 · 1정'), findsOneWidget);
      expect(find.text('약 10주 남았어요 · 3월 1일까지'), findsOneWidget);
      expect(find.textContaining('먹는 약'), findsNothing); // 내 약통은 종류로 나누지 않는다

      // 내일(수)은 먹는 날.
      expect(store.data.doses('2026-12-23'), hasLength(1));
    });
  }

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
      // 알림 줄은 하나, 스위치도 하나(크게 보기, 약 이름 숨기기와 합쳐 셋).
      expect(find.text('약 시간 알림'), findsOneWidget);
      expect(find.text('약 드실 시간에 알려 드려요'), findsOneWidget);
      expect(find.byType(Switch), findsNWidgets(3));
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
      await tester.tap(find.text('저장하기'));
      await tester.pumpAndSettle();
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

      nameIsWhole();
      await tester.ensureVisible(find.text('복용').first);
      await tester.pumpAndSettle();
      await tester.tap(find.text('복용').first);
      await tester.pumpAndSettle();
      nameIsWhole();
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
      for (final tab in ['기록', '내 약', '설정']) {
        await tester.tap(find.text(tab));
        await tester.pumpAndSettle();
        if (tab == '기록') {
          await tester.ensureVisible(find.text('22'));
          await tester.pumpAndSettle();
          await tester.tap(find.text('22'));
          await tester.pumpAndSettle();
        }
        if (tab == '내 약') {
          nameIsWhole();
          await tester.tap(find.text(longName));
          await tester.pumpAndSettle();
          await tester.drag(find.byType(ListView), const Offset(0, -900));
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
