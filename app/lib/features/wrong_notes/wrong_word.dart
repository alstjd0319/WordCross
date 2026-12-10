/// 오답 노트의 단어 하나. 서버 `wrong_words` 표와 단어 정보를 합친 것 (`get_wrong_words` 응답).
library;

int _int(Object? v, [int fallback = 0]) => (v as num?)?.toInt() ?? fallback;

String? _text(Object? v) {
  final s = (v as String?)?.trim();
  return s == null || s.isEmpty ? null : s;
}

/// 목록에서 보이는 상태: 오늘 복습 · n일 뒤 복습 · 숙달.
enum ReviewStatus { due, upcoming, mastered }

class WrongWord {
  const WrongWord({
    required this.wordId,
    required this.word,
    required this.nextReviewAt,
    this.meaningKo,
    this.definitionEn,
    this.example,
    this.exampleKo,
    this.wrongCount = 1,
    this.box = 1,
    this.mastered = false,
    this.due,
  });

  factory WrongWord.fromJson(Map<String, dynamic> j) => WrongWord(
        wordId: (j['word_id'] as num).toInt(),
        word: (j['word'] as String).toUpperCase(),
        meaningKo: _text(j['meaning_ko']),
        definitionEn: _text(j['definition_en']),
        example: _text(j['example']),
        exampleKo: _text(j['example_ko']),
        wrongCount: _int(j['wrong_count'], 1),
        box: _int(j['box'], 1),
        nextReviewAt: DateTime.parse(j['next_review_at'] as String),
        mastered: j['mastered'] == true,
        due: j['due'] as bool?,
      );

  final int wordId;
  final String word;
  final String? meaningKo;
  final String? definitionEn;

  /// 원문 예문 (정답 단어가 들어 있음).
  final String? example;

  /// 예문의 한국어 해석 (`example_ko`). 아직 없는 단어는 null.
  final String? exampleKo;
  final int wrongCount;

  /// 복습 상자: 1(1일 뒤), 2(3일 뒤). 기획서 4장 Leitner 방식.
  final int box;
  final DateTime nextReviewAt;
  final bool mastered;

  /// 서버가 계산한 "지금 복습할 차례인지" (`get_wrong_words`의 `due`). 기기 시계가 틀려도 맞다.
  /// 없으면(로컬 모드) [nextReviewAt]과 지금 시각으로 계산한다.
  final bool? due;

  ReviewStatus statusAt(DateTime now) => mastered
      ? ReviewStatus.mastered
      : (due ?? !nextReviewAt.isAfter(now))
          ? ReviewStatus.due
          : ReviewStatus.upcoming;

  /// 다음 복습까지 남은 날 (달력 날짜 기준, 최소 1).
  int daysUntilReview(DateTime now) {
    DateTime day(DateTime t) => DateTime(t.year, t.month, t.day);
    final d = day(nextReviewAt.toLocal()).difference(day(now.toLocal())).inDays;
    return d < 1 ? 1 : d;
  }

  /// 목록 순서: 오늘 복습 → 복습 예정(가까운 날 순) → 숙달. 같으면 많이 틀린 순.
  static List<WrongWord> sorted(Iterable<WrongWord> words, DateTime now) {
    int rank(WrongWord w) => w.statusAt(now).index;
    return [...words]..sort((a, b) {
        final r = rank(a) - rank(b);
        if (r != 0) return r;
        final t = a.nextReviewAt.compareTo(b.nextReviewAt);
        if (t != 0 && rank(a) == ReviewStatus.upcoming.index) return t;
        final c = b.wrongCount - a.wrongCount;
        return c != 0 ? c : a.word.compareTo(b.word);
      });
  }
}
