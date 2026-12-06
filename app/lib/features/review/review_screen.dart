import 'dart:math' as math;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/router.dart';
import '../../app/theme.dart';
import '../../shared/widgets.dart';
import '../auth/login_expired.dart';
import '../play/attempt.dart' show newRequestId;
import '../play/attempt_repository.dart';
import '../play/play_providers.dart';
import '../play/puzzle_repository.dart';
import 'review_reminder.dart';
import 'study.dart';
import 'study_providers.dart';

/// Figma v3 4-2 복습 카드 (5주차). 오답 노트에서 "복습 시작"으로 연다. 하단 메뉴 없이 root navigator에 올린다.
///
/// 카드 앞면: 상자, 한국어 뜻(없으면 영어 정의), 예문 빈칸. "정답 보기"를 누르면 정답 철자와 영어 정의가 나오고
/// "몰랐음 / 알았음"을 고른다. 고를 때마다 서버(`review_word`)가 Leitner 상자를 옮긴다 (기획서 4장):
/// 1번 상자 알았음 → 2번 상자, 3일 뒤 / 2번 상자 알았음 → 숙달 / 몰랐음 → 1번 상자, 내일.
class ReviewScreen extends ConsumerWidget {
  const ReviewScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final deck = ref.watch(reviewDeckProvider);
    ref.listen(reviewDeckProvider, (_, next) {
      if (next.error case PuzzleFailure(loginExpired: true)) expireLogin(context, ref);
    });
    return Scaffold(
      backgroundColor: V3Colors.cream,
      body: SafeArea(
        child: switch (deck) {
          AsyncData(:final value) when value.cards.isEmpty => _Empty(deck: value),
          AsyncData(:final value) => _ReviewSession(deck: value),
          AsyncError(:final error) => LoadErrorView(
              message: error is PuzzleFailure ? error.message : '복습 카드를 불러오지 못했어요.',
              onRetry: () => ref.invalidate(reviewDeckProvider),
            ),
          _ => const Center(child: CircularProgressIndicator(color: V3Colors.peach)),
        },
      ),
    );
  }
}

void _close(BuildContext context) => context.canPop() ? context.pop() : context.go(Routes.wrongNotes);

/// 오늘 복습할 카드가 없음.
class _Empty extends StatelessWidget {
  const _Empty({required this.deck});

  final ReviewDeck deck;

  @override
  Widget build(BuildContext context) {
    return _Finished(
      title: '오늘 복습할 단어가 없어요',
      lines: ['퍼즐에서 틀린 단어는 다음 날 복습 카드로 나와요.'],
      onClose: () => _close(context),
    );
  }
}

class _ReviewSession extends ConsumerStatefulWidget {
  const _ReviewSession({required this.deck});

  final ReviewDeck deck;

  @override
  ConsumerState<_ReviewSession> createState() => _ReviewSessionState();
}

class _ReviewSessionState extends ConsumerState<_ReviewSession> {
  int _index = 0;
  bool _revealed = false;
  bool _sending = false;
  int _known = 0, _unknown = 0, _mastered = 0;

  /// 응답을 받지 못한 요청 (카드, 알았음 여부, 요청 번호). 다시 보낼 때 같은 번호를 써서 두 번 옮겨지지 않게 한다.
  ({int wordId, bool known, String requestId})? _pending;

  List<ReviewCard> get _cards => widget.deck.cards;
  bool get _done => _index >= _cards.length;

  bool _refreshed = false;

  /// 한 장이라도 복습했으면 오답 노트·통계·복습 알림을 다시 받게 한다. 다 끝냈을 때와 화면을 닫을 때 한 번.
  /// (dispose 안에서는 위젯 트리가 잠겨 있어 provider 를 무효화할 수 없다.)
  void _refreshStudy() {
    if (_refreshed || _known + _unknown == 0) return;
    _refreshed = true;
    ref
      ..invalidate(wrongWordsProvider)
      ..invalidate(myStatsProvider)
      ..invalidate(reviewReminderProvider);
  }

  void _next() {
    setState(() {
      _index++;
      _revealed = false;
      _pending = null;
    });
    if (_done) _refreshStudy();
  }

