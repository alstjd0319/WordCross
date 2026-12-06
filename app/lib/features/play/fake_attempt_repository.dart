import 'dart:math';

import '../home/home_summary.dart';
import '../wrong_notes/wrong_word.dart';
import 'attempt.dart';
import 'attempt_repository.dart';
import 'puzzle.dart';
import 'puzzle_repository.dart';
import 'sample_puzzles.dart';

/// 로컬 모드 정답 비교. 앱에 정답 철자를 넣지 않으려고 샘플 퍼즐은 해시만 가지고 있다.
bool sampleIsCorrect(String puzzleId, int clueId, String guess) =>
    sampleAnswerHashes[puzzleId]?[clueId] == sampleAnswerHash(puzzleId, clueId, guess);

int sampleAnswerHash(String puzzleId, int clueId, String word) =>
    '$puzzleId/$clueId/$word'.codeUnits.fold(7, (h, c) => (h * 31 + c) % 1000000007);

class _Attempt {
  _Attempt(this.id, this.puzzleId, this.lengths) : words = {for (final id in lengths.keys) id: WordProgress(clueId: id)};

  final int id;
  final String puzzleId;

  /// 단서 id → 글자 수
  final Map<int, int> lengths;
  final Map<int, WordProgress> words;
  final startedAt = DateTime.now();
  DateTime? finishedAt;
  final lastGuess = <int, String>{};
  final lastRequest = <int, (String, CheckResult)>{};
  final lastHint = <int, (String, LetterHint)>{};
  AttemptResult? result;
}

/// Supabase 접속 정보가 없을 때(로컬 모드)와 테스트에서 쓰는 풀이 저장소.
/// 서버 함수와 같은 규칙(5번 제한, 같은 오답, 요청 번호, 점수, 이어 풀기)을 메모리 안에서 따른다.
class FakeAttemptRepository implements AttemptRepository {
  FakeAttemptRepository(this._puzzles, {this.isCorrect = sampleIsCorrect, this.answerOf, DateTime Function()? clock})
      : _now = clock ?? DateTime.now;

  final PuzzleRepository _puzzles;
  final bool Function(String puzzleId, int clueId, String guess) isCorrect;

  /// 결과 화면에 보여 줄 못 푼 단어의 철자 (테스트용). 로컬 모드는 앱에 정답이 없어 비워 둔다.
  final String? Function(String puzzleId, int clueId)? answerOf;

  final DateTime Function() _now;

  /// 오답 노트 (단어 → 기록). 서버의 오답 자동 기록과 같은 규칙: 새로 틀리면 1번 상자, 다음 날 복습.
  final _wrong = <String, WrongWord>{};

  @override
  Future<List<WrongWord>> wrongWords() async => _wrong.values.toList();

  @override
  Future<void> deleteWrongWord(int wordId) async => _wrong.removeWhere((_, w) => w.wordId == wordId);

  /// 로컬 복습 카드([FakeStudyRepository])가 상자를 옮긴 오답 노트 단어를 바꿔 넣는다.
  void replaceWrongWord(WrongWord word) {
    for (final e in _wrong.entries) {
      if (e.value.wordId == word.wordId) {
        _wrong[e.key] = word;
        return;
      }
    }
  }

  /// 끝낸 풀이들 (퍼즐 id, 결과). 로컬 통계([FakeStudyRepository])에 쓴다.
  List<(String, AttemptResult)> get finishedResults => [
        for (final a in _attempts.values)
          if (a.result case final r?) (a.puzzleId, r),
      ];

  /// 지금 시각 (테스트에서 고정한 시계).
  DateTime now() => _now();
  final _attempts = <int, _Attempt>{};

  @override
  Future<List<AttemptRecord>> myAttempts() async => [
        for (final a in _attempts.values)
          AttemptRecord(
            puzzleId: a.puzzleId,
            status: a.result == null ? 'in_progress' : 'finished',
            startedAt: a.startedAt,
            finishedAt: a.finishedAt,
            score: a.result?.score ?? 0,
            totalCount: a.words.length,
          ),
      ];

