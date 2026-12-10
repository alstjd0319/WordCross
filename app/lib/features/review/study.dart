/// 5주차: 복습 카드(`get_review_cards` · `review_word`), 마이페이지 통계(`get_my_stats`), 복습 알림 설정(`profiles`).
/// 응답 모양은 `supabase/README.md`와 같다.
library;

int _int(Object? v, [int fallback = 0]) => (v as num?)?.toInt() ?? fallback;
double _double(Object? v) => (v as num?)?.toDouble() ?? 0;

String? _text(Object? v) {
  final s = (v as String?)?.trim();
  return s == null || s.isEmpty ? null : s;
}

/// 복습 카드 한 장: 복습 날짜가 된 오답 노트 단어.
class ReviewCard {
  const ReviewCard({
    required this.wordId,
    required this.word,
    this.meaningKo,
    this.definitionEn,
    this.exampleBlank,
    this.example,
    this.exampleKo,
    this.box = 1,
    this.wrongCount = 1,
  });

  factory ReviewCard.fromJson(Map<String, dynamic> j) => ReviewCard(
        wordId: (j['word_id'] as num).toInt(),
        word: (j['word'] as String).toUpperCase(),
        meaningKo: _text(j['meaning_ko']),
        definitionEn: _text(j['definition_en']),
        exampleBlank: _text(j['example_blank']),
        example: _text(j['example']),
        exampleKo: _text(j['example_ko']),
        box: _int(j['box'], 1),
        wrongCount: _int(j['wrong_count'], 1),
      );

  final int wordId;
  final String word;
  final String? meaningKo;
  final String? definitionEn;

  /// 정답 자리를 빈칸으로 바꾼 예문.
  final String? exampleBlank;

  /// 정답이 들어 있는 원래 예문. 답을 확인한 뒤 빈칸 대신 보여 준다.
  final String? example;

  /// 예문 해석 (한국어 번역, `example_ko`). 없는 단어는 null 이고, 힌트로 첫 글자를 보여 준다.
  final String? exampleKo;

  /// Leitner 상자: 1(알면 3일 뒤), 2(알면 숙달).
  final int box;
  final int wrongCount;
}

/// `get_review_cards` 결과.
class ReviewDeck {
  const ReviewDeck({required this.cards, this.dueCount = 0, this.nextReviewAt});

  factory ReviewDeck.fromJson(Map<String, dynamic> j) => ReviewDeck(
        dueCount: _int(j['due_count']),
        nextReviewAt: DateTime.tryParse(j['next_review_at'] as String? ?? ''),
        cards: [for (final c in (j['cards'] as List? ?? const []).cast<Map>()) ReviewCard.fromJson(c.cast<String, dynamic>())],
      );

  /// 오늘 복습할 카드 (오래 기다린 순, 최대 20장).
  final List<ReviewCard> cards;

  /// 지금 복습할 단어 전체 수.
  final int dueCount;

  /// 아직 날짜가 안 된 단어 중 가장 이른 복습 시각. 복습 알림 예약에 쓴다.
  final DateTime? nextReviewAt;
}

/// `review_word` 결과.
class ReviewOutcome {
  const ReviewOutcome({
    required this.known,
    required this.counted,
    required this.box,
    required this.mastered,
    this.nextReviewAt,
    this.dueLeft = 0,
  });

  factory ReviewOutcome.fromJson(Map<String, dynamic> j) => ReviewOutcome(
        known: j['known'] == true,
        counted: j['counted'] != false,
        box: _int(j['box'], 1),
        mastered: j['mastered'] == true,
        nextReviewAt: DateTime.tryParse(j['next_review_at'] as String? ?? ''),
        dueLeft: _int(j['due_left']),
      );

  final bool known;

  /// false 면 상자를 옮기지 않음 (복습 날짜 전에 "알았음").
  final bool counted;
  final int box;
  final bool mastered;
  final DateTime? nextReviewAt;
  final int dueLeft;
}

/// 난이도 하나의 현황 (`get_my_stats`의 `levels[]`).
class LevelStats {
  const LevelStats({required this.level, this.puzzles = 0, this.cleared = 0, this.plays = 0, this.accuracy = 0, this.bestScore});

  factory LevelStats.fromJson(Map<String, dynamic> j) => LevelStats(
        level: j['level'] as String? ?? 'beginner',
        puzzles: _int(j['puzzles']),
        cleared: _int(j['cleared']),
        plays: _int(j['plays']),
        accuracy: _double(j['accuracy']),
        bestScore: (j['best_score'] as num?)?.toInt(),
      );

