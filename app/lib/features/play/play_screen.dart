import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/router.dart';
import '../../app/theme.dart';
import '../../shared/widgets.dart';
import '../auth/login_expired.dart';
import 'attempt.dart';
import 'play_providers.dart';
import 'play_session.dart';
import 'play_state.dart';
import 'puzzle_repository.dart';
import 'result_screen.dart';
import 'widgets/elapsed_clock.dart';
import 'widgets/letter_keyboard.dart';
import 'widgets/zoomable_grid.dart';

/// Figma v3 3-1 퍼즐 풀이. 하단 메뉴 없이 root navigator에 올린다.
///
/// 격자, 칸 선택, 전용 키보드, 힌트(2주차), 확대·이동, 확인·제출, 격자 위 힌트 말풍선(3주차).
/// 제출하면 결과 화면(4주차)으로 간다. 글자 힌트·정답 공개는 4주차라 아직 자리만 있다.
class PlayScreen extends ConsumerWidget {
  const PlayScreen({super.key, required this.puzzleId});

  final String puzzleId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    // 퍼즐 틀과 풀이 기록을 함께 받는다 (supabase/README.md "풀이 흐름").
    final puzzle = ref.watch(puzzleProvider(puzzleId));
    final attempt = ref.watch(attemptProvider(puzzleId));
    ref.listen(puzzleProvider(puzzleId), (_, next) => _onLoad(context, ref, next));
    ref.listen(attemptProvider(puzzleId), (_, next) => _onLoad(context, ref, next));
    return Scaffold(
      backgroundColor: V3Colors.cream,
      body: SafeArea(
        child: switch ((puzzle, attempt)) {
          (AsyncData(), AsyncData()) => _PlayView(puzzleId: puzzleId),
          (AsyncError(:final error), _) || (_, AsyncError(:final error)) => _LoadError(
              message: error is PuzzleFailure ? error.message : '퍼즐을 불러오지 못했어요.',
              onRetry: () {
                if (puzzle.hasError) ref.invalidate(puzzleProvider(puzzleId));
                if (attempt.hasError) ref.invalidate(attemptProvider(puzzleId));
              },
            ),
          _ => const Center(child: CircularProgressIndicator(color: V3Colors.peach)),
        },
      ),
    );
  }
}

void _onLoad(BuildContext context, WidgetRef ref, AsyncValue<Object?> value) {
  if (value.error case PuzzleFailure(loginExpired: true)) expireLogin(context, ref);
}

/// 실제 키보드에서 누른 알파벳. 맥·PC 입력 소스가 한글이면 Q 키가 'ㅂ'으로 들어오므로,
/// 글자가 A~Z가 아니면 눌린 키의 위치(physical key)로 알파벳을 정한다.
String? letterFromKeyEvent(KeyEvent event) {
  final ch = event.character;
  if (ch != null && RegExp(r'^[a-zA-Z]$').hasMatch(ch)) return ch.toUpperCase();
  // USB HID 키 코드: A(0x04) ~ Z(0x1D)
  final usage = event.physicalKey.usbHidUsage;
  const keyA = 0x00070004, keyZ = 0x0007001d;
  if (usage < keyA || usage > keyZ) return null;
  if (HardwareKeyboard.instance.isControlPressed ||
      HardwareKeyboard.instance.isMetaPressed ||
      HardwareKeyboard.instance.isAltPressed) {
    return null; // Cmd+C 같은 단축키는 글자로 넣지 않는다
  }
  return String.fromCharCode('A'.codeUnitAt(0) + usage - keyA);
}

void _close(BuildContext context) => context.canPop() ? context.pop() : context.go(Routes.puzzles);

/// 풀다가 나갈 때 한 번 묻는다 (교수님 3주차 피드백). 아직 아무 글자도 없거나, 이미 끝난 풀이면 바로 나간다.
Future<void> _confirmLeave(BuildContext context, PlaySession session) async {
  final board = session.board;
  final typed = board.letters.keys.where((cell) => !board.locked.contains(cell)).length;
  final finished = session.result != null || session.end != null;
  if (finished || board.letters.isEmpty) {
    _close(context);
    return;
  }
  // 시간이 지나면 처음부터 다시라는 것을 나가기 전에 알린다 (교수님 12/08 피드백).
  final saved = '맞힌 단어와 받은 힌트는 저장돼요.\n시작하고 ${attemptLifetime.inHours}시간 안에 이어 풀 수 있어요.';
  final leave = await showV3Dialog<bool>(
    context,
    title: '그만 풀까요?',
    // 서버에는 맞힌 단어·받은 글자 힌트·정답 공개·확인 횟수가 남고, 확인하지 않은 글자만 사라진다.
    message: typed > 0
        ? '$saved\n확인하지 않은 글자는 사라져요.'
        : saved,
    cancelLabel: '계속 풀기',
    confirmLabel: '나가기',
    confirmValue: true,
  );
  if (leave == true && context.mounted) _close(context);
}

