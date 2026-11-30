import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import '../../../app/v3_theme.dart';
import '../play_state.dart';

/// 퍼즐 격자 (Figma v3 GridCell).
///
/// 칸 상태: 흰 칸, 검은 칸(초콜릿), 지금 단어(살구), 지금 칸(버터), 맞힌 단어(민트, 잠김).
/// 단어를 고르면 그 단어 칸만 밝고 나머지 칸은 살짝 어두워진다 (교수님 3주차 피드백).
/// 확인해서 틀리면 그 단어 칸에 빨간 테두리가 생기며 좌우로 흔들린다([errorCells], [shake]).
/// 글자 힌트로 받은 칸은 라벤더(잠김).
/// 주어진 공간에 격자 전체가 들어가게 칸 크기를 정한다. 확대·이동은 [ZoomableGrid]가 감싸서 한다.
class PuzzleGrid extends StatelessWidget {
  const PuzzleGrid({
    super.key,
    required this.state,
    required this.onTapCell,
    this.errorCells = const {},
    this.shake = kAlwaysDismissedAnimation,
  });

  final PlayState state;
  final void Function(int row, int col) onTapCell;

  /// 방금 틀린 단어의 칸. 비어 있으면 틀림 표시를 하지 않는다.
  final Set<(int, int)> errorCells;

  /// 틀림 효과의 진행(0 → 1). 앞부분에 흔들리고, 빨간 테두리는 끝으로 갈수록 옅어진다.
  final Animation<double> shake;

  /// 고른 단어 밖의 칸을 덮는 그늘.
  static final dimColor = V3Colors.cocoa.withValues(alpha: 0.22);

  static Key cellKey(int row, int col) => ValueKey('cell-$row-$col');

  /// [space] 안에 rows×cols 격자가 다 들어가는 칸 한 변 길이 (정수 픽셀).
  static double cellSizeFor(Size space, int rows, int cols) =>
      math.max(0, math.min(space.width / cols, space.height / rows).floorToDouble());

  @override
  Widget build(BuildContext context) {
    final puzzle = state.puzzle;
    return LayoutBuilder(
      builder: (context, box) {
        final cell = cellSizeFor(box.biggest, puzzle.rows, puzzle.cols);
        return SizedBox(
          width: cell * puzzle.cols,
          height: cell * puzzle.rows,
          child: Column(
            children: [
              for (var r = 0; r < puzzle.rows; r++)
                Row(
                  children: [
                    for (var c = 0; c < puzzle.cols; c++) SizedBox.square(dimension: cell, child: _cell(r, c, cell)),
                  ],
                ),
            ],
          ),
        );
      },
    );
  }

  Widget _cell(int r, int c, double size) {
    final gap = math.max(1.0, size * 0.06);
    final radius = size * 0.2;
    final puzzle = state.puzzle;
    // 단어를 골랐으면 그 단어 밖은 살짝 어둡게.
    final dim = state.currentClue != null && !state.inCurrentWord(r, c);
    final shade = dim
        ? BoxDecoration(color: dimColor, borderRadius: BorderRadius.circular(radius))
        : const BoxDecoration();
    if (puzzle.isBlock(r, c)) {
      return Padding(
        key: cellKey(r, c),
        padding: EdgeInsets.all(gap),
        child: DecoratedBox(
          position: DecorationPosition.foreground,
          decoration: shade,
          child: DecoratedBox(
            decoration: BoxDecoration(color: V3Colors.chocolate, borderRadius: BorderRadius.circular(radius)),
          ),
        ),
      );
    }

    final cursor = state.isCursor(r, c);
    final inWord = state.inCurrentWord(r, c);
    final locked = state.isLocked(r, c);
    final hinted = state.isHinted(r, c);
    final color = cursor
        ? V3Colors.butter
        : hinted
            ? V3Colors.lavender
            : locked
            ? V3Colors.mint
            : (inWord ? V3Colors.apricot : V3Colors.paper);
    final number = puzzle.numberAt(r, c);
    final letter = state.letterAt(r, c);

    return Semantics(
      button: true,
      selected: cursor,
      label: '${r + 1}행 ${c + 1}열${letter == null ? ' 빈칸' : ' $letter'}${hinted ? ' 힌트' : locked ? ' 맞힘' : ''}',
      child: GestureDetector(
        key: cellKey(r, c),
        behavior: HitTestBehavior.opaque,
        onTap: () => onTapCell(r, c),
        child: Padding(
          padding: EdgeInsets.all(gap),
          child: _withError(
            (r, c),
            size,
            radius,
            DecoratedBox(
              position: DecorationPosition.foreground,
              decoration: shade,
              child: DecoratedBox(
                decoration: v3Box(
                  color: color,
                  radius: radius,
                  borderWidth: cursor ? 2 : 1.5,
                  shadow: false,
                ),
                child: Stack(
                  children: [
                    if (number != null)
                      Positioned(
                        left: size * 0.09,
                        top: size * 0.06,
                        child: Text('$number', style: V3Text.word(size * 0.27, weight: FontWeight.w700)),
                      ),
                    if (letter != null)
                      Center(
                        child: Padding(
                          padding: EdgeInsets.only(top: size * 0.08),
                          child: Text(letter, style: V3Text.word(size * 0.48)),
                        ),
                      ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  /// 방금 틀린 단어의 칸이면 빨간 테두리를 얹고 좌우로 흔든다. 흔들림은 앞쪽 절반에 끝나고,
  /// 테두리는 끝으로 갈수록 옅어진다.
  Widget _withError((int, int) cell, double size, double radius, Widget child) {
    if (!errorCells.contains(cell)) return child;
    return AnimatedBuilder(
      animation: shake,
      child: child,
      builder: (context, child) {
        final t = shake.value;
        if (t <= 0 || t >= 1) return child!;
        final wiggle = t < 0.5 ? math.sin(t * 2 * math.pi * 4) * (1 - t * 2) * size * 0.08 : 0.0;
        final fade = t < 0.6 ? 1.0 : (1 - t) / 0.4;
        return Transform.translate(
          offset: Offset(wiggle, 0),
          child: DecoratedBox(
            key: const ValueKey('cell-error'),
            position: DecorationPosition.foreground,
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(radius),
              border: Border.all(color: errorRed.withValues(alpha: fade), width: 2.5),
            ),
            child: child,
          ),
        );
      },
    );
  }

  /// 틀린 단어 테두리 색.
  static const errorRed = Color(0xFFE0604F);
}
