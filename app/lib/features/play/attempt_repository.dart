import '../wrong_notes/wrong_word.dart';
import 'attempt.dart';
import 'puzzle_repository.dart';

/// 풀이 RPC가 실패한 까닭. 서버 예외 메시지(`supabase/README.md` 오류 표)와 짝을 이룬다.
enum AttemptError {
  /// 서버에 닿지 못했거나 응답을 받지 못함. 같은 요청 번호로 다시 보내도 된다.
  network('연결을 확인해 주세요.'),
  notAuthenticated('로그인이 풀렸어요. 다시 로그인해 주세요.'),
  puzzleNotFound('퍼즐을 찾을 수 없어요.'),

  /// 없는 기록이거나, 제출했거나, 24시간이 지나 포기 처리된 기록.
  attemptEnded('이 풀이는 끝났어요.'),
  invalidGuess('단어의 칸을 모두 채워 주세요.'),
  noTriesLeft('확인 5번을 다 썼어요. 정답 공개만 할 수 있어요.'),
  noHintsLeft('이 단어의 글자 힌트를 다 썼어요.'),

  /// 단어의 모든 칸이 이미 보임 (교차하는 단어로 채워졌거나 힌트로 받음).
  nothingToReveal('이미 모든 글자가 보여요.'),

  /// 정답을 모르는 로컬 모드에서 글자 힌트·정답 공개를 누름.
  unavailable('로컬 모드에서는 쓸 수 없어요.'),

  /// 서버에 아직 그 함수가 없음 (글자 힌트·정답 공개·오답 노트 RPC가 만들어지기 전).
  notReady('아직 서버에 준비되지 않은 기능이에요.'),

  /// 복습 카드의 단어가 오답 노트에서 빠졌거나 이미 숙달됨 (`not_in_wrong_notes`, `already_mastered`). 그 카드는 넘긴다.
  cardGone('오답 노트에서 빠졌거나 이미 숙달한 단어예요.'),
  unknown('요청을 처리하지 못했어요. 잠시 후 다시 시도해 주세요.');

  const AttemptError(this.message);

  final String message;
}

/// [PuzzleFailure]를 이어받아 불러오기 오류 화면과 자동 재시도 규칙을 그대로 쓴다.
class AttemptFailure extends PuzzleFailure {
  AttemptFailure(this.error) : super(error.message, loginExpired: error == AttemptError.notAuthenticated);

  final AttemptError error;
}

/// 풀이 시작·확인·제출. 채점은 서버가 하고 앱은 정답 철자를 미리 알 수 없다.
/// 모든 함수는 실패하면 [AttemptFailure]를 던진다.
abstract interface class AttemptRepository {
  /// 풀이를 시작한다. 진행 중인 기록이 있으면 그것을 이어 푼다.
  Future<AttemptStart> start(String puzzleId);

  /// 단어 하나를 채점한다. [requestId]가 같으면 서버가 한 번만 처리한다.
  Future<CheckResult> check({
    required int attemptId,
    required int clueId,
    required String guess,
    required String requestId,
  });

  /// 글자 힌트: 아직 보이지 않는 칸 하나의 글자를 받는다 (단어당 2회, 1회 −20점).
  /// [index]는 단어 안의 칸 위치(0부터). 화면은 지금 고른 칸(노란 칸)을 보낸다.
  /// 없으면 서버가 아직 안 보이는 첫 칸을 고른다. 이미 보이는 칸이면 [AttemptError.nothingToReveal].
  /// [requestId]가 같으면 서버가 한 번만 처리한다 (같은 결과를 돌려줌).
  Future<LetterHint> revealLetter({required int attemptId, required int clueId, required String requestId, int? index});

  /// 정답 공개: 단어의 정답 철자를 받는다. 그 단어는 0점이 된다.
  Future<String> revealWord({required int attemptId, required int clueId, required String requestId});

  /// 퍼즐을 끝낸다. 이미 끝낸 기록이면 같은 결과를 돌려준다.
  Future<AttemptResult> finish(int attemptId);

  /// 내 오답 노트. 제출할 때 서버가 틀린·공개한·못 푼 단어를 쌓는다 (기획서 4장).
  Future<List<WrongWord>> wrongWords();

  /// 오답 노트에서 단어 하나를 뺀다 (본인 행만 지울 수 있음). 다시 틀리면 새로 들어간다.
  Future<void> deleteWrongWord(int wordId);

  /// 내 풀이 기록 (`attempts` 표의 본인 행). 퍼즐 목록 상태, 홈의 최근 기록·연속 학습 일수에 쓴다.
  Future<List<AttemptRecord>> myAttempts();

  /// 홈의 오늘의 퍼즐과 내 상태 (`get_today_puzzle`).
  Future<TodayPuzzle> todayPuzzle();

  /// 홈의 연속 학습 일수와 최근 기록 (`get_my_records`).
  Future<MyRecords> myRecords();
}
