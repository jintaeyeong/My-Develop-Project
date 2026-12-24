import 'dart:math' as math;

import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import 'store.dart';
import 'theme.dart';

void showToast(BuildContext context, String message, [Undo? undo]) => toaster(context)(message, undo);

typedef Toaster = void Function(String message, Undo? undo, {VoidCallback? onEditTime});

/// 5초 동안 보이는 안내를 띄우는 함수. 새 안내가 뜨면 앞의 것을 바꾼다.
/// [undo]가 있으면 [되돌리기]가, onEditTime이 있으면 그 왼쪽에 [시간 수정]이 붙는다.
/// 저장하는 사이에 약 줄이 사라져도 안내를 띄울 수 있게 미리 잡아 둔다.
Toaster toaster(BuildContext context) {
  final messenger = ScaffoldMessenger.of(context), s = Sz.of(context);
  // 화면 낭독기를 쓰는 동안은 버튼을 누를 시간이 모자라지 않게 저절로 닫지 않는다.
  final keep = MediaQuery.accessibleNavigationOf(context);
  const buttonColor = Color(0xFFF6CF94);
  return (message, undo, {onEditTime}) => messenger
    ..removeCurrentSnackBar()
    ..showSnackBar(
      SnackBar(
        duration: const Duration(seconds: 5),
        persist: keep && (undo != null || onEditTime != null),
        behavior: SnackBarBehavior.floating,
        backgroundColor: C.text,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
        padding: const EdgeInsets.fromLTRB(16, 4, 8, 4),
        // 좁으면 글과 버튼이 두 줄로 나뉜다.
        content: Wrap(
          alignment: WrapAlignment.spaceBetween,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            ConstrainedBox(
              constraints: const BoxConstraints(minHeight: 48),
              child: Align(
                alignment: Alignment.centerLeft,
                widthFactor: 1,
                child: Text(message, style: ts(s.button, color: Colors.white)),
              ),
            ),
            Wrap(
              alignment: WrapAlignment.end,
              children: [
                if (onEditTime != null)
                  TextTap(
                    '시간 수정',
                    color: buttonColor,
                    weight: bold,
                    onTap: () {
                      messenger.hideCurrentSnackBar();
                      onEditTime();
                    },
                  ),
                if (undo != null)
                  TextTap(
                    '되돌리기',
                    color: buttonColor,
                    weight: bold,
                    onTap: () {
                      messenger.hideCurrentSnackBar();
                      undo();
                    },
                  ),
              ],
            ),
          ],
        ),
      ),
    );
}

/// 누르는 곳은 언제나 48 이상. 보이는 모양은 [child] 크기 그대로.
class Tap extends StatelessWidget {
  const Tap({super.key, required this.onTap, required this.child, this.label, this.selected, this.min = 48});
  final VoidCallback onTap;
  final Widget child;
  final String? label;
  final bool? selected;
  final double min;

  @override
  Widget build(BuildContext context) => Semantics(
    container: true, // 옆의 글과 한 덩어리로 읽히지 않게
    button: true,
    label: label,
    selected: selected,
    excludeSemantics: label != null,
    onTap: label == null ? null : onTap,
    child: GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: onTap,
      child: ConstrainedBox(
        constraints: BoxConstraints(minWidth: min, minHeight: min),
        child: Center(widthFactor: 1, heightFactor: 1, child: child),
      ),
    ),
  );
}

/// 알약 모양 버튼(복용).
class PillButton extends StatelessWidget {
  const PillButton(this.text, {super.key, required this.onTap, this.label});
  final String text;

  /// 화면 읽기용. 어느 약의 버튼인지 알려 준다.
  final String? label;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final s = Sz.of(context);
    return Tap(
      label: label,
      onTap: onTap,
      child: Container(
        constraints: BoxConstraints(minHeight: s.buttonHeight),
        padding: EdgeInsets.symmetric(horizontal: s.big ? 20 : 14, vertical: 4),
        decoration: BoxDecoration(
          color: C.acorn,
          borderRadius: BorderRadius.circular(99),
          boxShadow: const [BoxShadow(color: C.acornDark, offset: Offset(0, 2))],
        ),
        child: Center(
          widthFactor: 1,
          heightFactor: 1,
          child: Text(
            text,
            style: ts(s.button, color: Colors.white, weight: bold),
          ),
        ),
      ),
    );
  }
}