  Future<void> _answer(bool known) async {
    if (_sending || _done) return;
    final card = _cards[_index];
    final p = _pending;
    final request = p != null && p.wordId == card.wordId && p.known == known
        ? p
        : (wordId: card.wordId, known: known, requestId: newRequestId());
    _pending = request;
    setState(() => _sending = true);
    final messenger = ScaffoldMessenger.of(context);
    try {
      final r = await ref.read(studyRepositoryProvider).reviewWord(wordId: card.wordId, known: known, requestId: request.requestId);
      if (!mounted) return;
      known ? _known++ : _unknown++;
      if (r.mastered && r.counted) _mastered++;
      setState(() => _sending = false);
      _next();
    } on AttemptFailure catch (e) {
      if (!mounted) return;
      setState(() => _sending = false);
      switch (e.error) {
        case AttemptError.notAuthenticated:
          await expireLogin(context, ref);
        case AttemptError.cardGone:
          // 다른 기기에서 빼거나 숙달한 단어: 넘긴다.
          messenger.showSnackBar(SnackBar(content: Text('${card.word}: ${e.message}')));
          _next();
        default:
          // 연결 실패 등: 같은 카드에 머물고, 다시 누르면 같은 요청 번호로 보낸다.
          messenger
            ..hideCurrentSnackBar()
            ..showSnackBar(SnackBar(content: Text(e.message)));
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    // 닫기·뒤로 가기로 중간에 나가도 그때까지 복습한 것을 반영한다.
    return PopScope(
      onPopInvokedWithResult: (didPop, _) {
        if (didPop) _refreshStudy();
      },
      child: _buildBody(context),
    );
  }

  Widget _buildBody(BuildContext context) {
    if (_done) {
      return _Finished(
        title: '복습 끝!',
        lines: [
          '알았음 $_known개 · 몰랐음 $_unknown개',
          if (_mastered > 0) '숙달한 단어 $_mastered개',
          if (widget.deck.dueCount > _cards.length) '남은 복습 카드는 다시 "복습 시작"으로 이어서 볼 수 있어요.',
        ],
        onClose: () => _close(context),
      );
    }
    final card = _cards[_index];
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              V3IconButton(icon: Icons.close, tooltip: '닫기', onPressed: () => _close(context)),
              const SizedBox(width: 12),
              Text(
                '복습 ${_index + 1} / ${_cards.length}',
                key: const ValueKey('review-progress-label'),
                style: V3Text.title.copyWith(fontSize: 20),
              ),
            ],
          ),
          const SizedBox(height: 12),
          _Bar(value: _index / _cards.length),
          const SizedBox(height: 12),
          Expanded(child: _CardView(card: card, revealed: _revealed, onReveal: () => setState(() => _revealed = true))),
          const SizedBox(height: 8),
          SizedBox(
            height: 36,
            child: Center(
              child: Text(
                _revealed
                    ? (card.box >= 2 ? '\'알았음\'을 고르면 숙달돼요. \'몰랐음\'은 내일 다시 나와요.' : '\'알았음\'을 고르면 3일 뒤에, \'몰랐음\'은 내일 다시 나와요.')
                    : '뜻과 예문을 보고 단어를 떠올린 뒤 정답을 확인해요.',
                style: V3Text.caption,
                textAlign: TextAlign.center,
              ),
            ),
          ),
          const SizedBox(height: 6),
          if (!_revealed)
            _Button(
              key: const ValueKey('review-reveal'),
              label: '정답 보기',
              color: V3Colors.peach,
              onTap: () => setState(() => _revealed = true),
            )
          else
            Row(
              children: [
                Expanded(
                  child: _Button(
                    key: const ValueKey('review-unknown'),
                    label: _sending && _pending?.known == false ? '보내는 중' : '몰랐음',
                    onTap: _sending ? null : () => _answer(false),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: _Button(
                    key: const ValueKey('review-known'),
                    label: _sending && _pending?.known == true ? '보내는 중' : '알았음',
                    color: V3Colors.peach,
                    onTap: _sending ? null : () => _answer(true),
                  ),
                ),
              ],
            ),
        ],
      ),
    );
  }
}

/// 복습 카드 한 장.
class _CardView extends StatelessWidget {
  const _CardView({required this.card, required this.revealed, required this.onReveal});

  final ReviewCard card;
  final bool revealed;
  final VoidCallback onReveal;

  @override
  Widget build(BuildContext context) {
    // 한국어 뜻이 없으면 영어 정의를 앞면 힌트로 쓴다 (정답 쪽에는 다시 쓰지 않는다).
    final meaning = card.meaningKo;
    final frontDefinition = meaning == null ? card.definitionEn : null;
    return Container(
      key: ValueKey('review-card-${card.wordId}'),
      padding: const EdgeInsets.fromLTRB(18, 16, 18, 14),
      decoration: v3Box(radius: 20, borderWidth: 2.5),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 3),
            decoration: v3Box(color: V3Colors.butter, radius: 10, borderWidth: 1.5, shadow: false),
            child: Text('상자 ${card.box}', style: V3Text.button.copyWith(fontSize: 13)),
          ),
          const SizedBox(height: 12),
          Expanded(
            child: SingleChildScrollView(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(meaning != null ? '한국어 뜻' : '영어 정의', style: V3Text.caption),
                  const SizedBox(height: 2),
                  Text(meaning ?? frontDefinition ?? '뜻이 아직 없어요.', style: V3Text.title.copyWith(fontSize: 21)),
                  if (card.exampleBlank != null) ...[
                    const SizedBox(height: 14),
                    Text('예문', style: V3Text.caption),
                    const SizedBox(height: 2),
                    Text(card.exampleBlank!, style: V3Text.body.copyWith(fontSize: 16, fontWeight: FontWeight.w600)),
                  ],
                ],
              ),
            ),
          ),
          const SizedBox(height: 10),
          if (revealed)
            _Answer(card: card, showDefinition: frontDefinition == null)
          else
            Semantics(
              button: true,
              label: '정답 보기',
              excludeSemantics: true,
              child: GestureDetector(
                onTap: onReveal,
                child: Container(
                  height: 86,
                  alignment: Alignment.center,
                  decoration: v3Box(color: V3Colors.cream, radius: 16, borderWidth: 1.5, borderColor: V3Colors.cocoaMuted, shadow: false),
                  child: Text('${card.word.length}글자 · 눌러서 정답 보기', style: V3Text.button.copyWith(color: V3Colors.cocoaMuted)),
                ),
              ),
            ),
        ],
      ),
    );
  }
}

