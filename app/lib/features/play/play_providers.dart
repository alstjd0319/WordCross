import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../auth/auth_providers.dart';
import '../review/review_reminder.dart' show reviewReminderProvider;
import '../review/study_providers.dart' show myStatsProvider;
import '../wrong_notes/wrong_word.dart';
import 'attempt.dart';
import 'attempt_repository.dart';
import 'play_session.dart';
import 'play_state.dart';
import 'puzzle.dart';
import 'puzzle_repository.dart';

/// main(또는 테스트)에서 실제 구현으로 덮어쓴다.
final puzzleRepositoryProvider = Provider<PuzzleRepository>(
  (ref) => throw UnimplementedError('puzzleRepositoryProvider를 main에서 override 해야 합니다.'),
);

/// main(또는 테스트)에서 실제 구현으로 덮어쓴다.
final attemptRepositoryProvider = Provider<AttemptRepository>(
  (ref) => throw UnimplementedError('attemptRepositoryProvider를 main에서 override 해야 합니다.'),
);

/// Riverpod 3은 실패한 provider를 저절로 다시 시도한다. 저장소가 이미 화면용 [PuzzleFailure]로
/// 바꿔 준 오류(없는 퍼즐, 연결 실패 등)는 다시 시도하지 않고 바로 보여 준다. 화면에 "다시 시도" 버튼이 있다.
Duration? _retryUnlessPuzzleFailure(int retryCount, Object error) {
  if (error is PuzzleFailure || retryCount >= 3) return null;
  return Duration(milliseconds: 200 * (1 << retryCount));
}

/// 공개된 퍼즐 목록. 퍼즐 탭에 머무는 동안 유지하고, 당겨서 새로고침하면 다시 받는다.
/// 로그인한 사용자가 바뀌면 다시 받아서, 로그인이 풀렸을 때의 오류가 다시 로그인한 뒤까지 남지 않는다.
final puzzleListProvider = FutureProvider<List<PuzzleSummary>>(
  (ref) async {
    final repository = ref.watch(puzzleRepositoryProvider);
    final userId = await ref.watch(currentUserProvider.selectAsync((u) => u?.id));
    return userId == null ? const [] : repository.listPuzzles();
  },
  retry: _retryUnlessPuzzleFailure,
);

/// 내 오답 노트. 오답 노트 탭에 머무는 동안 유지하고, 제출하거나 당겨서 새로고침하면 다시 받는다.
final wrongWordsProvider = FutureProvider<List<WrongWord>>(
  (ref) async {
    final repository = ref.watch(attemptRepositoryProvider);
    final userId = await ref.watch(currentUserProvider.selectAsync((u) => u?.id));
    return userId == null ? const [] : repository.wrongWords();
  },
  retry: _retryUnlessPuzzleFailure,
);

/// 퍼즐 id → 퍼즐 틀과 힌트. 화면을 떠나면 버린다.
final puzzleProvider = FutureProvider.autoDispose.family<PuzzleData, String>(
  (ref, puzzleId) => ref.watch(puzzleRepositoryProvider).fetchPuzzle(puzzleId),
  retry: _retryUnlessPuzzleFailure,
);

/// 퍼즐 id → 내 풀이 상태 (퍼즐 목록의 완료·푸는 중 표시). 풀이를 시작하거나 제출하면 다시 받는다.
/// 불러오지 못하면 목록은 표시 없이 그대로 보인다.
final puzzleProgressProvider = FutureProvider<Map<String, PuzzleProgress>>(
  // "푸는 중"인지(시작 후 24시간)는 서버 기준 지금 시각으로 본다. 기기 시계를 바꿔도 서버와 같게.
  (ref) async {
    final records = await ref.watch(myAttemptsProvider.future);
    return PuzzleProgress.fromRecords(records, now: ref.watch(serverNowProvider)());
  },
  retry: _retryUnlessPuzzleFailure,
);

/// 내 풀이 기록 (`attempts` 표). 퍼즐 목록의 완료·푸는 중 표시에 쓴다. 풀이를 시작하거나 제출하면 다시 받는다.
final myAttemptsProvider = FutureProvider<List<AttemptRecord>>(
  (ref) async {
    final repository = ref.watch(attemptRepositoryProvider);
    final userId = await ref.watch(currentUserProvider.selectAsync((u) => u?.id));
    return userId == null ? const [] : repository.myAttempts();
  },
  retry: _retryUnlessPuzzleFailure,
);

/// 이번 실행에서 제출한 풀이의 결과 (풀이 번호 → 결과). 결과 화면이 넘겨받은 값을 잃었을 때 쓴다.
class ResultCache extends Notifier<Map<int, AttemptResult>> {
  @override
  Map<int, AttemptResult> build() => const {};