class _PlayView extends ConsumerWidget {
  const _PlayView({required this.puzzleId});

  final String puzzleId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final session = ref.watch(playProvider(puzzleId));
    final state = session.board;
    final play = ref.read(playProvider(puzzleId).notifier);
    ref.listen(playProvider(puzzleId), (prev, next) {
      if (prev?.result == null && next.result != null) _showResult(context, state, next.attemptId, next.result!);
      if (prev?.end == null && next.end != null) _onEnd(context, ref, next.end!);
    });

    return PopScope(
      // 안드로이드 뒤로 가기도 닫기 버튼처럼 먼저 묻는다.
      canPop: false,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) _confirmLeave(context, ref.read(playProvider(puzzleId)));
      },
      child: Focus(
        autofocus: true,
        onKeyEvent: (node, event) => _onKey(event, play),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              _Header(
                session: session,
                attempt: ref.watch(attemptProvider(puzzleId)).value,
                serverNow: ref.watch(serverNowProvider),
                onClose: () => _confirmLeave(context, session),
                onSubmit: session.canSubmit ? () => _submit(context, state, play) : null,
              ),
              const SizedBox(height: 10),
              // 격자 + 힌트 말풍선 + 아래 줄(이전·다음 단어, 안내, 확대).
              // 확대하면 고른 단어가 화면 가운데로 따라온다. 확인 결과 같은 안내는 아래 줄의 안내 문구 자리에 보인다.
              Expanded(
                child: ZoomableGrid(
                  state: state,
                  onTapCell: play.tapCell,
                  onCycleHint: play.cycleHint,
                  onPrevious: play.previousClue,
                  onNext: play.nextClue,
                  notice: session.notice,
                  onRetry: play.retry,
                  wrongTick: session.wrongTick,
                  wrongClueId: session.wrongClueId,
                  onDeselect: play.deselect,
                  // 진행 게이지: 제목줄과 격자 사이 빈 곳의 가운데 (교수님 5주차 피드백)
                  topBar: ProgressGauge(done: state.doneWordCount, total: state.puzzle.clues.length),
                  topBarHeight: ProgressGauge.height,
                ),
              ),
              const SizedBox(height: 10),
              _ActionRow(
                checking: session.checking,
                onCheck: session.canCheck ? play.checkWord : null,
                onHint: session.canHint ? play.revealLetter : null,
                onReveal: session.canReveal ? () => _reveal(context, play) : null,
                // 이 단어에 아직 쓸 수 있는 글자 힌트. 맞혔거나 공개했거나 확인 5번을 다 쓴 단어는 0.
                hintsLeft: switch (state.currentClue) {
                  final clue? => switch (state.progressOf(clue)) {
                      final p when p.done || p.triesLeft <= 0 => 0,
                      final p => p.hintsLeft,
                    },
                  null => 0,
                },
              ),
              const SizedBox(height: 14),
              LetterKeyboard(onLetter: play.typeLetter, onBackspace: play.backspace),
            ],
          ),
        ),
      ),
    );
  }

  /// 정답 공개는 되돌릴 수 없어서 먼저 묻는다.
  Future<void> _reveal(BuildContext context, PlayController play) async {
    final ok = await showV3Dialog<bool>(
      context,
      title: '정답을 볼까요?',
      message: '이 단어는 0점이 되고\n오답 노트에 들어가요.',
      cancelLabel: '계속 풀기',
      confirmLabel: '정답 보기',
      confirmValue: true,
    );
    if (ok == true && context.mounted) await play.revealWord();
  }

  /// 못 푼 단어가 있으면 먼저 확인 창을 띄운다 (기획서 4장).
  Future<void> _submit(BuildContext context, PlayState state, PlayController play) async {
    final remaining = state.remainingWordCount;
    if (remaining > 0) {
      final ok = await showV3Dialog<bool>(
        context,
        title: '아직 $remaining단어 남았어요. 제출할까요?',
        message: '확인하지 않은 단어와\n맞히지 못한 단어는 0점이 돼요.',
        cancelLabel: '계속 풀기',
        confirmLabel: '제출',
        confirmValue: true,
      );
      if (ok != true || !context.mounted) return;
    }
    await play.submit();
  }

  /// 결과 화면으로. 풀이 화면은 닫히고, 결과에서 뒤로 가면 퍼즐 목록으로 간다.
  void _showResult(BuildContext context, PlayState state, int attemptId, AttemptResult r) {
    context.go(
      Routes.resultPath(state.puzzle.id, attemptId: attemptId, submitted: true),
      extra: ResultArgs(puzzleId: state.puzzle.id, level: state.puzzle.level, result: r, justSubmitted: true),
    );
  }

  Future<void> _onEnd(BuildContext context, WidgetRef ref, SessionEnd end) async {
    switch (end) {
      case SessionEnd.authExpired:
        await expireLogin(context, ref);
      case SessionEnd.attemptEnded:
        final restart = await showV3Dialog<bool>(
          context,
          title: '이 풀이는 끝났어요.',
          message: '다른 기기에서 제출했거나, 시작한 지 24시간이 지났어요.',
          cancelLabel: '닫기',
          confirmLabel: '다시 시작',
          confirmValue: true,
          dismissible: false,
        );
        if (!context.mounted) return;
        restart == true ? ref.invalidate(attemptProvider(puzzleId)) : _close(context);
    }
  }

  /// 실제 키보드(에뮬레이터·데스크톱·테스트): 글자, 지우기, 화살표, Tab(다음 단어), 스페이스(방향 바꾸기), Enter(확인).
  KeyEventResult _onKey(KeyEvent event, PlayController play) {
    if (event is KeyUpEvent) return KeyEventResult.ignored;
    final key = event.logicalKey;
    final letter = letterFromKeyEvent(event);
    if (letter != null) {
      play.typeLetter(letter);
    } else if (key == LogicalKeyboardKey.backspace) {
      play.backspace();
    } else if (key == LogicalKeyboardKey.arrowLeft) {
      play.moveCursor(0, -1);
    } else if (key == LogicalKeyboardKey.arrowRight) {
      play.moveCursor(0, 1);
    } else if (key == LogicalKeyboardKey.arrowUp) {
      play.moveCursor(-1, 0);
    } else if (key == LogicalKeyboardKey.arrowDown) {
      play.moveCursor(1, 0);
    } else if (key == LogicalKeyboardKey.tab) {
      HardwareKeyboard.instance.isShiftPressed ? play.previousClue() : play.nextClue();
    } else if (key == LogicalKeyboardKey.space) {
      play.toggleDirection();
    } else if (key == LogicalKeyboardKey.enter || key == LogicalKeyboardKey.numpadEnter) {
      if (event is KeyDownEvent) play.checkWord();
    } else {
      return KeyEventResult.ignored;
    }
    return KeyEventResult.handled;
  }
}