/// 글씨만 있는 버튼.
class TextTap extends StatelessWidget {
  const TextTap(
    this.text, {
    super.key,
    required this.onTap,
    this.label,
    this.color = C.sub,
    this.size,
    this.weight = FontWeight.w500,
  });
  final String text;
  final String? label;
  final VoidCallback onTap;
  final Color color;
  final double? size;
  final FontWeight weight;

  @override
  Widget build(BuildContext context) => Tap(
    label: label,
    onTap: onTap,
    child: Padding(
      padding: const EdgeInsets.symmetric(horizontal: 8),
      child: Text(
        text,
        style: ts(size ?? Sz.of(context).button, color: color, weight: weight),
      ),
    ),
  );
}

/// 넓은 버튼(저장하기, 모두 먹었어요).
class WideButton extends StatelessWidget {
  const WideButton(
    this.text, {
    super.key,
    required this.onTap,
    this.dim = false,
    this.height = 54,
    this.size,
    this.color = C.acorn,
  });
  final String text;
  final VoidCallback onTap;
  final bool dim;
  final double height;
  final double? size;
  final Color color;

  @override
  Widget build(BuildContext context) => Tap(
    onTap: onTap,
    child: Container(
      width: double.infinity,
      constraints: BoxConstraints(minHeight: height),
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
      decoration: BoxDecoration(
        color: dim ? const Color(0xFFDDBDA4) : color,
        borderRadius: BorderRadius.circular(height / 3),
        boxShadow: dim ? null : [BoxShadow(color: Color.lerp(color, Colors.black, .28)!, offset: const Offset(0, 3))],
      ),
      child: Center(
        heightFactor: 1,
        child: Text(
          text,
          textAlign: TextAlign.center,
          style: ts(size ?? (Sz.of(context).big ? 20 : 17), color: Colors.white, weight: bold),
        ),
      ),
    ),
  );
}

