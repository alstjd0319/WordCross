import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/router.dart';
import '../../app/theme.dart';
import '../../shared/widgets.dart';
import '../auth/login_expired.dart';
import '../play/play_providers.dart';
import '../play/puzzle_repository.dart';
import 'wrong_word.dart';

/// 목록 필터: 전체 · 복습 예정(숙달 전) · 숙달.
enum WrongFilter {
  all('전체'),
  reviewing('복습 예정'),
  mastered('숙달');

  const WrongFilter(this.label);
  final String label;
}

/// Figma v3 4-1 오답 노트.
///
/// 오늘 복습할 단어 수(상자별), 필터, 틀린 단어 목록(다음 복습일·오답 횟수). 단어를 누르면 뜻·영어 정의·예문을 펼친다.
/// "복습 시작"은 복습 카드(4-2, [ReviewScreen])를 연다. 오늘 복습할 단어가 없으면 안내만 한다.
class WrongNotesScreen extends ConsumerStatefulWidget {
  const WrongNotesScreen({super.key, this.clock});

  /// 테스트에서 오늘 날짜를 고정한다.
  final DateTime Function()? clock;

  @override
  ConsumerState<WrongNotesScreen> createState() => _WrongNotesScreenState();
}

class _WrongNotesScreenState extends ConsumerState<WrongNotesScreen> {
  WrongFilter _filter = WrongFilter.all;
  final _open = <int>{};

  /// 지금 시각: 서버 기준 ([serverNowProvider]). 기기 시계를 바꿔도 복습일이 서버와 같게 보인다.
  DateTime get _now {
    final DateTime Function() serverNow = ref.watch(serverNowProvider);
    return (widget.clock ?? serverNow)();
  }

  Future<void> _refresh() => ref.refresh(wrongWordsProvider.future).catchError((_) => <WrongWord>[]);

  @override
  Widget build(BuildContext context) {
    final words = ref.watch(wrongWordsProvider);
    ref.listen(wrongWordsProvider, (_, next) {
      if (next.error case PuzzleFailure(loginExpired: true)) expireLogin(context, ref);
    });
    return Scaffold(
      backgroundColor: V3Colors.cream,
      body: SafeArea(
        child: switch (words) {
          AsyncData(:final value) => _buildBody(value),
          AsyncError(:final error) => LoadErrorView(
              message: error is PuzzleFailure ? error.message : '오답 노트를 불러오지 못했어요.',
              onRetry: () => ref.invalidate(wrongWordsProvider),
            ),
          _ => const Center(child: CircularProgressIndicator(color: V3Colors.peach)),
        },
      ),
    );
  }

  Widget _buildBody(List<WrongWord> all) {
    final now = _now;
    final sorted = WrongWord.sorted(all, now);
    final due = sorted.where((w) => w.statusAt(now) == ReviewStatus.due).toList();
    final shown = switch (_filter) {
      WrongFilter.all => sorted,
      WrongFilter.reviewing => sorted.where((w) => !w.mastered).toList(),
      WrongFilter.mastered => sorted.where((w) => w.mastered).toList(),
    };
    return RefreshIndicator(
      color: V3Colors.peach,
      onRefresh: _refresh,
      child: ListView(
        key: const ValueKey('wrong-list'),
        physics: const AlwaysScrollableScrollPhysics(),
        padding: const EdgeInsets.fromLTRB(20, 16, 20, 24),
        children: [
          Text('오답 노트', style: V3Text.title.copyWith(fontSize: 26)),
          const SizedBox(height: 16),
          _TodayCard(due: due, onStart: () => _startReview(due.length)),
          const SizedBox(height: 16),
          Row(
            children: [
              for (final f in WrongFilter.values) ...[
                _FilterChip(label: f.label, selected: f == _filter, onTap: () => setState(() => _filter = f)),
                const SizedBox(width: 8),
              ],
            ],
          ),
          const SizedBox(height: 14),
          if (all.isEmpty)
            const _Empty(title: '아직 틀린 단어가 없어요', message: '퍼즐에서 틀리거나 정답을 공개한 단어가\n여기에 모여요.')
          else if (shown.isEmpty)
            _Empty(
              title: _filter == WrongFilter.mastered ? '아직 숙달한 단어가 없어요' : '복습할 단어가 없어요',
              message: _filter == WrongFilter.mastered ? '복습 카드에서 두 번 알면 숙달이 돼요.' : '모두 숙달했어요!',
            )
          else
            Container(
              key: const ValueKey('wrong-words'),
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
              decoration: v3Box(radius: 20, borderWidth: 2.5),
              child: Column(
                children: [
                  for (final (i, w) in shown.indexed) ...[
                    if (i > 0) const DashedDivider(),
                    _WordRow(
                      word: w,
                      now: now,
                      open: _open.contains(w.wordId),
                      onTap: () => setState(() => _open.contains(w.wordId) ? _open.remove(w.wordId) : _open.add(w.wordId)),
                      onDelete: () => _delete(w),
                    ),
                  ],
                ],
              ),
            ),
        ],
      ),
    );
  }

