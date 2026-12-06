import 'attempt.dart';
import 'play_state.dart';
import 'puzzle.dart';

enum NoticeTone { info, success, error }

/// 격자 아래에 잠깐 보여 주는 안내 (맞음·틀림·연결 실패 등). 다음 입력을 하면 사라진다.
class PlayNotice {
  const PlayNotice(this.text, {this.tone = NoticeTone.info, this.canRetry = false});

  final String text;
  final NoticeTone tone;

  /// "다시 시도" 버튼을 함께 보여 준다 (네트워크 실패).
  final bool canRetry;
}

/// 화면 밖의 처리(대화 상자·이동)가 필요한 풀이의 끝.
enum SessionEnd {
  /// 다른 기기에서 제출했거나 24시간이 지나 더 풀 수 없음.
  attemptEnded,

  /// 로그인이 풀림. 로그인 화면으로 보낸다.
  authExpired,
}

/// 풀이 화면 전체 상태: 격자([board])와 서버 풀이 기록의 진행 상황.
class PlaySession {
  const PlaySession({
    required this.board,
    required this.attemptId,
    this.checking = false,
    this.submitting = false,
    this.notice,
    this.result,
    this.end,
    this.wrongTick = 0,
    this.wrongClueId,
    this.live,
  });

  final PlayState board;
  final int attemptId;

  /// 확인 요청을 보내고 응답을 기다리는 중.
  final bool checking;

  /// 제출 요청을 보내고 응답을 기다리는 중.
  final bool submitting;
  final PlayNotice? notice;

  /// 제출이 끝나면 들어온다.
  final AttemptResult? result;
  final SessionEnd? end;

  /// 확인해서 틀릴 때마다 1씩 오른다. 화면은 이 값이 바뀌면 [wrongClueId] 단어 칸을 빨갛게 흔든다.
  final int wrongTick;
  final int? wrongClueId;

  /// 마지막 응답의 실시간 값 (서버만 준다). 없으면 격자 상태로 계산한다.
  final LiveStats? live;

  /// 지금까지 점수 (교수님 5주차 피드백: 실시간으로 점수 확인).
  int get score => live?.totalScore ?? board.totalScore;

  /// 만점 (단어 수 × 100).
  int get maxScore => live?.maxScore ?? board.puzzle.clues.length * 100;

  bool get busy => checking || submitting || result != null || end != null;

  /// 확인은 단어 칸을 다 채워야 누를 수 있다. 맞힌 단어와 5번을 다 쓴 단어는 누를 수 없다.
  bool get canCheck {
    final Clue? clue = board.currentClue;
    if (busy || clue == null) return false;
    final p = board.progressOf(clue);
    return !p.done && p.triesLeft > 0 && board.isWordFilled(clue);
  }

  /// 글자 힌트: 아직 못 푼 단어에 힌트가 남았고, 확인도 남았고, 지금 고른 칸(노란 칸)이 아직 보이지 않을 때.
  /// 힌트는 노란 칸의 글자를 알려 준다. (확인 5번을 다 쓰면 정답 공개만 할 수 있다. 기획서 4장)
  bool get canHint {
    final Clue? clue = board.currentClue;
    if (busy || clue == null) return false;
    final p = board.progressOf(clue);
    return !p.done && p.hintsLeft > 0 && p.triesLeft > 0 && !board.isLocked(board.row, board.col);
  }

  /// 정답 공개: 아직 못 푼 단어면 언제든.
  bool get canReveal {
    final Clue? clue = board.currentClue;
    return !busy && clue != null && !board.progressOf(clue).done;
  }

  bool get canSubmit => !busy;

  PlaySession copyWith({
    PlayState? board,
    bool? checking,
    bool? submitting,
    PlayNotice? Function()? notice,
    AttemptResult? result,
    SessionEnd? end,
    int? wrongClueId,
    LiveStats? Function()? live,
  }) =>
      PlaySession(
        board: board ?? this.board,
        attemptId: attemptId,
        checking: checking ?? this.checking,
        submitting: submitting ?? this.submitting,
        notice: notice == null ? this.notice : notice(),
        result: result ?? this.result,
        end: end ?? this.end,
        wrongTick: wrongClueId == null ? wrongTick : wrongTick + 1,
        wrongClueId: wrongClueId ?? this.wrongClueId,
        live: live == null ? this.live : live(),
      );
}