  /// 서버의 오늘의 퍼즐 대신 앱 규칙([pickTodayPuzzle])으로 고른다.
  @override
  Future<TodayPuzzle> todayPuzzle() async {
    final pick = pickTodayPuzzle(await _puzzles.listPuzzles(), _now());
    if (pick == null) return const TodayPuzzle(puzzleId: null);
    final progress = PuzzleProgress.fromRecords(await myAttempts(), now: _now())[pick.id];
    return TodayPuzzle(puzzleId: pick.id, progress: progress ?? PuzzleProgress.none);
  }

  @override
  Future<MyRecords> myRecords() async {
    final done = [for (final a in _attempts.values) if (a.result != null && a.finishedAt != null) a]
      ..sort((x, y) => y.finishedAt!.compareTo(x.finishedAt!));
    return MyRecords(
      streakDays: streakDays(await myAttempts(), _now()),
      recent: [
        for (final a in done.take(5))
          RecentRecord(
            attemptId: a.id,
            puzzleId: a.puzzleId,
            level: levelOfPuzzleId(a.puzzleId),
            score: a.result!.score,
            finishedAt: a.finishedAt!,
          ),
      ],
    );
  }

  @override
  Future<AttemptStart> start(String puzzleId) async {
    for (final a in _attempts.values) {
      if (a.puzzleId == puzzleId && a.result == null) {
        return AttemptStart(attemptId: a.id, resumed: true, words: a.words.values.toList(), startedAt: a.startedAt);
      }
    }
    final puzzle = await _puzzles.fetchPuzzle(puzzleId);
    final a = _Attempt(_attempts.length + 1, puzzleId, {for (final c in puzzle.clues) c.id: c.length});
    _attempts[a.id] = a;
    return AttemptStart(attemptId: a.id, resumed: false, words: a.words.values.toList(), startedAt: a.startedAt);
  }

  static CheckResult _result(WordProgress w, {required bool correct, required bool counted}) => CheckResult(
        correct: correct,
        solved: w.solved,
        revealed: w.revealed,
        tries: w.tries,
        triesLeft: w.triesLeft,
        score: w.score,
        answer: w.answer,
        counted: counted,
      );

  @override
  Future<CheckResult> check({
    required int attemptId,
    required int clueId,
    required String guess,
    required String requestId,
  }) async {
    final a = _attempts[attemptId];
    if (a == null || a.result != null) throw AttemptFailure(AttemptError.attemptEnded);
    final w = a.words[clueId];
    if (w == null) throw AttemptFailure(AttemptError.unknown);

    final last = a.lastRequest[clueId];
    if (last != null && last.$1 == requestId) return last.$2;
    if (w.done) return _result(w, correct: w.solved, counted: false);

    final g = guess.toUpperCase();
    if (!RegExp(r'^[A-Z]+$').hasMatch(g) || g.length != a.lengths[clueId]) {
      throw AttemptFailure(AttemptError.invalidGuess);
    }
    final correct = isCorrect(a.puzzleId, clueId, g);
    if (!correct && a.lastGuess[clueId] == g) return _result(w, correct: false, counted: false);
    if (w.triesLeft <= 0) throw AttemptFailure(AttemptError.noTriesLeft);

    final tries = w.tries + 1;
    final next = WordProgress(
      clueId: clueId,
      solved: correct,
      tries: tries,
      triesLeft: WordProgress.maxTries - tries,
      letterHints: w.letterHints,
      score: correct ? max(20, 100 - 10 * (tries - 1) - 20 * w.letterHints) : 0,
      answer: correct ? g : null,
      hintLetters: w.hintLetters,
    );
    final r = _result(next, correct: correct, counted: true);
    a.words[clueId] = next;
    a.lastGuess[clueId] = g;
    a.lastRequest[clueId] = (requestId, r);
    return r;
  }