  /// 오답 노트에서 빼기: 먼저 묻고, 지운 뒤 목록을 다시 받는다.
  Future<void> _delete(WrongWord w) async {
    final ok = await showV3Dialog<bool>(
      context,
      title: '${w.word}를 뺄까요?',
      message: '오답 노트와 복습 일정에서 빠져요.\n다시 틀리면 새로 들어와요.',
      cancelLabel: '그대로 두기',
      confirmLabel: '빼기',
      confirmValue: true,
    );
    if (ok != true || !mounted) return;
    final messenger = ScaffoldMessenger.of(context);
    try {
      await ref.read(attemptRepositoryProvider).deleteWrongWord(w.wordId);
      _open.remove(w.wordId);
      await _refresh();
      messenger
        ..hideCurrentSnackBar()
        ..showSnackBar(SnackBar(content: Text('${w.word}를 오답 노트에서 뺐어요.')));
    } on PuzzleFailure catch (e) {
      if (!mounted) return;
      if (e.loginExpired) return expireLogin(context, ref);
      messenger
        ..hideCurrentSnackBar()
        ..showSnackBar(SnackBar(content: Text('빼지 못했어요. ${e.message}')));
    }
  }

  void _startReview(int due) {
    if (due > 0) {
      context.push(Routes.review);
      return;
    }
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(const SnackBar(content: Text('오늘 복습할 단어가 없어요.'), behavior: SnackBarBehavior.floating));
  }
}

/// 오늘 복습할 단어 카드 (라벤더).
class _TodayCard extends StatelessWidget {
  const _TodayCard({required this.due, required this.onStart});

  final List<WrongWord> due;
  final VoidCallback onStart;

  @override
  Widget build(BuildContext context) {
    final box1 = due.where((w) => w.box == 1).length, box2 = due.length - box1;
    return Container(
      padding: const EdgeInsets.fromLTRB(18, 16, 18, 16),
      decoration: v3Box(color: V3Colors.lavender, radius: 20, borderWidth: 2.5),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('오늘 복습할 단어', style: V3Text.caption.copyWith(fontFamily: V3Fonts.jua, color: V3Colors.cocoa)),
                    const SizedBox(height: 2),
                    Text('${due.length}개', key: const ValueKey('wrong-due-count'), style: V3Text.title.copyWith(fontSize: 34)),
                    const SizedBox(height: 2),
                    Text('상자 1: $box1개 · 상자 2: $box2개', style: V3Text.caption.copyWith(fontFamily: V3Fonts.jua, color: V3Colors.cocoa)),
                  ],
                ),
              ),
              const CatImage('curl_cream', height: 52),
            ],
          ),
          const SizedBox(height: 12),
          Container(
            height: 48,
            decoration: v3Box(color: V3Colors.peach, radius: 16, borderWidth: 2.5),
            child: Material(
              type: MaterialType.transparency,
              child: InkWell(
                key: const ValueKey('wrong-start-review'),
                borderRadius: BorderRadius.circular(16),
                onTap: onStart,
                child: Center(child: Text('복습 시작', style: V3Text.button.copyWith(color: Colors.white, fontSize: 17))),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _FilterChip extends StatelessWidget {
  const _FilterChip({required this.label, required this.selected, required this.onTap});

  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      button: true,
      selected: selected,
      child: Container(
        decoration: v3Box(color: selected ? V3Colors.butter : V3Colors.paper, radius: 18),
        child: Material(
          type: MaterialType.transparency,
          child: InkWell(
            borderRadius: BorderRadius.circular(18),
            onTap: onTap,
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
              child: Text(label, style: V3Text.button.copyWith(fontSize: 14)),
            ),
          ),
        ),
      ),
    );
  }
}

class _WordRow extends StatelessWidget {
  const _WordRow({required this.word, required this.now, required this.open, required this.onTap, required this.onDelete});

  final WrongWord word;
  final DateTime now;
  final bool open;
  final VoidCallback onTap;

  /// 펼친 단어의 "오답 노트에서 빼기".
  final VoidCallback onDelete;