class _Header extends StatelessWidget {
  const _Header({
    required this.session,
    required this.attempt,
    required this.serverNow,
    required this.onClose,
    required this.onSubmit,
  });

  final PlaySession session;
  final AttemptStart? attempt;

  /// 지금 서버 시각 ([serverNowProvider]). 기기 시계를 바꿔도 풀이 시계가 튀지 않는다.
  final DateTime Function() serverNow;
  final VoidCallback onClose;
  final VoidCallback? onSubmit;

  @override
  Widget build(BuildContext context) {
    final state = session.board;
    return Row(
      children: [
        Tooltip(
          message: '닫기',
          child: Container(
            width: 44,
            height: 44,
            decoration: v3Box(radius: 14),
            child: Material(
              type: MaterialType.transparency,
              child: InkWell(
                key: const ValueKey('play-close'),
                borderRadius: BorderRadius.circular(14),
                onTap: onClose,
                child: const Icon(Icons.close, color: V3Colors.cocoa),
              ),
            ),
          ),
        ),
        const SizedBox(width: 12),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              // 좁은 화면·큰 글자에서도 한 줄 (시계 자리를 남기려고 넘치면 줄여 보인다)
              FittedBox(
                fit: BoxFit.scaleDown,
                alignment: Alignment.centerLeft,
                child: Text(state.puzzle.title, style: V3Text.title, maxLines: 1),
              ),
              // 지금까지 점수 (교수님 5주차 피드백: 실시간으로 점수 확인). 맞히면 바로 오른다.
              FittedBox(
                fit: BoxFit.scaleDown,
                alignment: Alignment.centerLeft,
                child: Semantics(
                  label: '지금 점수 ${session.score}점, 만점 ${session.maxScore}점',
                  excludeSemantics: true,
                  child: Text.rich(
                    key: const ValueKey('play-score'),
                    TextSpan(
                      children: [
                        TextSpan(text: '${commaNumber(session.score)}점', style: V3Text.button.copyWith(fontSize: 15)),
                        TextSpan(
                          text: ' / ${commaNumber(session.maxScore)}',
                          style: V3Text.button.copyWith(fontSize: 13, color: V3Colors.faint),
                        ),
                      ],
                    ),
                    maxLines: 1,
                  ),
                ),
              ),
            ],
          ),
        ),
        ElapsedClock(
          // 다시 시작하면(새 기록) 처음부터 센다.
          key: ValueKey(attempt?.attemptId),
          since: attempt?.startedAt,
          clock: serverNow,
        ),
        const SizedBox(width: 6),
        _V3Button(
          key: const ValueKey('play-submit'),
          label: session.submitting ? '제출 중' : '제출',
          color: V3Colors.apricot,
          onPressed: onSubmit,
          width: 64,
        ),
      ],
    );
  }
}