  void put(int attemptId, AttemptResult result) => state = {...state, attemptId: result};
}

final resultCacheProvider = NotifierProvider<ResultCache, Map<int, AttemptResult>>(ResultCache.new);

/// 지난 풀이의 결과 (끝낸 기록에 finish_attempt 를 다시 부르면 같은 결과). 결과 화면이 넘겨받은 값이 없을 때.
final pastResultProvider = FutureProvider.autoDispose.family<AttemptResult, int>(
  (ref, attemptId) => ref.watch(attemptRepositoryProvider).finish(attemptId),
  retry: _retryUnlessPuzzleFailure,
);

/// 홈의 오늘의 퍼즐 (서버가 날짜마다 고름). 풀이를 시작하거나 제출하면 다시 받는다.
final todayPuzzleProvider = FutureProvider<TodayPuzzle?>(
  (ref) async {
    final repository = ref.watch(attemptRepositoryProvider);
    final userId = await ref.watch(currentUserProvider.selectAsync((u) => u?.id));
    if (userId == null) return null;
    final today = await repository.todayPuzzle();
    _measureServerClock(ref, today.serverNow);
    return today;
  },
  retry: _retryUnlessPuzzleFailure,
);

/// 홈의 연속 학습 일수와 최근 기록. 풀이를 시작하거나 제출하면 다시 받는다.
final myRecordsProvider = FutureProvider<MyRecords>(
  (ref) async {
    final repository = ref.watch(attemptRepositoryProvider);
    final userId = await ref.watch(currentUserProvider.selectAsync((u) => u?.id));
    if (userId == null) return MyRecords.empty;
    final records = await repository.myRecords();
    _measureServerClock(ref, records.serverNow);
    return records;
  },
  retry: _retryUnlessPuzzleFailure,
);

/// 홈 응답(`get_today_puzzle` · `get_my_records`)의 서버 시각으로 서버 시계를 맞춘다.
/// 앱을 켜면 홈이 이 둘을 먼저 받으므로, 퍼즐을 열기 전에도 홈·목록·오답 노트의 시간이 서버 기준이 된다.
void _measureServerClock(Ref ref, DateTime? serverNow) {
  if (serverNow != null) ref.read(serverClockProvider.notifier).measure(serverNow);
}

/// 내 풀이 기록이 바뀜 (풀이 시작·제출): 목록 상태와 홈 값을 다시 받게 한다.
void invalidateMyRecords(Ref ref) {
  ref.invalidate(myAttemptsProvider);
  ref.invalidate(todayPuzzleProvider);
  ref.invalidate(myRecordsProvider);
}

/// 서버 시계 (교수님 5주차 피드백: 에뮬레이터 시간을 바꿔 서버 시간과 다르게 테스트).
///
/// 서버 응답(풀이 중 응답, 홈의 내 기록·오늘의 퍼즐)에 오는 서버 시각(`server_now`)을 받은 순간을 기준점으로 잡고, 그 뒤로는 기기의 단조 시계
/// (스톱워치, 기기 시계를 바꿔도 영향 없음)로 흐른 시간을 더해 지금 서버 시각을 낸다.
/// 서버 시각이 없는 응답(로컬 모드)은 새 풀이를 시작할 때의 서버 시작 시각으로 잡는다 (받은 순간 ≈ 시작 시각).
/// 기준점이 없으면 기기 시계를 쓴다.
/// 풀이 시계, 퍼즐 목록의 "푸는 중"(24시간), 홈의 "오늘·n일 전", 오답 노트의 복습일이 이것을 쓴다.
final serverClockProvider = NotifierProvider<ServerClock, ({DateTime server, Duration at})?>(ServerClock.new);

class ServerClock extends Notifier<({DateTime server, Duration at})?> {
  ServerClock({this.deviceClock = DateTime.now, Stopwatch? stopwatch}) : _watch = stopwatch ?? (Stopwatch()..start());

  /// 기준점이 없을 때 쓰는 기기 시계. 테스트에서 고정한다.
  final DateTime Function() deviceClock;
  final Stopwatch _watch;

  @override
  ({DateTime server, Duration at})? build() => null;

  /// 지금 서버 시각.
  DateTime now() {
    final anchor = state;
    return anchor == null ? deviceClock() : anchor.server.add(_watch.elapsed - anchor.at);
  }