/// 갈색 머리글 오른쪽의 알약 모양 버튼(오늘의 "비상약 복용", 약통의 "지난 약").
class HeaderButton extends StatelessWidget {
  const HeaderButton(
    this.text, {
    super.key,
    required this.label,
    required this.icon,
    required this.color,
    required this.fill,
    required this.onTap,
  });
  final String text, label;
  final Widget icon;
  final Color color, fill;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final s = Sz.of(context);
    return Tap(
      label: label,
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.only(left: 6),
        child: Container(
          constraints: BoxConstraints(minHeight: s.big ? 38 : 34),
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
          decoration: BoxDecoration(color: fill, borderRadius: BorderRadius.circular(99)),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              icon,
              const SizedBox(width: 4),
              Text(
                text,
                style: ts(s.big ? 16 : 13, color: color, weight: bold),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// 흰 카드. 아래에 얇은 그림자 3.
class SoftCard extends StatelessWidget {
  const SoftCard({
    super.key,
    required this.child,
    this.padding = const EdgeInsets.all(14),
    this.radius = 18,
    this.color = Colors.white,
  });
  final Widget child;
  final EdgeInsets padding;
  final double radius;
  final Color color;

  @override
  Widget build(BuildContext context) => Container(
    padding: padding,
    decoration: BoxDecoration(
      color: color,
      borderRadius: BorderRadius.circular(radius),
      boxShadow: const [BoxShadow(color: C.line, offset: Offset(0, 3))],
    ),
    child: child,
  );
}

class SectionTitle extends StatelessWidget {
  const SectionTitle(this.text, {super.key, this.note});
  final String text;
  final String? note;

  @override
  Widget build(BuildContext context) {
    final s = Sz.of(context);
    return Padding(
      padding: const EdgeInsets.only(top: 14, bottom: 8),
      child: Text.rich(
        TextSpan(
          children: [
            TextSpan(
              text: text,
              style: ts(s.section, weight: bold),
            ),
            if (note != null)
              TextSpan(
                text: '  $note',
                style: ts(s.big ? 16 : 13, color: C.sub),
              ),
          ],
        ),
      ),
    );
  }
}

/// 민트 동그라미 안의 다람쥐.
class Squirrel extends StatelessWidget {
  const Squirrel(this.name, {super.key, required this.size, required this.label});
  final String name, label;
  final double size;

  @override
  Widget build(BuildContext context) => ClipOval(
    child: ColoredBox(
      color: C.mint,
      child: Image.asset(
        'assets/images/$name.jpg',
        width: size,
        height: size,
        fit: BoxFit.cover,
        semanticLabel: label,
        gaplessPlayback: true,
      ),
    ),
  );
}

class PillIcon extends StatelessWidget {
  const PillIcon({super.key, this.color = C.acorn, this.size = 20});
  final Color color;
  final double size;

  @override
  Widget build(BuildContext context) => CustomPaint(size: Size.square(size), painter: _PillPainter(color));
}

class _PillPainter extends CustomPainter {
  const _PillPainter(this.color);
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final k = size.width / 24;
    final p = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2 * k
      ..strokeCap = StrokeCap.round;
    canvas
      ..translate(size.width / 2, size.height / 2)
      ..rotate(-math.pi / 4)
      ..drawRRect(
        RRect.fromRectAndRadius(
          Rect.fromCenter(center: Offset.zero, width: 24 * k, height: 9.9 * k),
          Radius.circular(5 * k),
        ),
        p,
      )
      ..drawLine(Offset(0, -4.9 * k), Offset(0, 4.9 * k), p);
  }

  @override
  bool shouldRepaint(_PillPainter old) => old.color != color;
}

/// 약 줄 앞의 동그란 알약 그림.
class PillBadge extends StatelessWidget {
  const PillBadge({super.key, this.done = false, this.supplement = false});
  final bool done;

  /// 영양제는 올리브색 잎으로 구분한다.
  final bool supplement;

  @override
  Widget build(BuildContext context) => Container(
    width: 38,
    height: 38,
    decoration: BoxDecoration(
      shape: BoxShape.circle,
      color: supplement ? C.oliveSoft : (done ? C.kernel : C.orangeSoft),
    ),
    child: Center(
      child: supplement
          ? const Icon(Icons.eco_outlined, size: 22, color: C.olive)
          : PillIcon(color: done ? C.chestnut : C.acorn),
    ),
  );
}

/// 앱에서 쓰는 스위치. 설정과 약 추가에서 같은 모양으로 쓴다.
class AppSwitch extends StatelessWidget {
  const AppSwitch({super.key, required this.value, required this.onChanged});
  final bool value;
  final ValueChanged<bool> onChanged;

  @override
  Widget build(BuildContext context) => Switch(
    value: value,
    onChanged: onChanged,
    activeThumbColor: Colors.white,
    activeTrackColor: C.chestnut,
    inactiveThumbColor: Colors.white,
    inactiveTrackColor: C.faint,
    thumbIcon: const WidgetStatePropertyAll(Icon(null)), // 꺼져 있어도 같은 크기
    trackOutlineColor: const WidgetStatePropertyAll(Colors.transparent),
  );
}

/// 비상약 표시: 손잡이 달린 상자에 더하기.
class KitIcon extends StatelessWidget {
  const KitIcon({super.key, this.color = C.violet, this.size = 20});
  final Color color;
  final double size;

  @override
  Widget build(BuildContext context) => CustomPaint(size: Size.square(size), painter: _KitPainter(color));
}

class _KitPainter extends CustomPainter {
  const _KitPainter(this.color);
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    canvas.scale(size.width / 24);
    final p = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;
    canvas.drawRRect(RRect.fromRectAndRadius(const Rect.fromLTWH(3, 7, 18, 14), const Radius.circular(2)), p);
    canvas.drawPath(
      Path()
        ..moveTo(8, 7)
        ..lineTo(8, 5)
        ..quadraticBezierTo(8, 3, 10, 3)
        ..lineTo(14, 3)
        ..quadraticBezierTo(16, 3, 16, 5)
        ..lineTo(16, 7),
      p,
    );
    canvas.drawLine(const Offset(12, 11), const Offset(12, 17), p);
    canvas.drawLine(const Offset(9, 14), const Offset(15, 14), p);
  }

  @override
  bool shouldRepaint(_KitPainter old) => old.color != color;
}

/// 비상약 줄 앞의 동그란 그림.
class KitBadge extends StatelessWidget {
  const KitBadge({super.key});

  @override
  Widget build(BuildContext context) => Container(
    width: 38,
    height: 38,
    decoration: const BoxDecoration(shape: BoxShape.circle, color: C.violetSoft),
    child: const Center(child: KitIcon()),
  );
}

class Paw extends StatelessWidget {
  const Paw({super.key, this.on = true, this.size = 20});
  final bool on;
  final double size;

  @override
  Widget build(BuildContext context) =>
      CustomPaint(size: Size.square(size), painter: _PawPainter(on ? C.acorn : const Color(0xFFE9DCC8)));
}

class _PawPainter extends CustomPainter {
  const _PawPainter(this.color);
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final p = Paint()..color = color;
    canvas.scale(size.width / 24);
    canvas.drawOval(Rect.fromCenter(center: const Offset(12, 16), width: 11.2, height: 9.6), p);
    canvas.drawCircle(const Offset(4.8, 10.5), 2.3, p);
    canvas.drawCircle(const Offset(9.3, 6), 2.5, p);
    canvas.drawCircle(const Offset(14.7, 6), 2.5, p);
    canvas.drawCircle(const Offset(19.2, 10.5), 2.3, p);
  }

  @override
  bool shouldRepaint(_PawPainter old) => old.color != color;
}

class Acorn extends StatelessWidget {
  const Acorn({super.key, this.size = 23, this.on = true});
  final double size;
  final bool on;

