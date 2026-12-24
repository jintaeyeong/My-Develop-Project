import 'package:material_ui/material_ui.dart';

import 'store.dart';

/// 설계서의 색 약속.
abstract final class C {
  static const chestnut = Color(0xFF7A4B2C); // 머리, 고른 칸, 하단 탭
  static const lattice = Color(0xFF8D5B39);
  static const acorn = Color(0xFFA9561E); // 누르는 버튼, 발자국
  static const acornDark = Color(0xFF7D3C10);
  static const kernel = Color(0xFFFBE9D0); // 먹은 약, 고른 날
  static const cream = Color(0xFFFBF3E6); // 바탕
  static const mint = Color(0xFFCFF5DC); // 다람쥐 뒤
  static const text = Color(0xFF4A2F1D);
  static const sub = Color(0xFF80604A);
  static const line = Color(0xFFEAD9C0);
  static const orange = Color(0xFFB8600F);
  static const orangeSoft = Color(0xFFFDEBD0);
  static const yellow = Color(0xFFE8A33D);
  static const red = Color(0xFFC9493B);
  static const faint = Color(0xFFC9B59C);
  static const violet = Color(0xFF7A5FB8); // 비상약
  static const violetSoft = Color(0xFFEFE8FA);
  static const olive = Color(0xFF6B7530); // 영양제
  static const oliveSoft = Color(0xFFEEF0D9);
}

/// 크게 보기 크기 표. 화면은 하나이고 이 값만 바뀐다.
class Sz {
  const Sz._({
    required this.big,
    required this.title,
    required this.section,
    required this.name,
    required this.desc,
    required this.button,
    required this.buttonHeight,
    required this.rowHeight,
    required this.nav,
    required this.body,
    required this.card,
    required this.number,
    required this.hero,
    required this.dialogWidth,
    required this.dialogTitle,
    required this.dialogName,
    required this.dialogText,
    required this.dialogButton,
    required this.squirrel,
  });

  final bool big;
  final double title, section, name, desc, button, buttonHeight, rowHeight, nav;
  final double body, card, number, hero;
  final double dialogWidth, dialogTitle, dialogName, dialogText, dialogButton, squirrel;

  static const basic = Sz._(
    big: false,
    title: 24,
    section: 15,
    name: 15,
    desc: 12,
    button: 13,
    buttonHeight: 30,
    rowHeight: 58,
    nav: 11, //
    body: 14,
    card: 16,
    number: 24,
    hero: 21,
    squirrel: 76,
    dialogWidth: 246,
    dialogTitle: 16,
    dialogName: 14,
    dialogText: 12.5,
    dialogButton: 14,
  );
  static const large = Sz._(
    big: true,
    title: 28,
    section: 19,
    name: 20,
    desc: 16,
    button: 17,
    buttonHeight: 40,
    rowHeight: 76,
    nav: 14, //
    body: 18,
    card: 19,
    number: 28,
    hero: 25,
    squirrel: 84,
    dialogWidth: 262,
    dialogTitle: 18,
    dialogName: 17,
    dialogText: 14.5,
    dialogButton: 16,
  );

  static Sz of(BuildContext context) => StoreScope.of(context).data.big ? large : basic;

  /// 폰 글씨까지 키웠으면 기본 크기에서도 버튼을 아랫줄로 내린다.
  static bool stacked(BuildContext context) => of(context).big || MediaQuery.textScalerOf(context).scale(10) > 12.5;
}

/// 줄 높이를 정해 두고 위아래 여백을 고르게 나눈다. 폰마다 글꼴의 높이가 달라도(안드로이드, 아이폰)
/// 글자가 버튼이나 배지 안에서 위로 붙지 않고 세로 한가운데에 온다.
TextStyle ts(double size, {Color color = C.text, FontWeight weight = FontWeight.w400, double? height}) => TextStyle(
  fontSize: size,
  color: color,
  fontWeight: weight,
  height: height ?? 1.35,
  leadingDistribution: TextLeadingDistribution.even,
);

const bold = FontWeight.w700;

ThemeData appTheme() {
  final scheme = ColorScheme.fromSeed(
    seedColor: C.acorn,
    brightness: Brightness.light,
  ).copyWith(primary: C.acorn, onPrimary: Colors.white, surface: C.cream, onSurface: C.text, error: C.red);
  return ThemeData(colorScheme: scheme, scaffoldBackgroundColor: C.cream);
}
