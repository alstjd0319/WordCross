import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/router.dart';
import '../../app/theme.dart';
import '../../shared/widgets.dart';
import '../auth/auth_providers.dart';
import '../auth/login_expired.dart';
import '../play/attempt.dart';
import '../play/play_providers.dart';
import '../play/puzzle.dart';
import '../play/puzzle_repository.dart';
import '../play/result_screen.dart';
import '../puzzles/level_badge.dart';
import '../wrong_notes/wrong_word.dart';
import 'home_summary.dart';

/// Figma v3 2-1 홈.
///
/// 인사·연속 학습 일수, 오늘의 퍼즐, 난이도별 시작, 복습할 단어, 최근 기록.
/// 오늘의 퍼즐·연속 학습 일수·최근 기록은 서버 함수(`get_today_puzzle`, `get_my_records`)가 준다.
/// 퍼즐 제목·크기·예상 시간은 퍼즐 목록에서 찾는다.
class HomeScreen extends ConsumerWidget {
  const HomeScreen({super.key, this.clock});

  /// 테스트에서 오늘 날짜를 고정한다.
  final DateTime Function()? clock;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    // 지금 시각: 서버 기준 ([serverNowProvider]). 기기 시계를 바꿔도 "오늘·n일 전"이 서버와 같게 보인다.
    final DateTime Function() serverNow = ref.watch(serverNowProvider);
    final now = (clock ?? serverNow)();
    // 홈이 처음 불러오는 목록·기록에서 로그인이 풀린 것을 알면 로그인 화면으로 보낸다.
    void onLoad(AsyncValue<Object?> v) {
      if (v.error case PuzzleFailure(loginExpired: true)) expireLogin(context, ref);
    }
    ref.listen(puzzleListProvider, (_, next) => onLoad(next));
    ref.listen(todayPuzzleProvider, (_, next) => onLoad(next));
    ref.listen(myRecordsProvider, (_, next) => onLoad(next));
    final name = ref.watch(currentUserProvider).value?.displayName;
    final puzzles = ref.watch(puzzleListProvider).value ?? const <PuzzleSummary>[];
    final todayAsync = ref.watch(todayPuzzleProvider);
    final records = ref.watch(myRecordsProvider).value ?? MyRecords.empty;
    // 오답 노트는 서버 함수가 없으면 실패한다. 그때는 복습 줄에 숫자 없이 보여 준다.
    final wrong = ref.watch(wrongWordsProvider).value;
    final byId = {for (final p in puzzles) p.id: p};
    final todayId = todayAsync.value?.puzzleId;
    final today = todayId == null ? null : byId[todayId];
    final streak = records.streakDays;
    final recent = records.recent.take(3).toList();

    return Scaffold(
      backgroundColor: V3Colors.cream,
      body: SafeArea(
        child: RefreshIndicator(
          color: V3Colors.peach,
          onRefresh: () async {
            ref.invalidate(todayPuzzleProvider);
            ref.invalidate(myRecordsProvider);
            ref.invalidate(wrongWordsProvider);
            await ref.refresh(puzzleListProvider.future).catchError((_) => <PuzzleSummary>[]);
          },
          child: ListView(
            key: const ValueKey('home-list'),
            physics: const AlwaysScrollableScrollPhysics(),
            padding: const EdgeInsets.fromLTRB(20, 16, 20, 24),
            children: [
              Row(
                children: [
                  Expanded(
                    child: Text(
                      name == null ? '안녕하세요' : '안녕하세요, $name님',
                      style: V3Text.caption.copyWith(fontSize: 14),
                    ),
                  ),
                  if (streak > 0) _StreakChip(days: streak),
                ],
              ),
              const SizedBox(height: 4),
              Text('오늘도 한 판 풀어 볼까요?', style: V3Text.title.copyWith(fontSize: 24)),
              const SizedBox(height: 16),
              _TodayCard(
                puzzle: today,
                // 불러오는 중이 아닌데 퍼즐이 없음: 서버 오류이거나 공개된 초급·중급 퍼즐이 없음
                failed: today == null && !todayAsync.isLoading && (todayAsync.hasError || todayAsync.hasValue),
                progress: todayAsync.value?.progress ?? PuzzleProgress.none,
                onStart: today == null ? null : () => context.push(Routes.puzzleDetailPath(today.id)),
              ),
              const SizedBox(height: 20),
              Text('난이도별 시작', style: V3Text.button.copyWith(fontSize: 17)),
              const SizedBox(height: 10),
              Row(
                children: [
                  for (final (i, level) in PuzzleLevel.values.indexed) ...[
                    if (i > 0) const SizedBox(width: 10),
                    Expanded(child: _LevelTile(level: level, onTap: () => context.go(Routes.puzzlesOf(level.name)))),
                  ],
                ],
              ),
              const SizedBox(height: 14),
              _ReviewRow(words: wrong, now: now, onTap: () => context.go(Routes.wrongNotes)),
              const SizedBox(height: 20),
              Text('최근 기록', style: V3Text.button.copyWith(fontSize: 17)),
              const SizedBox(height: 6),
              if (recent.isEmpty)
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 10),
                  child: Text('아직 푼 퍼즐이 없어요. 오늘의 퍼즐부터 풀어 볼까요?', style: V3Text.caption),
                )
              else
                for (final (i, r) in recent.indexed) ...[
                  if (i > 0) const DashedDivider(),
                  _RecentRow(record: r, now: now, onTap: () => _openResult(context, ref, r)),
                ],
            ],
          ),
        ),
      ),
    );
  }
}

