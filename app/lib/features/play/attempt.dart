/// 풀이 기록(attempt) 데이터. `supabase/README.md`의 start_attempt · check_word · finish_attempt 응답과 같은 모양이다.
library;

import 'dart:math';

int _int(Object? v, [int fallback = 0]) => (v as num?)?.toInt() ?? fallback;

/// 천 단위 쉼표. 예: 1900 → 1,900
String commaNumber(int v) {
  final s = v.abs().toString();
  final b = StringBuffer(v < 0 ? '-' : '');
  for (var i = 0; i < s.length; i++) {
    if (i > 0 && (s.length - i) % 3 == 0) b.write(',');
    b.write(s[i]);
  }
  return b.toString();
}

/// 초를 시계 모양으로. 예: 0:07, 11:42, 1:05:09
String clockLabel(int seconds) {
  final h = seconds ~/ 3600, m = seconds % 3600 ~/ 60, s = seconds % 60;
  String two(int v) => v.toString().padLeft(2, '0');
  return h > 0 ? '$h:${two(m)}:${two(s)}' : '$m:${two(s)}';
}

/// 풀이 중 응답(start_attempt · check_word · reveal_letter · reveal_word)에 함께 오는 실시간 값
/// (`supabase/README.md` '실시간 점수·서버 시각'). 서버가 응답마다 새로 계산한다.
class LiveStats {
  const LiveStats({
    required this.totalScore,
    required this.maxScore,
    required this.solvedCount,
    required this.wordCount,
    this.serverNow,
    this.elapsedSec,
  });

  /// 값이 없는 응답(로컬 모드, 옛 서버)이면 null.
  static LiveStats? maybeFromJson(Map<String, dynamic> j) {
    if (j['total_score'] == null) return null;
    final now = DateTime.tryParse(j['server_now'] as String? ?? '');
    return LiveStats(
      totalScore: _int(j['total_score']),
      maxScore: _int(j['max_score']),
      solvedCount: _int(j['solved_count']),
      wordCount: _int(j['word_count']),
      serverNow: now,
      elapsedSec: (j['elapsed_sec'] as num?)?.toInt(),
    );
  }

  /// 지금까지 점수 (맞힌 단어 점수의 합) / 만점.
  final int totalScore;
  final int maxScore;

  /// 맞힌 단어 수(공개 제외) / 전체 단어 수.
  final int solvedCount;
  final int wordCount;

  /// 서버 기준 지금 시각. 기기 시계가 틀려도 풀이 시계를 맞출 수 있다.
  final DateTime? serverNow;

  /// 풀이를 시작한 뒤 지난 초 (서버 기준, 이어 풀기 포함).
  final int? elapsedSec;
}

/// 단어 하나의 풀이 상태. 정답 철자([answer])는 맞혔거나 공개한 단어에만 들어 있다.
class WordProgress {
  const WordProgress({
    required this.clueId,
    this.solved = false,
    this.revealed = false,
    this.tries = 0,
    this.triesLeft = maxTries,
    this.letterHints = 0,
    this.score = 0,
    this.answer,
    this.hintLetters = const {},
  });

  factory WordProgress.fromJson(Map<String, dynamic> j) => WordProgress(
        clueId: (j['clue_id'] as num).toInt(),
        solved: j['solved'] == true,
        revealed: j['revealed'] == true,
        tries: _int(j['tries']),
        triesLeft: _int(j['tries_left'], maxTries),
        letterHints: _int(j['letter_hints']),
        score: _int(j['score']),
        answer: j['answer'] as String?,
        hintLetters: {
          for (final h in (j['hint_letters'] as List? ?? const []).cast<Map>())
            _int(h['index']): (h['letter'] as String).toUpperCase(),
        },
      );

  /// 단어당 확인 횟수 (기획서 4장).
  static const maxTries = 5;

  /// 단어당 글자 힌트 횟수 (기획서 4장).
  static const maxLetterHints = 2;

  final int clueId;
  final bool solved;
  final bool revealed;
  final int tries;
  final int triesLeft;
  final int letterHints;
  final int score;
  final String? answer;

  /// 글자 힌트로 받은 글자. 단어 안의 위치(0부터) → 대문자.
  final Map<int, String> hintLetters;