  @override
  Widget build(BuildContext context) => Opacity(
    opacity: on ? 1 : .28,
    child: CustomPaint(size: Size.square(size), painter: const _AcornPainter()),
  );
}

class _AcornPainter extends CustomPainter {
  const _AcornPainter();

  @override
  void paint(Canvas canvas, Size size) {
    canvas.scale(size.width / 24);
    canvas.drawPath(
      Path()
        ..moveTo(5, 10.5)
        ..lineTo(19, 10.5)
        ..cubicTo(19, 16.5, 16, 20.5, 12, 22.5)
        ..cubicTo(8, 20.5, 5, 16.5, 5, 10.5),
      Paint()..color = const Color(0xFFE2A25C),
    );
    canvas.drawPath(
      Path()
        ..moveTo(3.5, 10.5)
        ..cubicTo(3.5, 6, 7, 4, 12, 4)
        ..cubicTo(17, 4, 20.5, 6, 20.5, 10.5)
        ..cubicTo(20.5, 11.5, 19.8, 12, 18.9, 12)
        ..lineTo(5.1, 12)
        ..cubicTo(4.2, 12, 3.5, 11.5, 3.5, 10.5),
      Paint()..color = C.chestnut,
    );
    canvas.drawLine(
      const Offset(12, 4),
      const Offset(12, 1.6),
      Paint()
        ..color = C.chestnut
        ..strokeWidth = 2
        ..strokeCap = StrokeCap.round,
    );
  }

  @override
  bool shouldRepaint(_AcornPainter old) => false;
}

class Dot extends StatelessWidget {
  const Dot(this.color, {super.key, this.size = 8});
  final Color color;
  final double size;

  @override
  Widget build(BuildContext context) => Container(
    width: size,
    height: size,
    decoration: BoxDecoration(color: color, shape: BoxShape.circle),
  );
}

/// 도토리 모자 머리가 있는 화면 틀. [card]는 머리 아래쪽에 걸쳐 놓인다.
class CapPage extends StatefulWidget {
  const CapPage({
    super.key,
    required this.title,
    this.above,
    this.below,
    this.actions = const [],
    this.longestTitle,
    this.card,
    this.overlap = 36,
    required this.children,
    this.controller,
  });
  final String title;

  /// 제목 위의 작은 글과 아래의 설명.
  final String? above, below;
  final List<Widget> actions;

  /// 제목이 날짜처럼 길이가 바뀔 때, 그중 가장 긴 것. 버튼 자리를 정하는 데 쓴다.
  final String? longestTitle;
  final Widget? card;
  final double overlap;
  final List<Widget> children;
  final ScrollController? controller;

  @override
  State<CapPage> createState() => _CapPageState();
}

class _CapPageState extends State<CapPage> {
  /// 맨 위에서 더 당긴 거리. 그만큼 도토리 모자를 늘여, 위쪽에 크림색 바탕이 드러나지 않게 한다.
  final _pulled = ValueNotifier<double>(0);

  @override
  void dispose() {
    _pulled.dispose();
    super.dispose();
  }

  bool _onScroll(ScrollNotification n) {
    if (n.depth == 0 && n.metrics.axis == Axis.vertical) {
      _pulled.value = math.max(0, n.metrics.minScrollExtent - n.metrics.pixels);
    }
    return false;
  }