/// 최근 기록을 누름: 그 풀이의 결과를 다시 연다 (끝낸 기록에 finish_attempt 를 부르면 같은 결과를 준다).
Future<void> _openResult(BuildContext context, WidgetRef ref, RecentRecord r) async {
  final messenger = ScaffoldMessenger.of(context);
  try {
    final result = await ref.read(attemptRepositoryProvider).finish(r.attemptId);
    if (!context.mounted) return;
    context.push(Routes.resultPath(r.puzzleId, attemptId: r.attemptId), extra: ResultArgs(puzzleId: r.puzzleId, level: r.level, result: result));
  } on PuzzleFailure catch (e) {
    if (!context.mounted) return;
    if (e.loginExpired) return expireLogin(context, ref);
    messenger
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text('결과를 불러오지 못했어요. ${e.message}')));
  }
}

class _StreakChip extends StatelessWidget {
  const _StreakChip({required this.days});

  final int days;

  @override
  Widget build(BuildContext context) {
    return Container(
      key: const ValueKey('home-streak'),
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
      decoration: BoxDecoration(
        color: V3Colors.apricot,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: V3Colors.cocoa, width: 1.5),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          const Icon(Icons.local_fire_department_outlined, size: 16, color: V3Colors.cocoa),
          const SizedBox(width: 3),
          Text('$days일 연속', style: V3Text.button.copyWith(fontSize: 13)),
        ],
      ),
    );
  }
}

/// 오늘의 퍼즐 카드 (버터).
class _TodayCard extends StatelessWidget {
  const _TodayCard({required this.puzzle, required this.failed, required this.progress, required this.onStart});

  final PuzzleSummary? puzzle;

  /// 오늘의 퍼즐을 받지 못함 (당겨서 새로고침하면 다시 받음).
  final bool failed;
  final PuzzleProgress progress;
  final VoidCallback? onStart;