  /// 더 풀 것이 없는 단어 (맞혔거나 정답을 공개함).
  bool get done => solved || revealed;

  /// 남은 글자 힌트.
  int get hintsLeft => max(0, maxLetterHints - letterHints);

  WordProgress _with({
    bool? solved,
    bool? revealed,
    int? tries,
    int? triesLeft,
    int? letterHints,
    int? score,
    String? answer,
    Map<int, String>? hintLetters,
  }) =>
      WordProgress(
        clueId: clueId,
        solved: solved ?? this.solved,
        revealed: revealed ?? this.revealed,
        tries: tries ?? this.tries,
        triesLeft: triesLeft ?? this.triesLeft,
        letterHints: letterHints ?? this.letterHints,
        score: score ?? this.score,
        answer: answer ?? this.answer,
        hintLetters: hintLetters ?? this.hintLetters,
      );

  WordProgress afterCheck(CheckResult r) => _with(
        solved: r.solved,
        revealed: r.revealed,
        tries: r.tries,
        triesLeft: r.triesLeft,
        score: r.score,
        answer: r.answer,
      );

  /// 서버가 no_tries_left 라고 했을 때.
  WordProgress withoutTries() => _with(tries: maxTries, triesLeft: 0);

  /// 글자 힌트를 받았을 때.
  WordProgress afterLetterHint(LetterHint h) =>
      _with(letterHints: h.letterHints, hintLetters: {...hintLetters, h.index: h.letter});

  /// 정답을 공개했을 때. 0점이 된다.
  WordProgress afterReveal(String word) => _with(revealed: true, score: 0, answer: word.toUpperCase());
}

/// reveal_letter 결과: 단어 안의 위치와 그 글자, 지금까지 쓴 글자 힌트 수.
class LetterHint {
  const LetterHint({required this.index, required this.letter, required this.letterHints, this.live});

  factory LetterHint.fromJson(Map<String, dynamic> j) => LetterHint(
        index: (j['index'] as num).toInt(),
        letter: (j['letter'] as String).toUpperCase(),
        letterHints: _int(j['letter_hints'], 1),
        live: LiveStats.maybeFromJson(j),
      );

  final int index;
  final String letter;
  final int letterHints;
  final LiveStats? live;
}

/// start_attempt 결과. [resumed]면 진행 중이던 기록을 이어 푼다.
class AttemptStart {
  const AttemptStart({required this.attemptId, required this.resumed, required this.words, this.startedAt, this.live});

  factory AttemptStart.fromJson(Map<String, dynamic> j) => AttemptStart(
        attemptId: (j['attempt_id'] as num).toInt(),
        resumed: j['resumed'] == true,
        startedAt: DateTime.tryParse(j['started_at'] as String? ?? ''),
        words: [
          for (final w in (j['words'] as List? ?? const []).cast<Map>()) WordProgress.fromJson(w.cast<String, dynamic>()),
        ],
        live: LiveStats.maybeFromJson(j),
      );

  /// 지금까지 점수·서버 시각 (서버만 준다).
  final LiveStats? live;

  final int attemptId;
  final bool resumed;
  final List<WordProgress> words;

  /// 풀이를 시작한 시각 (이어 풀면 처음 시작한 시각). 풀이 화면의 시계가 여기서부터 센다.
  final DateTime? startedAt;
}

/// check_word 결과. [counted]가 false면 시도 횟수에 들어가지 않았다 (방금과 같은 오답, 이미 맞힌 단어).
class CheckResult {
  const CheckResult({
    required this.correct,
    required this.solved,
    required this.revealed,
    required this.tries,
    required this.triesLeft,
    required this.score,
    required this.counted,
    this.answer,
    this.live,
  });

  factory CheckResult.fromJson(Map<String, dynamic> j) => CheckResult(
        correct: j['correct'] as bool,
        solved: j['solved'] == true,
        revealed: j['revealed'] == true,
        tries: (j['tries'] as num).toInt(),
        triesLeft: (j['tries_left'] as num).toInt(),
        score: _int(j['score']),
        counted: j['counted'] != false,
        answer: j['answer'] as String?,
        live: LiveStats.maybeFromJson(j),
      );