  /// 서버가 방금 정한 시각 [serverNow]를 받았을 때 부른다. 응답이 오가는 시간 때문에 잴 때마다 몇 밀리초씩
  /// 다르므로, 지금 계산과 1초 넘게 다를 때만 기준점을 바꾼다 (그때마다 목록·홈·오답 노트가 다시 계산되지 않게).
  void measure(DateTime serverNow) {
    if (state != null && (now().difference(serverNow)).abs() < const Duration(seconds: 1)) return;
    state = (server: serverNow, at: _watch.elapsed);
  }
}

/// 지금 서버 시각을 내는 함수 ([serverClockProvider]).
/// 기준점이 바뀔 때마다 새 함수를 돌려준다. 같은 메서드 참조(`notifier.now`)는 늘 같은 값으로 보여서,
/// 이것을 watch 하는 퍼즐 목록 상태 등이 다시 계산되지 않기 때문이다.
final serverNowProvider = Provider<DateTime Function()>((ref) {
  ref.watch(serverClockProvider);
  final clock = ref.read(serverClockProvider.notifier);
  return () => clock.now();
});

/// 퍼즐 id → 서버 풀이 기록. 풀이 화면을 열 때 시작하고(진행 중이면 이어 풀고), 화면을 떠나면 버린다.
final attemptProvider = FutureProvider.autoDispose.family<AttemptStart, String>(
  (ref, puzzleId) async {
    final start = await ref.watch(attemptRepositoryProvider).start(puzzleId);
    if (!start.resumed) invalidateMyRecords(ref);
    // 서버 시각이 오면 이어 풀 때도 잰다. 없으면 새로 시작할 때만 시작 시각으로 잰다.
    final serverNow = start.live?.serverNow ?? (start.resumed ? null : start.startedAt);
    if (serverNow != null) ref.read(serverClockProvider.notifier).measure(serverNow);
    return start;
  },
  retry: _retryUnlessPuzzleFailure,
);

/// 퍼즐 id → 풀이 상태. [puzzleProvider]와 [attemptProvider]가 데이터를 받은 뒤에만 읽는다.
final playProvider = NotifierProvider.autoDispose.family<PlayController, PlaySession, String>(PlayController.new);

typedef _PendingCheck = ({Clue clue, String guess, String requestId});

class PlayController extends Notifier<PlaySession> {
  PlayController(this.puzzleId);

  final String puzzleId;

  /// 응답을 받지 못한 확인 요청. 같은 단어·같은 답을 다시 보낼 때 같은 요청 번호를 쓴다.
  _PendingCheck? _pending;

  /// 응답을 못 받은 글자 힌트·정답 공개 (단서 id, 요청 번호). 다시 보낼 때 같은 번호를 써서 두 번 깎이지 않게 한다.
  (int, String)? _pendingReveal;

  /// 응답을 받지 못한 글자 힌트 (단어, 칸 위치, 요청 번호). 같은 칸을 다시 보낼 때 같은 번호를 쓴다.
  ({int clueId, int index, String requestId})? _pendingHint;

  /// 안내의 "다시 시도"를 누르면 할 일.
  Future<void> Function()? _retry;

  @override
  PlaySession build() {
    final puzzle = ref.watch(puzzleProvider(puzzleId)).requireValue;
    final attempt = ref.watch(attemptProvider(puzzleId)).requireValue;
    _pending = null;
    _retry = null;
    final board = PlayState.start(puzzle).applyProgress(attempt.words);
    return PlaySession(
      board: board,
      attemptId: attempt.attemptId,
      live: attempt.live,
      notice: attempt.resumed
          ? PlayNotice(board.doneWordCount == 0 ? '풀던 기록을 이어서 풀어요.' : '이어서 풀어요. 맞힌 단어 ${board.doneWordCount}개를 불러왔어요.')
          : null,
    );
  }

  // ---------------------------------------------------------------------------
  // 격자 입력
  // ---------------------------------------------------------------------------

  /// 격자가 실제로 바뀌면 안내를 지운다.
  void _board(PlayState next) {
    final now = state.board;
    if (identical(next, now)) return;
    // 같은 자리를 고르거나 선택만 풀었으면 안내는 그대로 둔다.
    final onlySelection = next.row == now.row && next.col == now.col && next.dir == now.dir && identical(next.letters, now.letters);
    state = state.copyWith(board: next, notice: onlySelection ? null : () => null);
  }

  void tapCell(int row, int col) => _board(state.board.tapCell(row, col));

  /// 선택 해제 (격자 주변 빈 곳·검은 칸).
  void deselect() => _board(state.board.deselect());
  void typeLetter(String letter) => _board(state.board.typeLetter(letter));
  void backspace() => _board(state.board.backspace());
  void toggleDirection() => _board(state.board.toggleDirection());
  void nextClue() => _board(state.board.nextClue());
  void previousClue() => _board(state.board.previousClue());
  void moveCursor(int dRow, int dCol) => _board(state.board.moveCursor(dRow, dCol));

