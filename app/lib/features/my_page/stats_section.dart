import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/theme.dart';
import '../../shared/widgets.dart';
import '../play/play_providers.dart';
import '../play/puzzle.dart';
import '../play/puzzle_repository.dart';
import '../puzzles/level_badge.dart';
import '../review/study.dart';
import '../review/study_providers.dart';

/// 마이페이지 학습 통계와 난이도별 현황 (Figma v3 5-1, 기획서 3장 "통계"). 값은 서버 `get_my_stats`.
class StatsSection extends ConsumerWidget {
  const StatsSection({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final stats = ref.watch(myStatsProvider);
    // 연속 학습 일수는 홈과 같은 값 (get_my_records)
    final streak = ref.watch(myRecordsProvider).value?.streakDays;
    return switch (stats) {
      AsyncData(:final value) => Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const _Heading('학습 통계'),
            Row(
              children: [
                Expanded(child: _Tile(key: const ValueKey('stat-plays'), value: '${value.plays}판', label: '총 풀이')),
                const SizedBox(width: 10),
                Expanded(child: _Tile(key: const ValueKey('stat-accuracy'), value: '${value.accuracyPercent}%', label: '정답률')),
              ],
            ),
            const SizedBox(height: 10),
            Row(
              children: [
                Expanded(child: _Tile(key: const ValueKey('stat-time'), value: value.totalTimeLabel, label: '누적 시간')),
                const SizedBox(width: 10),
                Expanded(child: _Tile(key: const ValueKey('stat-streak'), value: '${streak ?? 0}일', label: '연속 학습')),
              ],
            ),
            const SizedBox(height: 18),
            const _Heading('난이도별 현황'),
            _Levels(levels: value.levels),
          ],
        ),
      AsyncError(:final error) => V3Card(
          child: Column(
            children: [
              Text(error is PuzzleFailure ? error.message : '통계를 불러오지 못했어요.', style: V3Text.body, textAlign: TextAlign.center),
              TextButton(onPressed: () => ref.invalidate(myStatsProvider), child: const Text('다시 시도')),
            ],
          ),
        ),
      _ => const Padding(
          padding: EdgeInsets.symmetric(vertical: 24),
          child: Center(child: CircularProgressIndicator(color: V3Colors.peach)),
        ),
    };
  }
}

class _Heading extends StatelessWidget {
  const _Heading(this.text);

  final String text;

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.only(left: 2, bottom: 8),
        child: Text(text, style: V3Text.button.copyWith(fontSize: 17)),
      );
}

/// 큰 숫자와 이름 한 칸.
class _Tile extends StatelessWidget {
  const _Tile({super.key, required this.value, required this.label});

  final String value;
  final String label;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      label: '$label $value',
      excludeSemantics: true,
      child: Container(
        padding: const EdgeInsets.symmetric(vertical: 12, horizontal: 8),
        decoration: v3Box(radius: 16, borderWidth: 2.5),
        child: Column(
          children: [
            FittedBox(fit: BoxFit.scaleDown, child: Text(value, style: V3Text.title.copyWith(fontSize: 22))),
            const SizedBox(height: 2),
            Text(label, style: V3Text.button.copyWith(fontSize: 12, color: V3Colors.faint)),
          ],
        ),
      ),
    );
  }
}

/// 난이도마다: 끝낸 퍼즐 칸 / 공개된 퍼즐 칸, 풀이 수·정답률.
class _Levels extends StatelessWidget {
  const _Levels({required this.levels});

  final List<LevelStats> levels;

  @override
  Widget build(BuildContext context) {
    return Stack(
      clipBehavior: Clip.none,
      children: [
        Container(
          padding: const EdgeInsets.fromLTRB(14, 14, 14, 10),
          decoration: v3Box(radius: 18, borderWidth: 2.5),
          child: Column(
            children: [
              for (final l in PuzzleLevel.values)
                _LevelRow(level: l, stats: levels.where((s) => s.level == l.name).firstOrNull ?? LevelStats(level: l.name)),
            ],
          ),
        ),
        const Positioned(right: 18, top: -30, child: CatImage('peek_siam', height: 34)),
      ],
    );
  }
}

class _LevelRow extends StatelessWidget {
  const _LevelRow({required this.level, required this.stats});

  final PuzzleLevel level;
  final LevelStats stats;

  @override
  Widget build(BuildContext context) {
    final color = levelColor(level);
    final total = stats.puzzles;
    return Semantics(
      label: '${level.label} 퍼즐 $total개 중 ${stats.cleared}개 끝냄, ${stats.plays}판, 정답률 ${(stats.accuracy * 100).round()}%',
      excludeSemantics: true,
      child: Padding(
        key: ValueKey('stat-level-${level.name}'),
        padding: const EdgeInsets.only(bottom: 10),
        child: Row(
          children: [
            SizedBox(width: 40, child: Text(level.label, style: V3Text.button.copyWith(fontSize: 15))),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    '${stats.cleared} / $total 퍼즐 · ${stats.plays}판 · 정답률 ${(stats.accuracy * 100).round()}%',
                    style: V3Text.button.copyWith(fontSize: 12, color: V3Colors.cocoaMuted),
                  ),
                  const SizedBox(height: 4),
                  // 공개된 퍼즐마다 한 칸, 끝낸 퍼즐은 난이도 색으로 칠한다.
                  LayoutBuilder(
                    builder: (context, box) {
                      final n = total.clamp(1, 40);
                      const gap = 3.0;
                      final w = ((box.maxWidth - gap * (n - 1)) / n).clamp(2.0, 22.0);
                      return Wrap(
                        spacing: gap,
                        runSpacing: gap,
                        children: [
                          for (var i = 0; i < total; i++)
                            Container(
                              width: w,
                              height: 12,
                              decoration: v3Box(
                                color: i < stats.cleared ? color : V3Colors.paper,
                                radius: 4,
                                borderWidth: 1.2,
                                shadow: false,
                              ),
                            ),
                        ],
                      );
                    },
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