  final LiveStats? live;
  final bool correct;
  final bool solved;
  final bool revealed;
  final int tries;
  final int triesLeft;
  final int score;
  final bool counted;
  final String? answer;
}

/// finish_attempt 의 단어 하나. 결과 화면용이라 못 푼 단어도 정답 철자([word])가 들어 있다.
/// (로컬 모드는 앱에 정답이 없어 맞힌 단어만 철자가 있다.)
class WordResult {
  const WordResult({
    required this.clueId,
    required this.no,
    required this.dir,
    this.word,
    this.length = 0,
    this.meaningKo,
    this.solved = false,
    this.revealed = false,
    this.tries = 0,
    this.letterHints = 0,
    this.score = 0,
  });

  factory WordResult.fromJson(Map<String, dynamic> j) {
    final word = j['word'] as String?;
    final meaning = (j['meaning_ko'] as String?)?.trim();
    return WordResult(
      clueId: (j['clue_id'] as num).toInt(),
      no: _int(j['no']),
      dir: j['dir'] as String? ?? 'across',
      word: word,
      length: word?.length ?? _int(j['length']),
      meaningKo: meaning == null || meaning.isEmpty ? null : meaning,
      solved: j['solved'] == true,
      revealed: j['revealed'] == true,
      tries: _int(j['tries']),
      letterHints: _int(j['letter_hints']),
      score: _int(j['score']),
    );
  }

  final int clueId;
  final int no;

  /// across / down
  final String dir;
  final String? word;
  final int length;
  final String? meaningKo;
  final bool solved;
  final bool revealed;

  /// 확인을 누른 횟수 (맞힌 확인 포함).
  final int tries;
  final int letterHints;
  final int score;

  /// 틀린 확인 횟수. 맞힌 단어는 마지막 확인 한 번이 정답이다.
  int get wrongTries => solved ? max(0, tries - 1) : tries;

  /// 오답 노트에 들어가는 단어: 한 번이라도 틀렸거나, 정답을 공개했거나, 끝내지 못한 단어 (기획서 4장).
  bool get toWrongNote => revealed || !solved || wrongTries > 0;

  /// 화면에 보일 철자. 모르면 글자 수만큼 물음표.
  String get display => word ?? '?' * length;
}

/// finish_attempt 결과.
class AttemptResult {
  const AttemptResult({
    required this.score,
    required this.maxScore,
    required this.correct,
    required this.total,
    required this.durationSec,
    this.words = const [],
  });

  factory AttemptResult.fromJson(Map<String, dynamic> j) => AttemptResult(
        score: (j['score'] as num).toInt(),
        maxScore: _int(j['max_score']),
        correct: _int(j['correct']),
        total: _int(j['total']),
        durationSec: _int(j['duration_sec']),
        words: [
          for (final w in (j['words'] as List? ?? const []).cast<Map>()) WordResult.fromJson(w.cast<String, dynamic>()),
        ],
      );

  final int score;
  final int maxScore;
  final int correct;
  final int total;
  final int durationSec;
  final List<WordResult> words;

  /// 정답률(%) = 공개 없이 맞힌 단어 ÷ 전체 단어.
  int get accuracyPercent => total == 0 ? 0 : (correct * 100 / total).round();

  /// 예: 6분 52초
  String get durationLabel {
    final h = durationSec ~/ 3600, m = durationSec % 3600 ~/ 60, s = durationSec % 60;
    return [if (h > 0) '$h시간', if (m > 0) '$m분', if (h == 0) '$s초'].join(' ');
  }

  /// 시계 모양. 예: 11:42, 1:05:09
  String get durationClock => clockLabel(durationSec);

  /// 쓴 글자 힌트 수.
  int get letterHints => words.fold(0, (sum, w) => sum + w.letterHints);

  /// 오답 노트에 들어간 단어. 정답 공개 → 못 끝냄 → 많이 틀린 순.
  List<WordResult> get wrongWords {
    int rank(WordResult w) => w.revealed ? 0 : (!w.solved ? 1 : 2);
    return [...words.where((w) => w.toWrongNote)]..sort((a, b) {
        final r = rank(a) - rank(b);
        if (r != 0) return r;
        final t = b.wrongTries - a.wrongTries;
        return t != 0 ? t : a.clueId - b.clueId;
      });
  }

