import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

/// 격자 위 스포트라이트 (교수님 3주차 피드백).
///
/// 격자 전체에 반투명한 어두운 막을 덮고, 고른 단어 자리([hole])만 비워 그 칸들이 눈에 띄게 한다.
/// 다른 단어로 옮기면 비운 자리가 미끄러져 간다.
/// 고른 단어와 어두운 곳의 경계는 선 없이 칸 크기에 맞춰 넓게 번지게 해, 조명처럼 서서히 어두워진다
/// (교수님 5주차 피드백: 사각형 경계를 블러로 자연스럽게. 12/07 노란 테두리 선은 경계를 다시 또렷하게 해서 뺐다).
/// 터치는 받지 않는다 (아래 칸이 그대로 눌린다). 확대·이동하는 격자 안에 넣어 함께 움직인다.
class GridSpotlight extends StatelessWidget {
  const GridSpotlight({super.key, required this.hole, required this.radius, required this.cell});

  /// 고른 단어 칸들이 들어가는 사각형 (격자 좌표). null 이면 덮지 않는다.
  final Rect? hole;

  /// 비운 자리 모서리 둥글기.
  final double radius;

  /// 칸 한 변 길이. 경계가 번지는 폭을 칸 크기에 맞춘다.
  final double cell;

  /// 막 색: 짙은 코코아 28%.
  static const shadeColor = Color(0x472B1D14);

  /// 막의 바깥(격자 둘레) 경계가 번지는 정도 (블러 시그마).
  static const edgeSigma = 4.0;

  /// 막의 바깥 경계를 격자 안쪽으로 이만큼 들인다. 격자 둘레의 빈 곳이 좁아도(초급은 2px) 번짐이
  /// 잘리지 않고 격자 가장자리에서 자연스럽게 사라지게 한다.
  static const outerInset = 4.0;

  /// 고른 단어 경계가 번지는 정도: 칸 한 변의 비율. 대략 그 두 배(칸의 1/4쯤) 거리에 걸쳐 서서히 어두워진다.
  static const holeSigmaRatio = 0.15;

  /// 번짐이 고른 단어 칸 안까지 어둡게 하지 않도록, 비운 자리를 시그마의 이 배수만큼 넓힌다.
  static const holeOutsetRatio = 1.5;

  static const duration = Duration(milliseconds: 240);

  /// 고른 단어 경계의 블러 시그마. 칸이 작은 큰 퍼즐에서도 바깥 경계([edgeSigma])보다 좁아지지 않게 한다.
  static double holeSigmaFor(double cell) => math.max(edgeSigma, cell * holeSigmaRatio);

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
                builder: (context, rect, _) => CustomPaint(
                  key: const ValueKey('grid-spotlight-shade'),
                  painter: SpotlightShade(rect ?? target, radius, holeSigmaFor(cell)),
                  size: Size.infinite,
                ),
              ),
      ),
    );
  }
}

/// 어두운 막: 격자(조금 안쪽)를 칠한 뒤, 고른 단어 자리를 흐린 지우개로 지운다.
/// 바깥 경계와 비운 자리 경계가 따로 번져서, 비운 자리 쪽은 칸 크기에 맞춰 넓게 서서히 밝아진다.
class SpotlightShade extends CustomPainter {
  SpotlightShade(this.hole, this.radius, this.holeSigma);

  final Rect hole;
  final double radius;
  final double holeSigma;

  @override
  void paint(Canvas canvas, Size size) {
    final bounds = Offset.zero & size;
    canvas.saveLayer(bounds, Paint());
    canvas.drawRect(
      bounds.deflate(GridSpotlight.outerInset),
      Paint()
        ..color = GridSpotlight.shadeColor
        ..maskFilter = const MaskFilter.blur(BlurStyle.normal, GridSpotlight.edgeSigma),
    );
    final outset = holeSigma * GridSpotlight.holeOutsetRatio;
    canvas.drawRRect(
      RRect.fromRectAndRadius(hole.inflate(outset), Radius.circular(radius + outset)),
      Paint()
        ..blendMode = BlendMode.dstOut
        ..maskFilter = MaskFilter.blur(BlurStyle.normal, holeSigma),
    );
    canvas.restore();
  }

  @override
  bool shouldRepaint(SpotlightShade old) => old.hole != hole || old.radius != radius || old.holeSigma != holeSigma;
}