/// 진행 게이지: 끝낸 단어(맞힘·정답 공개) / 전체 단어. 이름표를 붙여 게이지인 것을 알 수 있게 한다 (교수님 5주차 피드백).
/// 복습 카드 화면도 같은 모양으로 쓴다 ([unit] '장').
class ProgressGauge extends StatelessWidget {
  const ProgressGauge({
    super.key,
    required this.done,
    required this.total,
    this.unit = '단어',
    this.gaugeKey = const ValueKey('play-progress'),
  });

  final int done;
  final int total;

  /// 개수 뒤에 붙는 말. 예: 3 / 20 단어
  final String unit;

  /// 게이지 줄의 키 (테스트에서 찾는다).
  final Key gaugeKey;

  /// 차지하는 높이. 격자 위 빈 곳이 이보다 좁으면 격자 위에 따로 자리를 둔다.
  static const height = 22.0;

  /// 이보다 많으면 칸이 너무 좁아 눈금을 그리지 않는다 (지금 퍼즐은 최대 30단어 안팎).
  static const maxTicks = 40;

  /// 눈금 키 (테스트에서 찾는다).
  static const ticksKey = ValueKey('gauge-ticks');

  @override
  Widget build(BuildContext context) {
    final value = total == 0 ? 0.0 : done / total;
    return Semantics(
      label: '진행 $done / $total $unit',
      excludeSemantics: true,
      child: SizedBox(
        key: gaugeKey,
        height: height,
        child: Row(
          children: [
            FittedBox(fit: BoxFit.scaleDown, child: Text('진행', style: V3Text.button.copyWith(fontSize: 13))),
            const SizedBox(width: 8),
            Expanded(
              child: Container(
                height: 12,
                decoration: v3Box(radius: 6, borderWidth: 1.5, shadow: false),
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(6),
                  // 눈금은 막대 전체 폭에 그린다 (찬 부분만이 아니라).
                  child: Stack(
                    fit: StackFit.expand,
                    children: [
                      Align(
                        alignment: Alignment.centerLeft,
                        child: AnimatedFractionallySizedBox(
                          duration: const Duration(milliseconds: 300),
                          curve: Curves.easeOutCubic,
                          widthFactor: value.clamp(0, 1),
                          child: const ColoredBox(color: V3Colors.mint, child: SizedBox.expand()),
                        ),
                      ),
                      // 단어(카드)마다 한 칸: 칸 사이 눈금 (사용자 결정, 12/07)
                      if (total > 1 && total <= maxTicks) CustomPaint(key: ticksKey, painter: GaugeTicks(total)),
                    ],
                  ),
                ),
              ),
            ),
            const SizedBox(width: 8),
            FittedBox(
              fit: BoxFit.scaleDown,
              child: Text('$done / $total $unit', style: V3Text.button.copyWith(fontSize: 13, color: V3Colors.cocoaMuted)),
            ),
          ],
        ),
      ),
    );
  }
}

/// 게이지를 [count]칸으로 나누는 눈금. 테두리와 같은 갈색을 옅게.
class GaugeTicks extends CustomPainter {
  GaugeTicks(this.count);