  /// 맞힌 단어 (공개하지 않고). 단서 순서 그대로.
  List<WordResult> get solvedWords => [...words.where((w) => w.solved && !w.revealed)];
}

/// 확인 요청마다 붙이는 고유 번호(UUID v4). 같은 번호로 다시 보내면 서버가 한 번만 처리한다.
String newRequestId([Random? random]) {
  final rnd = random ?? Random.secure();
  final b = List<int>.generate(16, (_) => rnd.nextInt(256));
  b[6] = (b[6] & 0x0f) | 0x40;
  b[8] = (b[8] & 0x3f) | 0x80;
  final hex = [for (final x in b) x.toRadixString(16).padLeft(2, '0')].join();
  return '${hex.substring(0, 8)}-${hex.substring(8, 12)}-${hex.substring(12, 16)}-${hex.substring(16, 20)}-${hex.substring(20)}';
}

/// `attempts` 표의 내 행 하나 (퍼즐 목록 상태·홈 최근 기록·연속 학습 일수에 씀).
class AttemptRecord {
  const AttemptRecord({
    required this.puzzleId,
    required this.status,
    required this.startedAt,
    this.finishedAt,
    this.score = 0,
    this.totalCount = 0,
  });

  /// 행: puzzle_id, status, started_at, finished_at, score, total_count
  factory AttemptRecord.fromRow(Map<String, dynamic> r) => AttemptRecord(
        puzzleId: r['puzzle_id'] as String,
        status: r['status'] as String? ?? 'in_progress',
        startedAt: DateTime.tryParse(r['started_at'] as String? ?? '') ?? DateTime.fromMillisecondsSinceEpoch(0),
        finishedAt: DateTime.tryParse(r['finished_at'] as String? ?? ''),
        score: _int(r['score']),
        totalCount: _int(r['total_count']),
      );

  final String puzzleId;

  /// in_progress / finished / abandoned
  final String status;
  final DateTime startedAt;
  final DateTime? finishedAt;
  final int score;
  final int totalCount;

  bool get finished => status == 'finished';
  int get maxScore => totalCount * 100;
}

/// 풀이를 시작한 뒤 이어 풀 수 있는 시간. 서버가 이보다 오래된 풀이를 포기로 정리한다
/// (`start_attempt`, `attempt_closed`의 24 hours 와 같은 값).
const attemptLifetime = Duration(hours: 24);

/// 퍼즐 목록에 보여 줄 내 풀이 상태 (교수님 3주차 피드백).
enum PuzzleStatus { notStarted, inProgress, finished }

/// 퍼즐 하나에 대한 내 풀이 기록 요약. 제출한 적이 있으면 [finished]이고 최고 점수가 있다.
class PuzzleProgress {
  const PuzzleProgress({required this.status, this.bestScore, this.maxScore, this.startedAt});

  final PuzzleStatus status;
  final int? bestScore;
  final int? maxScore;

  /// 푸는 중인 풀이를 시작한 시각. 퍼즐 상세의 남은 시간 안내에 쓴다.
  final DateTime? startedAt;

  static const none = PuzzleProgress(status: PuzzleStatus.notStarted);

  /// `attempts` 표의 내 행들(puzzle_id, status, started_at, score, total_count)을 퍼즐별로 묶는다.
  /// 진행 중이어도 시작한 지 24시간이 지났으면 서버가 포기로 정리할 기록이라 세지 않는다.
  static Map<String, PuzzleProgress> fromRows(List<Map<String, dynamic>> rows, {DateTime? now}) =>
      fromRecords([for (final r in rows) if (r['puzzle_id'] != null) AttemptRecord.fromRow(r)], now: now);

