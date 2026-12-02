import 'dart:ui' as ui;

import 'package:material_ui/material_ui.dart';

import '../../../app/v3_theme.dart';

/// 격자 위 스포트라이트 (교수님 3주차 피드백).
///
/// 격자 전체에 반투명한 어두운 막을 덮고 살짝 흐리게 한 뒤, 고른 단어 자리([hole])만 구멍을 뚫어
/// 그 칸들이 눈에 띄게 한다. 구멍 둘레에는 버터색 빛 테두리. 다른 단어로 옮기면 구멍이 미끄러져 간다.
/// 터치는 받지 않는다 (아래 칸이 그대로 눌린다). 확대·이동하는 격자 안에 넣어 함께 움직인다.
class GridSpotlight extends StatelessWidget {
  const GridSpotlight({super.key, required this.hole, required this.radius});

  /// 고른 단어 칸들이 들어가는 사각형 (격자 좌표). null 이면 덮지 않는다.
  final Rect? hole;

  /// 구멍 모서리 둥글기.
  final double radius;

  /// 막 색: 짙은 코코아 28%.
  static const shadeColor = Color(0x472B1D14);

  /// 흐림 정도. 주변 글자가 또렷이 읽히도록 아주 살짝만.
  static const blurSigma = 0.4;

  static const duration = Duration(milliseconds: 240);

  @override
  Widget build(BuildContext context) {
    final target = hole;
    return IgnorePointer(
      child: AnimatedOpacity(
        opacity: target == null ? 0 : 1,
        duration: duration,
        child: target == null
            ? const SizedBox.expand()
            : TweenAnimationBuilder<Rect?>(
                tween: RectTween(end: target),
                duration: duration,
                curve: Curves.easeOutCubic,
                builder: (context, rect, _) {
                  final r = rect ?? target;
                  return Stack(
                    fit: StackFit.expand,
                    children: [
                      // 구멍 밖만 흐리게 + 어둡게
                      ClipPath(
                        clipper: _OutsideHole(r, radius),
                        child: BackdropFilter(
                          filter: ui.ImageFilter.blur(sigmaX: blurSigma, sigmaY: blurSigma),
                          child: const ColoredBox(color: shadeColor),
                        ),
                      ),
                      // 구멍 둘레의 빛
                      CustomPaint(key: const ValueKey('grid-spotlight-hole'), painter: _Glow(r, radius)),
                    ],
                  );
                },
              ),
      ),
    );
  }
}

/// 전체에서 구멍(둥근 사각형)을 뺀 모양.
class _OutsideHole extends CustomClipper<Path> {
  _OutsideHole(this.hole, this.radius);

  final Rect hole;
  final double radius;

  @override
  Path getClip(Size size) => Path()
    ..fillType = PathFillType.evenOdd
    ..addRect(Offset.zero & size)
    ..addRRect(RRect.fromRectAndRadius(hole, Radius.circular(radius)));

  @override
  bool shouldReclip(_OutsideHole old) => old.hole != hole || old.radius != radius;
}

class _Glow extends CustomPainter {
  _Glow(this.hole, this.radius);

  final Rect hole;
  final double radius;

  @override
  void paint(Canvas canvas, Size size) {
    final rrect = RRect.fromRectAndRadius(hole, Radius.circular(radius));
    canvas.drawRRect(
      rrect.inflate(1.5),
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 5
        ..color = V3Colors.butter.withValues(alpha: 0.55)
        ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 4),
    );
    canvas.drawRRect(
      rrect,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2
        ..color = V3Colors.butter,
    );
  }

  @override
  bool shouldRepaint(_Glow old) => old.hole != hole || old.radius != radius;
}