/// 정답: 글자 칸과 영어 정의 (민트).
class _Answer extends StatelessWidget {
  const _Answer({required this.card, required this.showDefinition});

  final ReviewCard card;
  final bool showDefinition;

  @override
  Widget build(BuildContext context) {
    final definition = showDefinition ? card.definitionEn : null;
    return Stack(
      clipBehavior: Clip.none,
      children: [
        Container(
          key: const ValueKey('review-answer'),
          width: double.infinity,
          padding: const EdgeInsets.fromLTRB(14, 10, 14, 12),
          decoration: v3Box(color: V3Colors.mint, radius: 16, borderWidth: 2, shadow: false),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('정답', style: V3Text.button.copyWith(fontSize: 13)),
              const SizedBox(height: 6),
              Semantics(
                label: '정답 ${card.word}',
                excludeSemantics: true,
                child: LayoutBuilder(
                  builder: (context, box) {
                    const gap = 5.0;
                    final n = card.word.length;
                    final size = math.min(40.0, (box.maxWidth - gap * (n - 1)) / n).floorToDouble();
                    return Row(
                      children: [
                        for (var i = 0; i < n; i++) ...[
                          if (i > 0) const SizedBox(width: gap),
                          Container(
                            width: size,
                            height: size,
                            alignment: Alignment.center,
                            decoration: v3Box(radius: size * 0.25, borderWidth: 1.8, shadow: false),
                            child: Text(card.word[i], style: V3Text.word(size * 0.5)),
                          ),
                        ],
                      ],
                    );
                  },
                ),
              ),
              if (definition != null) ...[
                const SizedBox(height: 8),
                Text(definition, style: V3Text.body.copyWith(fontSize: 14)),
              ],
            ],
          ),
        ),
        const Positioned(right: 4, top: -40, child: CatImage('sit_tabby', height: 46)),
      ],
    );
  }
}

/// 복습을 마침 / 복습할 카드 없음.
class _Finished extends StatelessWidget {
  const _Finished({required this.title, required this.lines, required this.onClose});

  final String title;
  final List<String> lines;
  final VoidCallback onClose;

  @override
  Widget build(BuildContext context) {
    return Padding(
      key: const ValueKey('review-done'),
      padding: const EdgeInsets.all(24),
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const CatImage('loaf_calico', height: 72),
          const SizedBox(height: 16),
          Text(title, style: V3Text.title.copyWith(fontSize: 26), textAlign: TextAlign.center),
          const SizedBox(height: 10),
          for (final l in lines)
            Padding(
              padding: const EdgeInsets.only(bottom: 4),
              child: Text(l, style: V3Text.body, textAlign: TextAlign.center),
            ),
          const SizedBox(height: 24),
          _Button(key: const ValueKey('review-close'), label: '오답 노트로', color: V3Colors.peach, onTap: onClose),
        ],
      ),
    );
  }
}

class _Bar extends StatelessWidget {
  const _Bar({required this.value});

  final double value;

  @override
  Widget build(BuildContext context) {
    return Container(
      height: 12,
      decoration: v3Box(radius: 6, borderWidth: 1.5, shadow: false),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(6),
        child: Align(
          alignment: Alignment.centerLeft,
          child: AnimatedFractionallySizedBox(
            duration: const Duration(milliseconds: 250),
            widthFactor: value.clamp(0, 1),
            child: const ColoredBox(color: V3Colors.mint, child: SizedBox.expand()),
          ),
        ),
      ),
    );
  }
}

class _Button extends StatelessWidget {
  const _Button({super.key, required this.label, required this.onTap, this.color = V3Colors.paper});

  final String label;
  final VoidCallback? onTap;
  final Color color;

  @override
  Widget build(BuildContext context) {
    final enabled = onTap != null;
    return Semantics(
      button: true,
      enabled: enabled,
      child: Container(
        height: 52,
        decoration: v3Box(color: enabled ? color : Color.lerp(color, V3Colors.cream, 0.5)!, radius: 16, borderWidth: 2.5),
        child: Material(
          type: MaterialType.transparency,
          child: InkWell(
            borderRadius: BorderRadius.circular(16),
            onTap: onTap,
            child: Center(child: Text(label, style: V3Text.button.copyWith(fontSize: 17, color: enabled ? V3Colors.cocoa : V3Colors.cocoaMuted))),
          ),
        ),
      ),
    );
  }
}
