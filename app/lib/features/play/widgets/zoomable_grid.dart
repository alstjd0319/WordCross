import 'dart:math' as math;

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../../../app/theme.dart';
import '../play_session.dart';
import '../play_state.dart';
import '../puzzle.dart';
import 'grid_spotlight.dart';
import 'hint_bubble.dart';
import 'puzzle_grid.dart';

/// 퍼즐 격자의 확대·이동 (설계서 8장 "모바일에서 큰 격자 보여 주기", 3주차).
///
/// - 두 손가락으로 확대·축소, 한 손가락으로 끌어 이동 ([InteractiveViewer]).
/// - 확대한 상태에서 다른 단어를 고르면(칸을 누르거나 이전·다음 단어, Tab) 그 단어가 화면 가운데로 온다.
///   같은 단어 안에서 글자를 넣어 칸이 움직이면, 지금 칸이 화면 밖으로 나갈 때만 따라간다.
/// - 오른쪽 위 버튼: 전체가 보일 때는 "확대"(지금 단어 쪽으로), 확대했을 때는 "전체 보기".
///   두 손가락 확대가 어려운 사람·에뮬레이터를 위해서도 둔다.
/// 두 번 탭해서 되돌리기는 칸 한 번 탭이 늦게 먹히게 만들어서 쓰지 않는다.
///
/// 지금 단어의 힌트는 격자 위에 말풍선([HintBubble])으로 겹쳐 띄운다. 화면을 처음 열면 닫혀 있어
/// 격자 전체가 보이고, 칸을 누르거나 다른 단어로 옮기면 뜬다. ✕로 닫거나 지금 단어를 맞히면(정답 공개 포함)
/// 닫힌다. 글자를 넣는 동안에는 열림·닫힘이 그대로다.
class ZoomableGrid extends StatefulWidget {
  const ZoomableGrid({
    super.key,
    required this.state,
    required this.onTapCell,
    required this.onCycleHint,
    required this.onPrevious,
    required this.onNext,
    this.notice,
    this.onRetry,
    this.wrongTick = 0,
    this.wrongClueId,
    this.onDeselect,
    this.topBar,
    this.topBarHeight = 0,
  });

  final PlayState state;
  final void Function(int row, int col) onTapCell;
  final VoidCallback onCycleHint;
  final VoidCallback onPrevious;
  final VoidCallback onNext;

  /// 있으면 격자 아래 사용법 안내 대신 보여 준다 (확인 결과, 연결 실패 등).
  final PlayNotice? notice;
  final VoidCallback? onRetry;

  /// 틀릴 때마다 오르는 값과 틀린 단어. 값이 바뀌면 그 단어 칸을 빨갛게 흔들고 휴대폰을 짧게 진동한다.
  final int wrongTick;
  final int? wrongClueId;

  /// 격자 주변 빈 곳이나 검은 칸을 누름: 단어 선택 해제 (docs/changes/word-selection.md).
  final VoidCallback? onDeselect;

  /// 격자 위 빈 곳의 세로 가운데에 놓을 것 (풀이 화면의 진행 게이지). 높이는 [topBarHeight].
  /// 빈 곳이 좁으면(큰 퍼즐·작은 화면) 격자 위에 따로 자리를 만들어 놓는다. 확대하면 격자를 가리지 않게 숨긴다.
  final Widget? topBar;
  final double topBarHeight;

  static const zoomButtonKey = ValueKey('grid-zoom');

  @override
  State<ZoomableGrid> createState() => ZoomableGridState();
}

class ZoomableGridState extends State<ZoomableGrid> with TickerProviderStateMixin {
  final _controller = TransformationController();
  late final AnimationController _anim = AnimationController(vsync: this, duration: const Duration(milliseconds: 250));
  Animation<Matrix4>? _tween;

  /// 틀림 효과 (흔들림 + 빨간 테두리).
  late final AnimationController _shake = AnimationController(vsync: this, duration: const Duration(milliseconds: 900));

  /// 마지막 레이아웃의 화면 크기와 칸 크기. 칸 위치를 계산할 때 쓴다.
  Size _viewport = Size.zero;
  double _cell = 0;