  @override
  Widget build(BuildContext context) {
    final CapPage(:title, :above, :below, :actions, :longestTitle, :card, :overlap, :children, :controller) = widget;
    final s = Sz.of(context);
    final top = MediaQuery.paddingOf(context).top;
    final titleStyle = ts(s.title, color: Colors.white, weight: FontWeight.w800);
    final header = Padding(
      padding: EdgeInsets.fromLTRB(20, top + 14, 20, card == null ? 34 : 14),
      child: LayoutBuilder(
        builder: (context, box) {
          // 버튼이 제목 옆에 여유 있게 들어가면 한 줄, 아니면 제목 아랫줄에 둔다. 같은 폰에서 날짜가
          // 바뀔 때마다 버튼이 오르내리지 않게, 가장 긴 제목([longestTitle])의 너비로 판단한다.
          var titleWidth = 0.0;
          if (longestTitle != null) {
            final painter = TextPainter(
              text: TextSpan(text: longestTitle, style: titleStyle),
              textDirection: TextDirection.ltr,
              textScaler: MediaQuery.textScalerOf(context),
              maxLines: 1,
            )..layout();
            titleWidth = math.min(painter.width, box.maxWidth);
            painter.dispose();
          }
          return Wrap(
            alignment: WrapAlignment.spaceBetween,
            crossAxisAlignment: WrapCrossAlignment.center,
            spacing: 12,
            runSpacing: 2,
            children: [
              ConstrainedBox(
                constraints: BoxConstraints(minWidth: titleWidth, maxWidth: box.maxWidth),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    if (above != null)
                      Text(
                        above,
                        style: ts(s.big ? 18 : 15, color: C.kernel, weight: FontWeight.w600),
                      ),
                    Semantics(header: true, child: Text(title, style: titleStyle)),
                    if (below != null) Text(below, style: ts(s.big ? 16 : 13, color: C.kernel)),
                  ],
                ),
              ),
              if (actions.isNotEmpty) Wrap(crossAxisAlignment: WrapCrossAlignment.center, children: actions),
            ],
          );
        },
      ),
    );
    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: SystemUiOverlayStyle.light,
      child: Stack(
        children: [
          NotificationListener<ScrollNotification>(
            onNotification: _onScroll,
            child: ListView(
              controller: controller,
              padding: const EdgeInsets.only(bottom: 30),
              children: [
                // 당긴 만큼 모자만 위로 늘인다. 무늬는 화면 위쪽에 붙어 있어 끊기거나 튀지 않고,
                // 제목과 버튼, 걸친 카드는 모양 그대로 내용과 함께 내려온다.
                ValueListenableBuilder<double>(
                  valueListenable: _pulled,
                  builder: (context, pulled, _) => _Overlap(
                    overlap: card == null ? 0 : overlap,
                    stretch: pulled,
                    children: [
                      const CustomPaint(key: Key('cap'), painter: _CapPainter()),
                      header,
                      Padding(padding: const EdgeInsets.symmetric(horizontal: 20), child: card),
                    ],
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 20),
                  child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: children),
                ),
              ],
            ),
          ),
          // 내려서 볼 때도 시계와 배터리가 또렷하게. 머리글과 같은 무늬를 덧댄다.
          Positioned(
            top: 0,
            left: 0,
            right: 0,
            height: top,
            child: const CustomPaint(painter: _CapPainter(rounded: false)),
          ),
        ],
      ),
    );
  }
}

/// 도토리 모자: 밤색 바탕에 은은한 격자무늬. 무늬는 왼쪽 끝부터 오른쪽 끝까지 고르게 깔린다.
class _CapPainter extends CustomPainter {
  const _CapPainter({this.rounded = true});

  /// 아래쪽을 둥글게 자를지. 상태 표시줄 뒤에 덧대는 띠는 자르지 않는다.
  final bool rounded;

  @override
  void paint(Canvas canvas, Size size) {
    if (rounded) {
      final r = Radius.elliptical(size.width / 2, 26);
      canvas.clipRRect(RRect.fromRectAndCorners(Offset.zero & size, bottomLeft: r, bottomRight: r));
    } else {
      canvas.clipRect(Offset.zero & size);
    }
    canvas.drawRect(Offset.zero & size, Paint()..color = C.chestnut);
    // 글자가 또렷하게 읽히도록 아주 옅게 긋는다.
    final p = Paint()
      ..color = const Color(0x14FFFFFF)
      ..strokeWidth = 2;
    // 줄의 자리는 높이와 상관없이 같아야, 덧댄 띠와 머리글의 무늬가 이어진다.
    const step = 22 * math.sqrt2;
    final h = size.height;
    for (var x = -(h / step).ceil() * step; x < size.width + h; x += step) {
      canvas.drawLine(Offset(x, 0), Offset(x + h, h), p);
      canvas.drawLine(Offset(x, 0), Offset(x - h, h), p);
    }
  }

  @override
  bool shouldRepaint(_CapPainter old) => old.rounded != rounded;
}