  @override
  Widget build(BuildContext context) {
    final w = word;
    final (label, color) = switch (w.statusAt(now)) {
      ReviewStatus.due => ('오늘', V3Colors.apricot),
      ReviewStatus.upcoming => ('${w.daysUntilReview(now)}일 뒤', const Color(0xFFBCD7F7)),
      ReviewStatus.mastered => ('숙달', V3Colors.mint),
    };
    return InkWell(
      key: ValueKey('wrong-${w.word}'),
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 10),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(w.word, style: V3Text.word(17)),
                      if (w.meaningKo != null) ...[
                        const SizedBox(height: 3),
                        Text(
                          w.meaningKo!,
                          maxLines: open ? null : 1,
                          overflow: open ? null : TextOverflow.ellipsis,
                          style: V3Text.caption.copyWith(fontSize: 13.5),
                        ),
                      ],
                    ],
                  ),
                ),
                const SizedBox(width: 8),
                Column(
                  crossAxisAlignment: CrossAxisAlignment.end,
                  children: [
                    _Chip(label: label, color: color),
                    const SizedBox(height: 4),
                    Text('오답 ${w.wrongCount}회', style: V3Text.caption.copyWith(fontSize: 11.5)),
                  ],
                ),
              ],
            ),
            if (open) ...[
              const SizedBox(height: 10),
              if (w.definitionEn != null) _Detail(label: '영어 정의', text: w.definitionEn!),
              if (w.example != null) _Detail(label: '예문', text: w.example!, highlight: w.word),
              if (w.example != null && w.exampleKo != null) _Detail(label: '예문 해석', text: w.exampleKo!),
              if (w.definitionEn == null && w.example == null) const _Detail(label: '설명', text: '아직 영어 정의와 예문이 없어요.'),
              Align(
                alignment: Alignment.centerRight,
                child: TextButton.icon(
                  key: ValueKey('wrong-delete-${w.word}'),
                  onPressed: onDelete,
                  style: TextButton.styleFrom(
                    foregroundColor: V3Colors.cocoaMuted,
                    minimumSize: const Size(0, 36),
                    padding: const EdgeInsets.symmetric(horizontal: 8),
                    tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                  ),
                  icon: const Icon(Icons.delete_outline, size: 18),
                  label: const Text('오답 노트에서 빼기'),
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

class _Detail extends StatelessWidget {
  const _Detail({required this.label, required this.text, this.highlight});

  final String label;
  final String text;

  /// 예문에서 굵게 보여 줄 단어 (대소문자 무시).
  final String? highlight;

  @override
  Widget build(BuildContext context) {
    final base = V3Text.body.copyWith(fontSize: 14);
    final spans = <TextSpan>[];
    final h = highlight;
    if (h == null || h.contains('?')) {
      spans.add(TextSpan(text: text));
    } else {
      final re = RegExp(RegExp.escape(h), caseSensitive: false);
      var at = 0;
      for (final m in re.allMatches(text)) {
        spans.add(TextSpan(text: text.substring(at, m.start)));
        spans.add(TextSpan(text: m.group(0), style: const TextStyle(fontWeight: FontWeight.w700, color: V3Colors.peach)));
        at = m.end;
      }
      spans.add(TextSpan(text: text.substring(at)));
    }
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(label, style: V3Text.caption.copyWith(fontFamily: V3Fonts.jua, fontSize: 12)),
          const SizedBox(height: 2),
          Text.rich(TextSpan(style: base, children: spans)),
        ],
      ),
    );
  }
}

class _Chip extends StatelessWidget {
  const _Chip({required this.label, required this.color});

  final String label;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
      decoration: BoxDecoration(
        color: color,
        borderRadius: BorderRadius.circular(11),
        border: Border.all(color: V3Colors.cocoa, width: 1.5),
      ),
      child: Text(label, style: V3Text.button.copyWith(fontSize: 12)),
    );
  }
}

class _Empty extends StatelessWidget {
  const _Empty({required this.title, required this.message});

  final String title;
  final String message;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(20),
      decoration: v3Box(radius: 20, borderWidth: 2.5),
      child: Column(
        children: [
          const CatImage('sit_cream', height: 56),
          const SizedBox(height: 10),
          Text(title, style: V3Text.button.copyWith(fontSize: 17)),
          const SizedBox(height: 4),
          Text(message, textAlign: TextAlign.center, style: V3Text.caption),
          const SizedBox(height: 12),
          TextButton(onPressed: () => context.go(Routes.puzzles), child: const Text('퍼즐 풀러 가기')),
        ],
      ),
    );
  }
}