  /// 글자 힌트: [index] 칸, 없으면 단어에서 아직 안 보이는 칸 중 맨 앞 칸.
  /// 맞힌 교차 단어로 채워진 칸과 이미 받은 힌트는 보이는 칸이다 (서버 letter_known 과 같음).
  @override
  Future<LetterHint> revealLetter({required int attemptId, required int clueId, required String requestId, int? index}) async {
    final (a, w, answer) = await _forReveal(attemptId, clueId);
    if (a.lastHint[clueId] case (final id, final h) when id == requestId) return h;
    if (w.hintsLeft <= 0) throw AttemptFailure(AttemptError.noHintsLeft);
    if (w.triesLeft <= 0) throw AttemptFailure(AttemptError.noTriesLeft);
    final puzzle = await _puzzles.fetchPuzzle(a.puzzleId);
    final clue = puzzle.clues.firstWhere((c) => c.id == clueId);
    final shown = <(int, int)>{
      for (final other in puzzle.clues)
        if (other.id != clueId && (a.words[other.id]?.done ?? false)) ...other.cells,
    };
    bool hidden(int i) => !w.hintLetters.containsKey(i) && !shown.contains(clue.cells[i]);
    if (index != null && (index < 0 || index >= clue.length)) throw AttemptFailure(AttemptError.unknown);
    final at = index ?? [for (var i = 0; i < clue.length; i++) i].where(hidden).firstOrNull;
    if (at == null || !hidden(at)) throw AttemptFailure(AttemptError.nothingToReveal);
    final h = LetterHint(index: at, letter: answer[at], letterHints: w.letterHints + 1);
    a.words[clueId] = w.afterLetterHint(h);
    a.lastHint[clueId] = (requestId, h);
    return h;
  }

  @override
  Future<String> revealWord({required int attemptId, required int clueId, required String requestId}) async {
    final (a, w, answer) = await _forReveal(attemptId, clueId);
    if (w.revealed) return answer;
    a.words[clueId] = w.afterReveal(answer);
    return answer;
  }

  /// 힌트·공개 공통 확인. 로컬 모드는 정답을 몰라서 쓸 수 없다.
  Future<(_Attempt, WordProgress, String)> _forReveal(int attemptId, int clueId) async {
    final a = _attempts[attemptId];
    if (a == null || a.result != null) throw AttemptFailure(AttemptError.attemptEnded);
    final w = a.words[clueId];
    if (w == null) throw AttemptFailure(AttemptError.unknown);
    final answer = (w.answer ?? answerOf?.call(a.puzzleId, clueId))?.toUpperCase();
    if (answer == null) throw AttemptFailure(AttemptError.unavailable);
    if (w.solved) throw AttemptFailure(AttemptError.nothingToReveal);
    return (a, w, answer);
  }

  @override
  Future<AttemptResult> finish(int attemptId) async {
    final a = _attempts[attemptId];
    if (a == null) throw AttemptFailure(AttemptError.attemptEnded);
    if (a.result case final r?) return r;
    final puzzle = await _puzzles.fetchPuzzle(a.puzzleId);
    final result = a.result ??= AttemptResult(
      score: a.words.values.fold(0, (sum, w) => sum + w.score),
      maxScore: a.words.length * 100,
      correct: a.words.values.where((w) => w.solved).length,
      total: a.words.length,
      durationSec: DateTime.now().difference(a.startedAt).inSeconds,
      words: [
        for (final c in puzzle.clues)
          if (a.words[c.id] case final w?)
            WordResult(
              clueId: c.id,
              no: c.no,
              dir: c.dir.name,
              word: w.answer ?? answerOf?.call(a.puzzleId, c.id),
              length: c.length,
              meaningKo: c.meaningKo,
              solved: w.solved,
              revealed: w.revealed,
              tries: w.tries,
              letterHints: w.letterHints,
              score: w.score,
            ),
      ],
    );
    a.finishedAt = _now();
    _recordWrong(puzzle.clues, result);
    return result;
  }

  void _recordWrong(List<Clue> clues, AttemptResult result) {
    final now = _now();
    for (final w in result.words.where((w) => w.toWrongNote)) {
      final clue = clues.firstWhere((c) => c.id == w.clueId);
      final key = w.word ?? '${clue.id}';
      final prev = _wrong[key];
      final word = w.word;
      _wrong[key] = WrongWord(
        wordId: prev?.wordId ?? _wrong.length + 1,
        word: w.display,
        meaningKo: clue.meaningKo,
        definitionEn: clue.definitionEn,
        example: word == null ? clue.exampleBlank : clue.exampleBlank?.replaceAll(RegExp(r'_{2,}'), word.toLowerCase()),
        wrongCount: (prev?.wrongCount ?? 0) + 1,
        box: 1,
        nextReviewAt: now.add(const Duration(days: 1)),
      );
    }
  }
}