  final int count;

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = V3Colors.cocoa.withValues(alpha: 0.35)
      ..strokeWidth = 1;
    for (var i = 1; i < count; i++) {
      final x = (size.width * i / count).roundToDouble() + 0.5;
      canvas.drawLine(Offset(x, 0), Offset(x, size.height), paint);
    }
  }

  @override
  bool shouldRepaint(GaugeTicks old) => old.count != count;
}

/// 확인(3주차)과 글자 힌트·정답 공개(4주차, 지금은 자리만).
class _ActionRow extends StatelessWidget {
  const _ActionRow({
    required this.checking,
    required this.onCheck,
    required this.onHint,
    required this.onReveal,
    required this.hintsLeft,
  });

  final bool checking;
  final VoidCallback? onCheck;
  final VoidCallback? onHint;
  final VoidCallback? onReveal;

  /// 지금 단어에 남은 글자 힌트. 버튼 옆 동그라미에 보인다.
  final int hintsLeft;

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        Expanded(
          child: _V3Button(
            key: const ValueKey('play-hint'),
            label: '글자 힌트',
            icon: Icons.lightbulb_outline,
            badge: '$hintsLeft',
            onPressed: onHint,
          ),
        ),
        const SizedBox(width: 8),
        Expanded(
          child: _V3Button(
            key: const ValueKey('play-reveal'),
            label: '정답 공개',
            icon: Icons.visibility_outlined,
            onPressed: onReveal,
          ),
        ),
        const SizedBox(width: 8),
        Expanded(
          child: _V3Button(
            key: const ValueKey('play-check'),
            label: checking ? '확인 중' : '확인',
            color: V3Colors.peach,
            onPressed: onCheck,
          ),
        ),
      ],
    );
  }
}

class _V3Button extends StatelessWidget {
  const _V3Button({
    super.key,
    required this.label,
    required this.onPressed,
    this.icon,
    this.color = V3Colors.paper,
    this.width,
    this.badge,
  });

  final String label;

  /// 글자 오른쪽의 작은 동그라미 숫자 (남은 글자 힌트).
  final String? badge;
  final IconData? icon;
  final Color color;
  final double? width;
  final VoidCallback? onPressed;

  @override
  Widget build(BuildContext context) {
    // 지금 누를 수 없는 버튼은 투명하게 하지 않고, 바탕을 옅게·선과 글자를 보조색으로 바꿔
    // 글자는 또렷하게 읽히면서 누를 수 없다는 것이 보이게 한다.
    final enabled = onPressed != null;
    final fg = enabled ? V3Colors.cocoa : V3Colors.cocoaMuted;
    return Semantics(
      button: true,
      enabled: enabled,
      child: Container(
        width: width,
        height: 44,
        decoration: enabled
            ? v3Box(color: color, radius: 14)
            : v3Box(color: Color.lerp(color, V3Colors.cream, 0.55)!, radius: 14, borderColor: V3Colors.cocoaMuted, shadow: false),
        child: Material(
          type: MaterialType.transparency,
          child: InkWell(
            borderRadius: BorderRadius.circular(14),
            onTap: onPressed,
            child: Center(
              child: FittedBox(
                fit: BoxFit.scaleDown,
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 8),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      if (icon != null) ...[Icon(icon, size: 18, color: fg), const SizedBox(width: 4)],
                      Text(label, style: V3Text.button.copyWith(color: fg)),
                      if (badge != null) ...[
                        const SizedBox(width: 4),
                        Container(
                          width: 18,
                          height: 18,
                          alignment: Alignment.center,
                          decoration: BoxDecoration(
                            color: enabled ? V3Colors.butter : V3Colors.cream,
                            shape: BoxShape.circle,
                            border: Border.all(color: fg, width: 1.5),
                          ),
                          child: Text(badge!, style: V3Text.word(10.5, color: fg)),
                        ),
                      ],
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _LoadError extends StatelessWidget {
  const _LoadError({required this.message, required this.onRetry});

  final String message;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(32),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(message, style: V3Text.body, textAlign: TextAlign.center),
            const SizedBox(height: 16),
            Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                SizedBox(width: 120, child: _V3Button(label: '다시 시도', color: V3Colors.peach, onPressed: onRetry)),
                const SizedBox(width: 8),
                SizedBox(width: 120, child: _V3Button(label: '닫기', onPressed: () => _close(context))),
              ],
            ),
          ],
        ),
      ),
    );
  }
}
