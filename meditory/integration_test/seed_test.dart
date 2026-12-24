// 에뮬레이터 확인용: 화면에서 한글로 약을 담는다. 실제 저장소에 남는다.
//   flutter drive --keep-app-running --driver=test_driver/integration_test.dart --target=integration_test/seed_test.dart
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:meditory/main.dart' as app;

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('약 추가', (tester) async {
    await app.main();
    await tester.pumpAndSettle();
    if (find.text('건너뛰기').evaluate().isNotEmpty) {
      for (final t in ['건너뛰기', '이 크기로 할게요', '나중에 할게요']) {
        await tester.tap(find.text(t));
        await tester.pumpAndSettle();
      }
    }
    Future<void> add(String name, List<String> slots) async {
      final first = find.text('+ 첫 약 담기');
      if (first.evaluate().isEmpty) {
        await tester.tap(find.text('내 약'));
        await tester.pumpAndSettle();
      }
      await tester.tap(first.evaluate().isNotEmpty ? first : find.text('+ 평소 먹는 약 추가'));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField).first, name);
      for (final s in slots) {
        await tester.tap(find.text(s));
        await tester.pumpAndSettle();
      }
      final stock = find.descendant(of: find.byKey(const Key('stock')), matching: find.byType(TextField));
      await tester.ensureVisible(stock);
      await tester.enterText(stock, '30');
      FocusManager.instance.primaryFocus?.unfocus();
      await tester.pumpAndSettle();
      await tester.tap(find.text('저장하기'));
      for (var i = 0; i < 50 && find.text('다 했어요').evaluate().isEmpty; i++) {
        await tester.pump(const Duration(milliseconds: 100));
      }
      await tester.tap(find.text('다 했어요'));
      await tester.pumpAndSettle();
      if (find.text('나중에 할게요').evaluate().isNotEmpty) {
        await tester.tap(find.text('나중에 할게요'));
        await tester.pumpAndSettle();
      }
      expect(find.text(name), findsWidgets);
    }

    await add('혈압약 (암로디핀베실산염 5mg) 아침에 드시는 하얀 약', ['아침', '저녁']);
    await add('비타민D', ['점심']);
    await add('마그네슘', ['저녁']);
  });
}
