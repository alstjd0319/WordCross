/// 홈 화면에 보여 줄 값 계산 (화면 없이 단위 테스트한다).
library;

import '../play/attempt.dart';
import '../play/puzzle.dart';

DateTime _day(DateTime t) {
  final l = t.toLocal();
  return DateTime(l.year, l.month, l.day);
}

/// 연속 학습 일수: 퍼즐을 제출한 날이 오늘(또는 어제)부터 며칠 이어지는지.
/// 오늘 아직 안 풀었어도 어제까지 이어졌으면 그 수를 보여 준다 (오늘 풀면 이어짐).
int streakDays(Iterable<AttemptRecord> records, DateTime now) {
  final days = {for (final r in records) if (r.finished && r.finishedAt != null) _day(r.finishedAt!)};
  var day = _day(now);
  if (!days.contains(day)) day = day.subtract(const Duration(days: 1));
  var count = 0;
  while (days.contains(day)) {
    count++;
    day = DateTime(day.year, day.month, day.day - 1);
  }
  return count;
}

/// 최근에 제출한 기록 (최신 순).
List<AttemptRecord> recentRecords(Iterable<AttemptRecord> records, {int limit = 3}) {
  final done = [for (final r in records) if (r.finished && r.finishedAt != null) r]
    ..sort((a, b) => b.finishedAt!.compareTo(a.finishedAt!));
  return done.take(limit).toList();
}

/// 예: 오늘, 어제, 3일 전
String relativeDay(DateTime t, DateTime now) {
  final d = _day(now).difference(_day(t)).inDays;
  return d <= 0 ? '오늘' : d == 1 ? '어제' : '$d일 전';
}

/// 오늘의 퍼즐: 초급·중급 퍼즐을 목록 순서로 날마다 하나씩 돌아가며 고른다 (기획서: 초급·중급에서 선택).
///
/// 서버의 "오늘의 퍼즐 선택"(김민성 4주차)이 생기면 그 값으로 바꾼다. 그 전까지 쓰는 앱의 임시 규칙이다.
PuzzleSummary? todayPuzzle(Iterable<PuzzleSummary> all, DateTime now) {
  final pool = [
    for (final p in all)
      if (p.puzzleLevel == PuzzleLevel.beginner || p.puzzleLevel == PuzzleLevel.intermediate) p,
  ]..sort(PuzzleSummary.compare);
  if (pool.isEmpty) return null;
  final day = _day(now).difference(DateTime(2026)).inDays;
  return pool[day % pool.length];
}
