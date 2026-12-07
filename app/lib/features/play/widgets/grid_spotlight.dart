import 'package:material_ui/material_ui.dart';

import '../../../app/v3_theme.dart';

/// 격자 위 스포트라이트 (교수님 3주차 피드백).
///
/// 격자 전체에 반투명한 어두운 막을 덮고, 고른 단어 자리([hole])만 구멍을 뚫어 그 칸들이 눈에 띄게 한다.
/// 구멍 둘레에는 버터색 빛 테두리. 다른 단어로 옮기면 구멍이 미끄러져 간다.
/// 막의 바깥 경계와 구멍 가장자리는 흐리게(블러) 번지게 해서 사각형 경계선이 보이지 않게 한다 (교수님 5주차 피드백).
/// 터치는 받지 않는다 (아래 칸이 그대로 눌린다). 확대·이동하는 격자 안에 넣어 함께 움직인다.
class GridSpotlight extends StatelessWidget {
  const GridSpotlight({super.key, required this.hole, required this.radius});

  /// 고른 단어 칸들이 들어가는 사각형 (격자 좌표). null 이면 덮지 않는다.
  final Rect? hole;

  /// 구멍 모서리 둥글기.
  final double radius;

  /// 막 색: 짙은 코코아 28%.
  static const shadeColor = Color(0x472B1D14);

  /// 막 가장자리가 번지는 정도 (블러 시그마). 대략 이 값의 두 배 거리에 걸쳐 서서히 옅어진다.
  static const edgeSigma = 4.0;

  /// 막의 바깥 경계를 격자 안쪽으로 이만큼 들인다. 격자 둘레의 빈 곳이 좁아도(초급은 2px) 번짐이
  /// 잘리지 않고 격자 가장자리에서 자연스럽게 사라지게 한다.
  static const outerInset = 4.0;

  /// 구멍을 이만큼 넓혀 번짐이 고른 단어 칸을 덮지 않게 한다.
  static const holeOutset = 3.0;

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
                      // 구멍 밖만 어둡게. 바깥 경계와 구멍 가장자리는 번지게.
                      CustomPaint(key: const ValueKey('grid-spotlight-shade'), painter: _Shade(r, radius)),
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

/// 어두운 막: 격자(조금 안쪽)에서 구멍(조금 넓힌 둥근 사각형)을 뺀 모양을 흐리게 칠한다.
class _Shade extends CustomPainter {
  _Shade(this.hole, this.radius);

  final Rect hole;
  final double radius;

  @override
  void paint(Canvas canvas, Size size) {
    final path = Path()
      ..fillType = PathFillType.evenOdd
      ..addRect((Offset.zero & size).deflate(GridSpotlight.outerInset))
      ..addRRect(RRect.fromRectAndRadius(hole.inflate(GridSpotlight.holeOutset), Radius.circular(radius + GridSpotlight.holeOutset)));
    canvas.drawPath(
      path,
      Paint()
        ..color = GridSpotlight.shadeColor
        ..maskFilter = const MaskFilter.blur(BlurStyle.normal, GridSpotlight.edgeSigma),
    );
  }

  @override
  bool shouldRepaint(_Shade old) => old.hole != hole || old.radius != radius;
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