  static Map<String, PuzzleProgress> fromRecords(Iterable<AttemptRecord> records, {DateTime? now}) {
    final at = now ?? DateTime.now();
    final best = <String, (int, int)>{};
    final inProgress = <String, DateTime>{};
    for (final r in records) {
      final id = r.puzzleId;
      switch (r.status) {
        case 'finished':
          final prev = best[id];
          if (prev == null || r.score > prev.$1) best[id] = (r.score, r.maxScore);
        case 'in_progress':
          if (at.difference(r.startedAt) < attemptLifetime) inProgress[id] = r.startedAt;
      }
    }
    return {
      for (final id in {...best.keys, ...inProgress.keys})
        id: inProgress.containsKey(id)
            ? PuzzleProgress(
                status: PuzzleStatus.inProgress,
                bestScore: best[id]?.$1,
                maxScore: best[id]?.$2,
                startedAt: inProgress[id],
              )
            : PuzzleProgress(status: PuzzleStatus.finished, bestScore: best[id]!.$1, maxScore: best[id]!.$2),
    };
  }
}

/// 홈의 오늘의 퍼즐 (`get_today_puzzle`). 날짜(한국 시간)마다 초급·중급에서 하나, 모두에게 같다.
class TodayPuzzle {
  const TodayPuzzle({required this.puzzleId, this.progress = PuzzleProgress.none, this.serverNow});

  /// `{date, puzzle: {id, level, rows, cols, word_count} | null, status: new|in_progress|finished, best_score, attempt_id,
  /// server_now}`
  factory TodayPuzzle.fromJson(Map<String, dynamic> j) {
    final puzzle = j['puzzle'] as Map?;
    final best = (j['best_score'] as num?)?.toInt();
    return TodayPuzzle(
      puzzleId: puzzle?['id'] as String?,
      progress: switch (j['status']) {
        'in_progress' => PuzzleProgress(status: PuzzleStatus.inProgress, bestScore: best),
        'finished' => PuzzleProgress(status: PuzzleStatus.finished, bestScore: best),
        _ => PuzzleProgress.none,
      },
      serverNow: DateTime.tryParse(j['server_now'] as String? ?? ''),
    );
  }

  /// 공개된 초급·중급 퍼즐이 없으면 null.
  final String? puzzleId;
  final PuzzleProgress progress;

  /// 서버 기준 지금 시각 (#34). 앱을 켜고 퍼즐을 열기 전에도 서버 시계를 맞춘다. 옛 서버·로컬 모드는 null.
  final DateTime? serverNow;
}

/// 최근에 끝낸 풀이 하나 (`get_my_records`의 `recent[]`).
class RecentRecord {
  const RecentRecord({
    required this.attemptId,
    required this.puzzleId,
    required this.level,
    required this.score,
    required this.finishedAt,
  });

  factory RecentRecord.fromJson(Map<String, dynamic> j) => RecentRecord(
        attemptId: _int(j['attempt_id']),
        puzzleId: j['puzzle_id'] as String,
        level: j['level'] as String? ?? 'beginner',
        score: _int(j['score']),
        finishedAt: DateTime.parse(j['finished_at'] as String),
      );

  final int attemptId;
  final String puzzleId;

  /// beginner / intermediate / advanced
  final String level;
  final int score;
  final DateTime finishedAt;
}

/// 홈의 내 기록 (`get_my_records`): 연속 학습 일수와 최근에 끝낸 풀이 (최신 순, 최대 5개).
class MyRecords {
  const MyRecords({this.streakDays = 0, this.recent = const [], this.serverNow});

  factory MyRecords.fromJson(Map<String, dynamic> j) => MyRecords(
        streakDays: _int(j['streak_days']),
        recent: [
          for (final r in (j['recent'] as List? ?? const []).cast<Map>())
            if (r['puzzle_id'] != null && r['finished_at'] != null) RecentRecord.fromJson(r.cast<String, dynamic>()),
        ],
        serverNow: DateTime.tryParse(j['server_now'] as String? ?? ''),
      );

  static const empty = MyRecords();

  /// 퍼즐을 하나 이상 끝낸 날이 이어진 일수 (한국 시간). 오늘 아직 안 풀었어도 어제까지 이어졌으면 유지.
  final int streakDays;
  final List<RecentRecord> recent;

  /// 서버 기준 지금 시각 (#34). 앱을 켜고 퍼즐을 열기 전에도 서버 시계를 맞춘다. 옛 서버·로컬 모드는 null.
  final DateTime? serverNow;
}