  /// 힌트를 바꿔 보는 동안에도 안내는 남긴다.
  void cycleHint() => state = state.copyWith(board: state.board.cycleHint());

  // ---------------------------------------------------------------------------
  // 확인·제출
  // ---------------------------------------------------------------------------

  /// 확인: 지금 단어 하나를 서버에서 채점한다.
  Future<void> checkWord() async {
    if (!state.canCheck) return;
    final clue = state.board.currentClue!;
    final guess = state.board.guessFor(clue)!;
    final p = _pending;
    await _sendCheck(
      p != null && p.clue == clue && p.guess == guess ? p : (clue: clue, guess: guess, requestId: newRequestId()),
    );
  }

  Future<void> _sendCheck(_PendingCheck request) async {
    if (state.busy) return;
    _pending = request;
    final attemptId = state.attemptId;
    state = state.copyWith(checking: true, notice: () => null);
    try {
      final r = await ref.read(attemptRepositoryProvider).check(
            attemptId: attemptId,
            clueId: request.clue.id,
            guess: request.guess,
            requestId: request.requestId,
          );
      if (!ref.mounted || state.attemptId != attemptId) return;
      _pending = null;
      final wasDone = state.board.progressOf(request.clue).done;
      final board = state.board.applyCheck(request.clue, r);
      _measure(r.live);
      state = state.copyWith(
        board: board,
        checking: false,
        live: () => r.live,
        notice: () => _checkNotice(r, board, wasDone: wasDone),
        // 틀렸으면 화면이 그 단어 칸을 빨갛게 흔든다 (같은 오답을 다시 내도).
        wrongClueId: r.correct || r.revealed ? null : request.clue.id,
      );
    } on AttemptFailure catch (e) {
      if (!ref.mounted || state.attemptId != attemptId) return;
      // 서버가 받아서 거절한 요청은 다시 보낼 필요가 없다. 닿았는지 모르는 요청만 번호를 남긴다.
      if (e.error != AttemptError.network) _pending = null;
      state = state.copyWith(
        checking: false,
        board: e.error == AttemptError.noTriesLeft ? state.board.applyNoTriesLeft(request.clue) : null,
      );
      _fail(e, retry: () => _sendCheck(request));
    }
  }

  PlayNotice _checkNotice(CheckResult r, PlayState board, {required bool wasDone}) {
    if (r.correct) {
      if (board.remainingWordCount == 0) return const PlayNotice('모든 단어를 맞혔어요! 제출해 주세요.', tone: NoticeTone.success);
      // 다른 기기에서 먼저 맞힌 단어 등 이번에 세지 않은 정답
      if (!r.counted && !wasDone) return const PlayNotice('이미 풀었어요.', tone: NoticeTone.success);
      return PlayNotice('정답이에요! +${r.score}점', tone: NoticeTone.success);
    }
    if (r.revealed) return const PlayNotice('정답을 공개한 단어예요.');
    if (r.triesLeft <= 0) return PlayNotice(AttemptError.noTriesLeft.message, tone: NoticeTone.error);
    if (!r.counted) return const PlayNotice('방금과 같은 답이에요. 횟수는 줄지 않았어요.', tone: NoticeTone.error);
    return PlayNotice('아직 아니에요. 확인이 ${r.triesLeft}번 남았어요.', tone: NoticeTone.error);
  }

  /// 글자 힌트: 지금 고른 칸(노란 칸)의 글자를 채운다. 연결이 끊겨 다시 보낼 때는 같은 요청 번호를 쓴다.
  Future<void> revealLetter() async {
    if (!state.canHint) return;
    final board0 = state.board;
    final clue = board0.currentClue!;
    final index = clue.cells.indexOf((board0.row, board0.col));
    if (index < 0) return;
    final p = _pendingHint;
    final requestId = p != null && p.clueId == clue.id && p.index == index ? p.requestId : newRequestId();
    _pendingHint = (clueId: clue.id, index: index, requestId: requestId);
    final attemptId = state.attemptId;
    state = state.copyWith(checking: true, notice: () => null);
    try {
      final h = await ref
          .read(attemptRepositoryProvider)
          .revealLetter(attemptId: attemptId, clueId: clue.id, requestId: requestId, index: index);
      if (!ref.mounted || state.attemptId != attemptId) return;
      _pendingHint = null;
      // 받은 칸은 잠기므로, 이어서 칠 수 있게 다음 빈칸으로 옮긴다.
      final board = state.board.applyLetterHint(clue, h).skipLocked();
      final left = board.progressOf(clue).hintsLeft;
      _measure(h.live);
      state = state.copyWith(
        board: board,
        checking: false,
        live: () => h.live,
        notice: () => PlayNotice('${h.index + 1}번째 글자는 ${h.letter}예요. 맞히면 −20점 (힌트 $left번 남음)'),
      );
    } on AttemptFailure catch (e) {
      if (!ref.mounted || state.attemptId != attemptId) return;
      if (e.error != AttemptError.network) _pendingHint = null;
      state = state.copyWith(checking: false);
      _fail(e, retry: revealLetter);
    }
  }