  /// 확대 버튼으로 맞출 칸 크기(논리 픽셀). 손가락으로 누르기 편한 크기.
  static const _comfortableCell = 40.0;

  /// 확대했을 때 칸이 이보다 커지지 않게 한다.
  static const _maxCell = 72.0;

  /// 격자 아래 줄의 높이. 이전·다음 단어 버튼, 안내 두 줄, 확대 버튼이 들어간다.
  static const _captionHeight = 40.0;

  /// 지금 배율 (1 = 전체 보기). 테스트에서도 읽는다.
  double get scale => _controller.value.getMaxScaleOnAxis();
  bool get isZoomed => scale > 1.01;

  @override
  void initState() {
    super.initState();
    _anim.addListener(() {
      if (_tween != null) _controller.value = _tween!.value;
    });
    // 배율이 1을 넘나들 때 버튼 모양을 바꾼다.
    _controller.addListener(_onTransform);
  }

  bool _wasZoomed = false;
  void _onTransform() {
    if (isZoomed != _wasZoomed) setState(() => _wasZoomed = isZoomed);
  }

  @override
  void didUpdateWidget(ZoomableGrid oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.wrongTick != oldWidget.wrongTick) {
      _shake.forward(from: 0);
      HapticFeedback.mediumImpact();
    }
    final before = oldWidget.state, now = widget.state;
    final clue = now.currentClue;
    final clueChanged = before.currentClue != clue;
    if (clueChanged) {
      // 단어를 고르면 말풍선을 띄우고, 선택이 풀리면 닫는다.
      _bubbleOpen = clue != null;
    } else if (clue != null && !before.progressOf(clue).done && now.progressOf(clue).done) {
      // 지금 단어를 맞혔으면 힌트는 더 필요 없다. 격자를 가리지 않게 닫는다.
      _bubbleOpen = false;
    }
    if (!isZoomed) return;
    final cursorMoved = before.row != now.row || before.col != now.col;
    if (clueChanged) {
      WidgetsBinding.instance.addPostFrameCallback((_) => _focusCurrent(center: true));
    } else if (cursorMoved) {
      WidgetsBinding.instance.addPostFrameCallback((_) => _focusCurrent(center: false));
    }
  }

  /// 힌트 말풍선이 떠 있는지. 화면을 처음 열면 닫혀 있다 (칸을 누르면 뜬다).
  bool _bubbleOpen = false;

  void _openBubble() {
    if (!_bubbleOpen) setState(() => _bubbleOpen = true);
  }

  /// 말풍선을 닫은 채 지금 칸을 누르면 방향은 그대로 두고 말풍선만 다시 띄운다.
  void _tapCell(int r, int c) {
    if (widget.state.puzzle.isBlock(r, c)) return _unfocus();
    final reopenOnly = !_bubbleOpen && widget.state.isCursor(r, c);
    _openBubble();
    if (!reopenOnly) widget.onTapCell(r, c);
  }

  /// 빈 곳·검은 칸을 누름: 단어 선택을 풀어 스포트라이트와 말풍선을 끄고 격자 전체를 보여 준다.
  /// 칸을 누르거나 글자를 치면 다시 골라진다.
  void _unfocus() {
    if (widget.state.currentClue == null) return;
    widget.onDeselect?.call();
  }

  /// 지금 단어에서 화면에 보이는 부분. 확대해서 다른 곳으로 끌어가 보이지 않으면 null.
  Rect? _visibleWord() {
    final word = MatrixUtils.transformRect(_controller.value, _wordRect()).intersect(Offset.zero & _viewport);
    return word.width < 1 || word.height < 1 ? null : word;
  }

  @override
  void dispose() {
    _anim.dispose();
    _shake.dispose();
    _controller.dispose();
    super.dispose();
  }

  /// 스포트라이트 구멍: 지금 단어 칸들 (격자 안 좌표). 단어가 없으면 null.
  Rect? _spotlightHole() {
    final clue = widget.state.currentClue;
    if (clue == null || _cell <= 0) return null;
    final (r0, c0) = clue.cells.first;
    final (r1, c1) = clue.cells.last;
    return Rect.fromLTRB(c0 * _cell, r0 * _cell, (c1 + 1) * _cell, (r1 + 1) * _cell);
  }

  /// 방금 틀린 단어의 칸 (효과가 도는 동안만).
  Set<(int, int)> _errorCells() {
    final id = widget.wrongClueId;
    if (id == null || !_shake.isAnimating) return const {};
    for (final c in widget.state.puzzle.clues) {
      if (c.id == id) return c.cells.toSet();
    }
    return const {};
  }

  double get _maxScale => _cell <= 0 ? 3 : math.max(1.5, _maxCell / _cell);

  /// 격자 왼쪽 위 (화면 가운데 정렬이라 남는 여백만큼 밀려 있다).
  Offset get _gridOrigin {
    final p = widget.state.puzzle;
    return Offset((_viewport.width - _cell * p.cols) / 2, (_viewport.height - _cell * p.rows) / 2);
  }

  Rect _cellRect(int r, int c) => _gridOrigin + Offset(c * _cell, r * _cell) & Size.square(_cell);

  /// 지금 단어 전체가 들어가는 사각형. 단어가 없으면 지금 칸.
  Rect _wordRect() {
    final s = widget.state;
    final clue = s.currentClue;
    if (clue == null) return _cellRect(s.row, s.col);
    final (r0, c0) = clue.cells.first;
    final (r1, c1) = clue.cells.last;
    return _cellRect(r0, c0).expandToInclude(_cellRect(r1, c1));
  }

  /// 배율 [s]에서 내용 좌표 [focus]가 화면 가운데에 오는 변환. 격자 밖 빈 곳이 보이지 않게 가장자리에서 멈춘다.
  Matrix4 _matrixCentering(Offset focus, double s) {
    final w = _viewport.width, h = _viewport.height;
    final tx = (w / 2 - s * focus.dx).clamp(w - s * w, 0.0);
    final ty = (h / 2 - s * focus.dy).clamp(h - s * h, 0.0);
    return Matrix4.identity()
      ..translateByDouble(tx, ty, 0, 1)
      ..scaleByDouble(s, s, 1, 1);
  }

  void _animateTo(Matrix4 target) {
    _tween = Matrix4Tween(begin: _controller.value.clone(), end: target).animate(CurvedAnimation(parent: _anim, curve: Curves.easeOutCubic));
    _anim
      ..reset()
      ..forward();
  }

  /// [center]: 단어를 화면 가운데로. 아니면 지금 칸이 화면 밖일 때만 칸 쪽으로 옮긴다.
  void _focusCurrent({required bool center}) {
    if (!mounted || !isZoomed || _cell <= 0) return;
    final s = scale;
    final visible = MatrixUtils.inverseTransformRect(_controller.value, Offset.zero & _viewport);
    final cursor = _cellRect(widget.state.row, widget.state.col);
    if (center) {
      final word = _wordRect();
      // 단어가 화면보다 길면 단어 대신 지금 칸을 가운데로.
      final fits = word.width * s <= _viewport.width && word.height * s <= _viewport.height;
      _animateTo(_matrixCentering(fits ? word.center : cursor.center, s));
    } else if (!visible.contains(cursor.topLeft) || !visible.contains(cursor.bottomRight)) {
      _animateTo(_matrixCentering(cursor.center, s));
    }
  }

  /// 확대 버튼: 지금 단어 쪽으로 손가락 크기만큼 확대. 확대 중이면 전체 보기로.
  void toggleZoom() {
    if (isZoomed) {
      _animateTo(Matrix4.identity());
    } else {
      final target = (_comfortableCell / _cell).clamp(1.5, _maxScale);
      final word = _wordRect();
      final fits = word.width * target <= _viewport.width && word.height * target <= _viewport.height;
      final cursor = _cellRect(widget.state.row, widget.state.col);
      _animateTo(_matrixCentering(fits ? word.center : cursor.center, target));
    }
  }

  @override
  Widget build(BuildContext context) {
    final puzzle = widget.state.puzzle;
    return Column(
      children: [
        Expanded(
          child: LayoutBuilder(
            builder: (context, outer) {
              // 격자 위 빈 곳이 게이지보다 좁으면(큰 퍼즐·작은 화면) 격자 위에 따로 자리를 둔다.
              final bar = widget.topBar;
              final need = widget.topBarHeight + 8;
              final fullCell = PuzzleGrid.cellSizeFor(outer.biggest, puzzle.rows, puzzle.cols);
              final reserve = bar != null && (outer.maxHeight - fullCell * puzzle.rows) / 2 < need;
              final grid = _gridArea(puzzle, overlayBar: reserve ? null : bar);
              if (!reserve) return grid;
              return Column(
                children: [
                  // 예전 게이지 자리(위아래 여백 포함)와 같은 높이라 격자 크기가 줄지 않는다.
                  SizedBox(height: widget.topBarHeight, child: bar),
                  Expanded(child: grid),
                ],
              );
            },
          ),
        ),
        const SizedBox(height: 6),
        // 격자 아래 줄: 이전·다음 단어, 사용법 안내, 확대/전체 보기. 버튼이 격자 칸을 가리지 않게 격자 밖에 둔다.
        // 안내가 길거나 다시 시도 버튼이 나와도 격자 크기가 바뀌지 않게 높이를 고정한다.
        SizedBox(
          height: _captionHeight,
          child: Row(
            children: [
              // 말풍선과 달리 늘 같은 자리라 연달아 누르기 쉽다.
              _RowButton(
                key: const ValueKey('clue-prev'),
                tooltip: '이전 단어',
                icon: Icons.chevron_left,
                onTap: () {
                  _openBubble();
                  widget.onPrevious();
                },
              ),
              const SizedBox(width: 6),
              _RowButton(
                key: const ValueKey('clue-next'),
                tooltip: '다음 단어',
                icon: Icons.chevron_right,
                onTap: () {
                  _openBubble();
                  widget.onNext();
                },
              ),
              const SizedBox(width: 8),
              Expanded(
                child: _Caption(
                  notice: widget.notice,
                  usage: isZoomed ? '끌어서 이동\n단어를 누르면 그 단어로' : '두 손가락으로 확대\n한 번 더 누르면 방향 전환',
                ),
              ),
              if (widget.notice?.canRetry ?? false)
                TextButton(
                  onPressed: widget.onRetry,
                  style: TextButton.styleFrom(
                    minimumSize: const Size(0, 36),
                    padding: const EdgeInsets.symmetric(horizontal: 8),
                    tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                  ),
                  child: const Text('다시 시도'),
                ),
              const SizedBox(width: 8),
              _RowButton(
                key: ZoomableGrid.zoomButtonKey,
                width: 36,
                iconSize: 20,
                tooltip: isZoomed ? '전체 보기' : '확대',
                icon: isZoomed ? Icons.zoom_out_map : Icons.zoom_in,
                onTap: toggleZoom,
              ),
            ],
          ),
        ),
      ],
    );
  }

  /// 격자 자리: 확대·이동하는 격자, 진행 게이지([overlayBar]), 힌트 말풍선.
  Widget _gridArea(PuzzleData puzzle, {Widget? overlayBar}) => LayoutBuilder(
        builder: (context, box) {
          _viewport = box.biggest;
          _cell = PuzzleGrid.cellSizeFor(_viewport, puzzle.rows, puzzle.cols);
          return Stack(
            fit: StackFit.expand,
            children: [
              ClipRect(
                child: InteractiveViewer(
                  transformationController: _controller,
                  minScale: 1,
                  maxScale: _maxScale,
                  // 확대하지 않았을 때 끌어도 격자가 밀리지 않게 한다.
                  panEnabled: isZoomed,
                  onInteractionStart: (_) => _anim.stop(),
                  // 격자 둘레 빈 곳을 누르면 스포트라이트를 끈다 (칸은 각자 눌림을 먼저 받는다).
                  child: GestureDetector(
                    key: const ValueKey('grid-blank'),
                    behavior: HitTestBehavior.opaque,
                    onTap: _unfocus,
                    child: Center(
                      child: SizedBox(
                        width: _cell * puzzle.cols,
                        height: _cell * puzzle.rows,
                        child: Stack(
                          children: [
                            PuzzleGrid(
                              state: widget.state,
                              onTapCell: _tapCell,
                              errorCells: _errorCells(),
                              shake: _shake,
                            ),
                            // 고른 단어만 밝게: 나머지 격자는 어둡게·살짝 흐리게 (격자와 같이 확대·이동한다)
                            Positioned.fill(
                              child: GridSpotlight(hole: _spotlightHole(), radius: _cell * 0.24, cell: _cell),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
              ),
              // 진행 게이지: 격자 위 빈 곳의 세로 가운데, 격자 폭에 맞춰. 확대하면 격자를 가리지 않게 숨긴다.
            if (overlayBar != null)
              Positioned(
                left: _gridOrigin.dx,
                width: _cell * puzzle.cols,
                top: math.max(0, (_gridOrigin.dy - widget.topBarHeight) / 2),
                height: widget.topBarHeight,
                child: IgnorePointer(
                  ignoring: isZoomed,
                  child: AnimatedOpacity(opacity: isZoomed ? 0 : 1, duration: const Duration(milliseconds: 150), child: overlayBar),
                ),
              ),
            // 확대·이동하는 동안에도 말풍선이 단어를 따라간다.
              if (_bubbleOpen && widget.state.currentClue != null)
                AnimatedBuilder(
                  animation: _controller,
                  builder: (context, _) {
                    final word = _visibleWord();
                    if (word == null) return const SizedBox.shrink();
                    return HintBubble(
                      state: widget.state,
                      word: word,
                      onCycleHint: widget.onCycleHint,
                      // ✕로 힌트를 닫으면 단어 선택도 풀어 격자 전체를 보여 준다 (교수님 5주차 피드백).
                      // 어두운 막과 강조만 남아 있으면 아직 고른 상태로 보인다.
                      onClose: () {
                        setState(() => _bubbleOpen = false);
                        _unfocus();
                      },
                    );
                  },
                ),
            ],
          );
        },
      );
}

/// 격자 아래 한 줄: 평소에는 사용법, 안내가 있으면 안내.
class _Caption extends StatelessWidget {
  const _Caption({required this.notice, required this.usage});

  final PlayNotice? notice;
  final String usage;

  @override
  Widget build(BuildContext context) {
    final n = notice;
    if (n == null) return _fit(Text(usage, style: V3Text.caption, textAlign: TextAlign.center, maxLines: 2));
    final color = switch (n.tone) {
      NoticeTone.info => V3Colors.cocoa,
      NoticeTone.success => AppColors.success,
      NoticeTone.error => AppColors.error,
    };
    return Semantics(
      liveRegion: true,
      child: _fit(
        Text(
          n.text,
          key: const ValueKey('play-notice'),
          style: V3Text.caption.copyWith(color: color, fontSize: 14, fontWeight: FontWeight.w600),
          textAlign: TextAlign.center,
          // 안내는 두 줄까지 (교수님 6주차 피드백: 짧고 간결하게)
          maxLines: 2,
        ),
      ),
    );
  }

  /// 주어진 폭에서 줄을 바꾸고, 그래도 높이를 넘으면 조금 줄인다.
  static Widget _fit(Widget text) => LayoutBuilder(
        builder: (context, box) => FittedBox(
          fit: BoxFit.scaleDown,
          child: ConstrainedBox(constraints: BoxConstraints(maxWidth: box.maxWidth), child: text),
        ),
      );
}

/// 격자 아래 줄의 네모 버튼.
class _RowButton extends StatelessWidget {
  const _RowButton({
    super.key,
    required this.tooltip,
    required this.icon,
    required this.onTap,
    this.width = 44,
    this.iconSize = 24,
  });

  final String tooltip;
  final IconData icon;
  final VoidCallback onTap;
  final double width;
  final double iconSize;

  @override
  Widget build(BuildContext context) {
    return Tooltip(
      message: tooltip,
      child: Container(
        width: width,
        height: 36,
        decoration: v3Box(radius: 10, borderWidth: 1.8),
        child: Material(
          type: MaterialType.transparency,
          child: InkWell(
            borderRadius: BorderRadius.circular(10),
            onTap: onTap,
            child: Icon(icon, size: iconSize, color: V3Colors.cocoa),
          ),
        ),
      ),
    );
  }
}
