import '../home/home_summary.dart' show levelOfPuzzleId;
import '../play/attempt_repository.dart';
import '../play/fake_attempt_repository.dart';
import '../play/puzzle.dart';
import '../play/puzzle_repository.dart';
import '../wrong_notes/wrong_word.dart';
import 'study.dart';
import 'study_repository.dart';

/// Supabase 접속 정보가 없을 때(로컬 모드)와 테스트에서 쓰는 학습 저장소.
/// [attempts]의 오답 노트를 서버 `review_word`와 같은 Leitner 규칙으로 옮기고, 끝낸 풀이로 통계를 낸다.
class FakeStudyRepository implements StudyRepository {
  FakeStudyRepository(this.attempts, this._puzzles);

  final FakeAttemptRepository attempts;
  final PuzzleRepository _puzzles;

  NotifySettings _settings = const NotifySettings();
  final _done = <String, ReviewOutcome>{};
  int _reviews = 0;

  bool _due(WrongWord w, DateTime now) => !w.mastered && !w.nextReviewAt.isAfter(now);

  @override
  Future<ReviewDeck> reviewCards({int limit = 20}) async {
    final now = attempts.now();
    final words = await attempts.wrongWords();
    final due = [for (final w in words) if (_due(w, now)) w]..sort((a, b) => a.nextReviewAt.compareTo(b.nextReviewAt));
    final later = [for (final w in words) if (!w.mastered && !_due(w, now)) w.nextReviewAt]..sort();
    return ReviewDeck(
      dueCount: due.length,
      nextReviewAt: later.firstOrNull,
      cards: [
        for (final w in due.take(limit))
          ReviewCard(
            wordId: w.wordId,
            word: w.word,
            meaningKo: w.meaningKo,
            definitionEn: w.definitionEn,
            // 로컬 모드는 정답을 몰라 철자가 ??? 일 수 있어 그대로 정규식에 넣지 않는다.
            exampleBlank: w.example?.replaceAll(RegExp(RegExp.escape(w.word), caseSensitive: false), '_____'),
            example: w.example,
            exampleKo: w.exampleKo,
            box: w.box,
            wrongCount: w.wrongCount,
          ),
      ],
    );
  }

  @override
  Future<ReviewOutcome> reviewWord({required int wordId, required bool known, required String requestId}) async {
    if (_done[requestId] case final previous?) return previous;
    final now = attempts.now();
    final words = await attempts.wrongWords();
    final w = words.where((w) => w.wordId == wordId).firstOrNull;
    if (w == null || w.mastered) throw AttemptFailure(AttemptError.cardGone);
    // 복습 날짜 전의 "알았음"은 상자를 옮기지 않는다 (미리 두 번 눌러 숙달되는 것을 막음).
    final counted = !known || _due(w, now);
    final next = !counted
        ? w
        : known
            ? (w.box == 1 ? _with(w, box: 2, next: now.add(const Duration(days: 3))) : _with(w, box: 2, mastered: true, next: w.nextReviewAt))
            : _with(w, box: 1, next: now.add(const Duration(days: 1)));
    attempts.replaceWrongWord(next);
    if (counted) _reviews++;
    final left = (await attempts.wrongWords()).where((x) => _due(x, now)).length;
    return _done[requestId] = ReviewOutcome(
      known: known,
      counted: counted,
      box: next.box,
      mastered: next.mastered,
      nextReviewAt: next.nextReviewAt,
      dueLeft: left,
    );
  }

  static WrongWord _with(WrongWord w, {required int box, required DateTime next, bool mastered = false}) => WrongWord(
        wordId: w.wordId,
        word: w.word,
        meaningKo: w.meaningKo,
        definitionEn: w.definitionEn,
        example: w.example,
        exampleKo: w.exampleKo,
        wrongCount: w.wrongCount,
        box: box,
        nextReviewAt: next,
        mastered: mastered,
      );

  @override
  Future<MyStats> myStats() async {
    final results = attempts.finishedResults;
    final puzzles = await _puzzles.listPuzzles();
    final words = await attempts.wrongWords();
    final now = attempts.now();
    var total = 0, correct = 0, time = 0;
    int? best;
    for (final (_, r) in results) {
      total += r.total;
      correct += r.correct;
      time += r.durationSec;
      if (best == null || r.score > best) best = r.score;
    }
    LevelStats level(PuzzleLevel l) {
      final mine = [for (final (id, r) in results) if (levelOfPuzzleId(id) == l.name) (id, r)];
      final t = mine.fold(0, (s, e) => s + e.$2.total), c = mine.fold(0, (s, e) => s + e.$2.correct);
      final scores = [for (final (_, r) in mine) r.score];
      return LevelStats(
        level: l.name,
        puzzles: puzzles.where((p) => p.level == l.name).length,
        cleared: {for (final (id, _) in mine) id}.length,
        plays: mine.length,
        accuracy: t == 0 ? 0 : c / t,
        bestScore: scores.isEmpty ? null : scores.reduce((a, b) => a > b ? a : b),
      );
    }

    return MyStats(
      plays: results.length,
      puzzlesCleared: {for (final (id, _) in results) id}.length,
      wordsTotal: total,
      wordsCorrect: correct,
      accuracy: total == 0 ? 0 : correct / total,
      totalTimeSec: time,
      bestScore: best,
      levels: [for (final l in PuzzleLevel.values) level(l)],
      wrongTotal: words.length,
      wrongDue: words.where((w) => _due(w, now)).length,
      mastered: words.where((w) => w.mastered).length,
      reviewsTotal: _reviews,
      reviewsToday: _reviews,
    );
  }

  @override
  Future<NotifySettings> notifySettings() async => _settings;

  @override
  Future<void> saveNotifySettings(NotifySettings settings) async => _settings = settings;
}