  /// 정답 공개: 지금 단어의 정답을 채운다. 그 단어는 0점. 화면이 먼저 확인 창을 띄운다.
  Future<void> revealWord() async {
    if (!state.canReveal) return;
    final clue = state.board.currentClue!;
    final requestId = _pendingReveal?.$1 == clue.id ? _pendingReveal!.$2 : newRequestId();
    _pendingReveal = (clue.id, requestId);
    final attemptId = state.attemptId;
    state = state.copyWith(checking: true, notice: () => null);
    try {
      final word = await ref.read(attemptRepositoryProvider).revealWord(attemptId: attemptId, clueId: clue.id, requestId: requestId);
      if (!ref.mounted || state.attemptId != attemptId) return;
      _pendingReveal = null;
      final board = state.board.applyReveal(clue, word);
      state = state.copyWith(
        board: board,
        checking: false,
        // 정답 공개 응답은 철자만 받으므로 점수는 격자 상태로 계산한다 (공개한 단어는 0점이라 총점은 그대로).
        live: () => null,
        notice: () => PlayNotice('정답은 ${word.toUpperCase()}예요. 이 단어는 0점이고 오답 노트에 들어가요.'),
      );
    } on AttemptFailure catch (e) {
      if (!ref.mounted || state.attemptId != attemptId) return;
      if (e.error != AttemptError.network) _pendingReveal = null;
      state = state.copyWith(checking: false);
      _fail(e, retry: revealWord);
    }
  }

  /// 제출: 퍼즐을 끝낸다. 못 푼 단어가 있으면 화면이 먼저 확인 창을 띄운다.
  /// 결과는 [resultCacheProvider]에도 남겨 결과 화면이 결과 값을 잃어도 다시 받지 않고 보이게 한다.
  Future<void> submit() async {
    if (!state.canSubmit) return;
    final attemptId = state.attemptId;
    state = state.copyWith(submitting: true, notice: () => null);
    try {
      final result = await ref.read(attemptRepositoryProvider).finish(attemptId);
      if (!ref.mounted || state.attemptId != attemptId) return;
      ref.read(resultCacheProvider.notifier).put(attemptId, result);
      state = state.copyWith(submitting: false, result: result);
      ref.invalidate(wrongWordsProvider);
      ref.invalidate(myStatsProvider);
      // 제출하면 오답 노트에 단어가 쌓이니 복습 알림 예약도 다시 계산한다.
      ref.invalidate(reviewReminderProvider);
      invalidateMyRecords(ref);
    } on AttemptFailure catch (e) {
      if (!ref.mounted || state.attemptId != attemptId) return;
      state = state.copyWith(submitting: false);
      _fail(e, retry: submit);
    }
  }

  void _fail(AttemptFailure e, {required Future<void> Function() retry}) {
    switch (e.error) {
      case AttemptError.attemptEnded || AttemptError.puzzleNotFound:
        state = state.copyWith(end: SessionEnd.attemptEnded);
      case AttemptError.notAuthenticated:
        state = state.copyWith(end: SessionEnd.authExpired);
      case AttemptError.network || AttemptError.unknown:
        _retry = retry;
        state = state.copyWith(notice: () => PlayNotice(e.message, tone: NoticeTone.error, canRetry: true));
      case AttemptError.invalidGuess ||
            AttemptError.noTriesLeft ||
            AttemptError.noHintsLeft ||
            AttemptError.nothingToReveal ||
            AttemptError.unavailable ||
            AttemptError.notReady ||
            AttemptError.cardGone:
        state = state.copyWith(notice: () => PlayNotice(e.message, tone: NoticeTone.error));
    }
  }

  Future<void> retry() async => _retry?.call();

  /// 응답의 서버 시각으로 기기 시계 차이를 다시 잰다.
  void _measure(LiveStats? live) {
    final now = live?.serverNow;
    if (now != null) ref.read(serverClockProvider.notifier).measure(now);
  }
}