  @override
  Widget build(BuildContext context) {
    final p = puzzle;
    final minutes = p?.estimatedMinutes;
    final best = progress.bestScore;
    final button = switch (progress.status) {
      PuzzleStatus.finished => '다시 풀기',
      PuzzleStatus.inProgress => '이어 풀기',
      PuzzleStatus.notStarted => '시작하기',
    };
    return Container(
      key: const ValueKey('home-today'),
      padding: const EdgeInsets.fromLTRB(18, 16, 18, 16),
      decoration: v3Box(color: V3Colors.butter, radius: 20, borderWidth: 2.5),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('오늘의 퍼즐', style: V3Text.caption.copyWith(fontFamily: V3Fonts.jua, color: V3Colors.cocoa)),
                    const SizedBox(height: 4),
                    Text(
                      p?.title ?? (failed ? '오늘의 퍼즐을 불러오지 못했어요' : '퍼즐을 불러오는 중이에요'),
                      style: V3Text.title.copyWith(fontSize: p == null ? 18 : 26),
                    ),
                    if (p != null) ...[
                      const SizedBox(height: 4),
                      Text(
                        [p.sizeLabel, '단어 ${p.wordCount}개', if (minutes != null) '약 $minutes분'].join(' · '),
                        style: V3Text.caption.copyWith(color: V3Colors.cocoa),
                      ),
                    ],
                    if (best != null) ...[
                      const SizedBox(height: 2),
                      Text('최고 $best점', style: V3Text.caption.copyWith(color: V3Colors.cocoa)),
                    ],
                  ],
                ),
              ),
              const CatImage('loaf_siam', height: 44),
            ],
          ),
          const SizedBox(height: 14),
          Container(
            height: 46,
            decoration: v3Box(radius: 16, borderWidth: 2.5),
            child: Material(
              type: MaterialType.transparency,
              child: InkWell(
                key: const ValueKey('home-today-start'),
                borderRadius: BorderRadius.circular(16),
                onTap: onStart,
                child: Center(child: Text(button, style: V3Text.button.copyWith(fontSize: 17))),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _LevelTile extends StatelessWidget {
  const _LevelTile({required this.level, required this.onTap});

  final PuzzleLevel level;
  final VoidCallback onTap;

  /// 기획서 5장: 격자 크기와 목표 시간 (초안).
  static const _info = {
    PuzzleLevel.beginner: ('9~11칸', '5~8분'),
    PuzzleLevel.intermediate: ('13칸', '10~15분'),
    PuzzleLevel.advanced: ('15칸', '15~25분'),
  };

  @override
  Widget build(BuildContext context) {
    final (size, time) = _info[level]!;
    return Container(
      decoration: v3Box(color: levelColor(level), radius: 16),
      child: Material(
        type: MaterialType.transparency,
        child: InkWell(
          key: ValueKey('home-level-${level.name}'),
          borderRadius: BorderRadius.circular(16),
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(12, 10, 8, 12),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(level.label, style: V3Text.title.copyWith(fontSize: 19)),
                const SizedBox(height: 4),
                Text(size, style: V3Text.caption.copyWith(color: V3Colors.cocoa, fontSize: 12)),
                Text(time, style: V3Text.caption.copyWith(color: V3Colors.cocoa, fontSize: 12)),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// 복습할 단어 줄. 오답 노트를 못 불러오면(서버 준비 전 등) 숫자 없이 보여 준다.
class _ReviewRow extends StatelessWidget {
  const _ReviewRow({required this.words, required this.now, required this.onTap});

  final List<WrongWord>? words;
  final DateTime now;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final due = words?.where((w) => w.statusAt(now) == ReviewStatus.due).length;
    return Container(
      decoration: v3Box(radius: 18),
      child: Material(
        type: MaterialType.transparency,
        child: InkWell(
          key: const ValueKey('home-review'),
          borderRadius: BorderRadius.circular(18),
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(12, 12, 8, 12),
            child: Row(
              children: [
                Container(
                  width: 40,
                  height: 40,
                  decoration: v3Box(color: V3Colors.apricot, radius: 12, shadow: false),
                  child: const Icon(Icons.notifications_none, color: V3Colors.cocoa),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        due == null ? '오답 노트' : '복습할 단어 $due개',
                        style: V3Text.button.copyWith(fontSize: 16),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        due == null || due > 0 ? '틀린 단어를 오답 노트에서 다시 봐요' : '오늘 복습할 단어를 다 봤어요',
                        style: V3Text.caption.copyWith(fontSize: 12.5),
                      ),
                    ],
                  ),
                ),
                const Icon(Icons.chevron_right, color: V3Colors.cocoa),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// 최근 기록 한 줄. 누르면 그 결과를 다시 본다.
class _RecentRow extends StatelessWidget {
  const _RecentRow({required this.record, required this.now, required this.onTap});

  final RecentRecord record;
  final DateTime now;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final level = record.level;
    return InkWell(
      key: ValueKey('home-recent-${record.attemptId}'),
      borderRadius: BorderRadius.circular(12),
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 8),
        child: Row(
          children: [
            LevelBadge(level: level, size: 34),
            const SizedBox(width: 10),
            Expanded(child: Text(puzzleTitle(record.puzzleId, level), style: V3Text.button.copyWith(fontSize: 16))),
            Text('${record.score}점', style: V3Text.button.copyWith(fontSize: 16)),
            const SizedBox(width: 12),
            // 기록 시간: 제목·점수와 같은 글꼴(Jua)에 옅은 회색. 중요도가 낮은 정보라 눈에 덜 띄게 (교수님 5주차 피드백).
            SizedBox(
              width: 48,
              child: FittedBox(
                fit: BoxFit.scaleDown,
                alignment: Alignment.centerRight,
                child: Text(
                  relativeDay(record.finishedAt, now),
                  key: ValueKey('home-recent-day-${record.attemptId}'),
                  maxLines: 1,
                  style: V3Text.button.copyWith(fontSize: 13, color: V3Colors.faint),
                ),
              ),
            ),
            const Icon(Icons.chevron_right, size: 20, color: V3Colors.cocoaMuted),
          ],
        ),
      ),
    );
  }
}