  /// beginner / intermediate / advanced
  final String level;

  /// 공개된 퍼즐 수 / 한 번 이상 끝낸 퍼즐 수 / 끝낸 풀이 수.
  final int puzzles;
  final int cleared;
  final int plays;

  /// 0~1
  final double accuracy;
  final int? bestScore;
}

/// 마이페이지 통계 (`get_my_stats`). 끝낸 풀이만 센다.
class MyStats {
  const MyStats({
    this.plays = 0,
    this.puzzlesCleared = 0,
    this.wordsTotal = 0,
    this.wordsCorrect = 0,
    this.accuracy = 0,
    this.totalTimeSec = 0,
    this.bestScore,
    this.levels = const [],
    this.wrongTotal = 0,
    this.wrongDue = 0,
    this.mastered = 0,
    this.reviewsTotal = 0,
    this.reviewsToday = 0,
  });

  factory MyStats.fromJson(Map<String, dynamic> j) {
    final wrong = (j['wrong_notes'] as Map?)?.cast<String, dynamic>() ?? const {};
    final reviews = (j['reviews'] as Map?)?.cast<String, dynamic>() ?? const {};
    return MyStats(
      plays: _int(j['plays']),
      puzzlesCleared: _int(j['puzzles_cleared']),
      wordsTotal: _int(j['words_total']),
      wordsCorrect: _int(j['words_correct']),
      accuracy: _double(j['accuracy']),
      totalTimeSec: _int(j['total_time_sec']),
      bestScore: (j['best_score'] as num?)?.toInt(),
      levels: [for (final l in (j['levels'] as List? ?? const []).cast<Map>()) LevelStats.fromJson(l.cast<String, dynamic>())],
      wrongTotal: _int(wrong['total']),
      wrongDue: _int(wrong['due']),
      mastered: _int(wrong['mastered']),
      reviewsTotal: _int(reviews['total']),
      reviewsToday: _int(reviews['today']),
    );
  }

  final int plays;
  final int puzzlesCleared;
  final int wordsTotal;
  final int wordsCorrect;

  /// 0~1. 맞힌 단어 / 전체 단어 (공개한 단어는 맞힘 아님).
  final double accuracy;
  final int totalTimeSec;
  final int? bestScore;
  final List<LevelStats> levels;
  final int wrongTotal;
  final int wrongDue;
  final int mastered;
  final int reviewsTotal;
  final int reviewsToday;

  int get accuracyPercent => (accuracy * 100).round();

  /// 예: 5시간 12분, 12분, 0분
  String get totalTimeLabel {
    final h = totalTimeSec ~/ 3600, m = totalTimeSec % 3600 ~/ 60;
    return h > 0 ? '$h시간 $m분' : '$m분';
  }
}

/// 복습 알림 설정 (`profiles.notify_enabled`, `profiles.notify_time`). 기본은 켜짐, 저녁 8시 (기획서 4장).
class NotifySettings {
  const NotifySettings({this.enabled = true, this.hour = 20, this.minute = 0});

  /// `notify_time` 은 "20:00:00" 모양.
  factory NotifySettings.fromRow(Map<String, dynamic> r) {
    final parts = (r['notify_time'] as String? ?? '20:00').split(':');
    return NotifySettings(
      enabled: r['notify_enabled'] != false,
      hour: int.tryParse(parts.first) ?? 20,
      minute: parts.length > 1 ? int.tryParse(parts[1]) ?? 0 : 0,
    );
  }

  final bool enabled;
  final int hour;
  final int minute;

  String get timeValue => '${hour.toString().padLeft(2, '0')}:${minute.toString().padLeft(2, '0')}';

  /// 예: 오후 8:00, 오전 7:30
  String get timeLabel {
    final h12 = hour % 12 == 0 ? 12 : hour % 12;
    return '${hour < 12 ? '오전' : '오후'} $h12:${minute.toString().padLeft(2, '0')}';
  }

  NotifySettings copyWith({bool? enabled, int? hour, int? minute}) =>
      NotifySettings(enabled: enabled ?? this.enabled, hour: hour ?? this.hour, minute: minute ?? this.minute);

  @override
  bool operator ==(Object other) =>
      other is NotifySettings && other.enabled == enabled && other.hour == hour && other.minute == minute;

  @override
  int get hashCode => Object.hash(enabled, hour, minute);
}