/// 자식 셋: 배경, 머리글, 카드. 배경은 카드 위쪽 [overlap]만큼까지 내려오고, 위로 [stretch]만큼 더 늘어난다.
class _Overlap extends MultiChildRenderObjectWidget {
  const _Overlap({required this.overlap, this.stretch = 0, required super.children});
  final double overlap, stretch;

  @override
  RenderObject createRenderObject(BuildContext context) => _RenderOverlap(overlap, stretch);
  @override
  void updateRenderObject(BuildContext context, _RenderOverlap r) => r
    ..overlap = overlap
    ..stretch = stretch;
}

class _OverlapData extends ContainerBoxParentData<RenderBox> {}

class _RenderOverlap extends RenderBox
    with ContainerRenderObjectMixin<RenderBox, _OverlapData>, RenderBoxContainerDefaultsMixin<RenderBox, _OverlapData> {
  _RenderOverlap(this._overlap, this._stretch);
  double _overlap, _stretch;
  set stretch(double v) {
    if (v == _stretch) return;
    _stretch = v;
    markNeedsLayout();
  }

  set overlap(double v) {
    if (v == _overlap) return;
    _overlap = v;
    markNeedsLayout();
  }

  @override
  void setupParentData(RenderBox child) {
    if (child.parentData is! _OverlapData) child.parentData = _OverlapData();
  }

  @override
  void performLayout() {
    final w = constraints.maxWidth;
    final bg = firstChild!, title = childAfter(bg)!, card = childAfter(title)!;
    title.layout(BoxConstraints.tightFor(width: w), parentUsesSize: true);
    card.layout(BoxConstraints.tightFor(width: w), parentUsesSize: true);
    bg.layout(BoxConstraints.tight(Size(w, title.size.height + _overlap + _stretch)));
    (bg.parentData! as _OverlapData).offset = Offset(0, -_stretch);
    (card.parentData! as _OverlapData).offset = Offset(0, title.size.height);
    size = Size(w, title.size.height + card.size.height);
  }

  @override
  void paint(PaintingContext context, Offset offset) => defaultPaint(context, offset);
  @override
  bool hitTestChildren(BoxHitTestResult result, {required Offset position}) =>
      defaultHitTestChildren(result, position: position);
}

/// 확인 창. 진한 버튼은 안전한 쪽([keep], 기본은 "그대로 두기")이다. [yes]를 골랐을 때만 true.
/// [act]면 사용자가 스스로 시작했고 되돌릴 수 있는 일이라, [yes]를 진한 버튼으로 두고 빨간색을 쓰지 않는다.
Future<bool> askBefore(
  BuildContext context, {
  required String title,
  String? name,
  required String message,
  required String yes,
  String keep = '그대로 두기',
  bool act = false,
}) async {
  final s = Sz.of(context);
  final ok = await showDialog<bool>(
    context: context,
    barrierColor: const Color(0x804A2F1D),
    builder: (context) => Dialog(
      backgroundColor: Colors.white,
      insetPadding: const EdgeInsets.all(20),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
      constraints: BoxConstraints(
        minWidth: s.dialogWidth,
        // 폰 글씨를 키우면 창도 넓힌다.
        maxWidth: s.dialogWidth * MediaQuery.textScalerOf(context).scale(10) / 10,
      ),
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(14, 16, 14, 6),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              title,
              textAlign: TextAlign.center,
              style: ts(s.dialogTitle, weight: bold),
            ),
            const SizedBox(height: 5),
            if (name != null)
              Text(
                name,
                textAlign: TextAlign.center,
                style: ts(s.dialogName, weight: bold),
              ),
            Text(
              message,
              textAlign: TextAlign.center,
              style: ts(s.dialogText, color: C.sub, height: 1.5),
            ),
            const SizedBox(height: 10),
            WideButton(
              act ? yes : keep,
              height: s.big ? 44 : 42,
              size: s.dialogButton,
              onTap: () => Navigator.pop(context, act),
            ),
            // 알리기만 하는 창은 [yes]를 비워 버튼을 하나만 둔다.
            if (yes.isEmpty)
              const SizedBox(height: 10)
            else
              TextTap(
                act ? keep : yes,
                color: act ? C.sub : C.red,
                weight: act ? FontWeight.w500 : bold,
                size: s.dialogButton - 1,
                onTap: () => Navigator.pop(context, !act),
              ),
          ],
        ),
      ),
    ),
  );
  return ok ?? false;
}
