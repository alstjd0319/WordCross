import 'dart:math' as math;

import 'package:flutter/services.dart';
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
import '../play/play_screen.dart' show ProgressGauge, letterFromKeyEvent;
import '../play/puzzle_repository.dart';
import '../play/widgets/letter_keyboard.dart';
import '../play/widgets/puzzle_grid.dart' show PuzzleGrid;
import 'review_reminder.dart';
import 'study.dart';
import 'study_providers.dart';

/// Figma v3 "4. 복습 · 입력 방식" (4-2a~4-2e, 12/08). 오답 노트에서 "복습 시작"으로 연다. 하단 메뉴 없이 root navigator에 올린다.
///
/// 카드: 상자, 한국어 뜻(없으면 영어 정의), 빈칸 예문. 아래 키보드로 단어를 입력해 확인한다.
/// - 맞히면 알았음, 두 번 틀리거나 "모르겠어요"를 누르면 몰랐음. 힌트를 쓰고 맞혀도 알았음 (12/08 결정).
/// - 힌트는 누를 때만 칸이 열려 예문 해석(`example_ko`)을 보여 준다. 해석이 없는 단어는 첫 글자를 알려 준다.
/// - "다음 카드"를 누를 때 서버(`review_word`)가 Leitner 상자를 옮긴다 (기획서 4장):
///   1번 상자 알았음 → 2번 상자, 3일 뒤 / 2번 상자 알았음 → 숙달 / 몰랐음 → 1번 상자, 내일.
///
/// 수십 장을 이어서 넘기므로 화면이 출렁이지 않게 한다 (사용자 결정, 12/08): 카드·답 자리·버튼 줄·키보드의
/// 크기와 위치는 어느 상태에서나 같고, 키보드는 결과 때도 사라지지 않고 흐려지기만 한다.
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

/// 틀린 답 상자 (Figma 4-2e).
const _wrongColor = Color(0xFFF9C5C1);

/// 확인은 두 번까지.
const _maxTries = 2;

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

class _ReviewSessionState extends ConsumerState<_ReviewSession> with SingleTickerProviderStateMixin {
  /// 확인해서 틀리면 글자 칸이 좌우로 흔들리고 틀린 글자에 빨간 테두리가 잠깐 생긴다 (풀이 화면과 같은 움직임).
  late final AnimationController _shake = AnimationController(vsync: this, duration: const Duration(milliseconds: 900));

  @override
  void dispose() {
    _shake.dispose();
    super.dispose();
  }

  int _index = 0;
  bool _sending = false;
  int _known = 0, _unknown = 0, _mastered = 0;

  // 지금 카드의 입력 상태: 칸마다 글자(빈 칸은 null)와 지금 칸. 풀이 화면처럼 칸을 눌러 고를 수 있다.
  late List<String?> _letters = _emptyLetters();
  int _cursor = 0;

  List<String?> _emptyLetters() => List.filled(_card.word.length, null);
  bool get _full => !_letters.contains(null);

  /// 확인할 수 있음: 칸이 다 찼고, 방금 틀린 답과 같지 않다 (같은 답으로 두 번째 기회를 날리지 않게).
  bool get _canCheck => _full && (_tries.isEmpty || _letters.join() != _tries.last);

  /// 확인한 답 (틀린 것만 남는다: 맞히면 바로 결과로 간다).
  final List<String> _tries = [];
  bool _hint = false;

  /// 방금 확인한 답이 틀림. 글자를 고치면 풀린다.
  bool _wrong = false;

  /// 결과: null 이면 아직 입력 중, true 알았음, false 몰랐음.
  bool? _result;

  /// 응답을 받지 못한 요청 (카드, 알았음 여부, 요청 번호). 다시 보낼 때 같은 번호를 써서 두 번 옮겨지지 않게 한다.
  ({int wordId, bool known, String requestId})? _pending;

  List<ReviewCard> get _cards => widget.deck.cards;
  bool get _done => _index >= _cards.length;
  ReviewCard get _card => _cards[_index];
  bool get _isLast => _index == _cards.length - 1;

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
      if (!_done) _letters = _emptyLetters();
      _cursor = 0;
      _tries.clear();
      _hint = false;
      _wrong = false;
      _result = null;
      _pending = null;
    });
    _shake.reset();
    if (_done) _refreshStudy();
  }

  /// 풀이 화면과 같은 규칙: 지금 칸에 쓰고(있던 글자는 바꾼다) 다음 칸으로. 마지막 칸에서는 머문다.
  void _type(String letter) {
    if (_result != null) return;
    setState(() {
      _letters[_cursor] = letter;
      if (_cursor < _letters.length - 1) _cursor++;
      _wrong = false;
    });
  }

  /// 지금 칸에 글자가 있으면 지우고, 비어 있으면 앞 칸으로 가서 지운다.
  void _backspace() {
    if (_result != null) return;
    if (_letters[_cursor] == null && _cursor == 0) return;
    setState(() {
      if (_letters[_cursor] == null) _cursor--;
      _letters[_cursor] = null;
      _wrong = false;
    });
  }

  /// 칸을 눌러(또는 ←/→ 로) 지금 칸을 옮긴다. 중간 글자만 고칠 때.
  void _moveTo(int i) {
    if (_result != null || i < 0 || i >= _letters.length || i == _cursor) return;
    setState(() => _cursor = i);
  }

  void _check() {
    if (_result != null || !_canCheck) return;
    final answer = _letters.join();
    setState(() {
      if (answer == _card.word) {
        _result = true;
      } else {
        _tries.add(answer);
        if (_tries.length >= _maxTries) {
          _result = false;
        } else {
          _wrong = true;
        }
      }
    });
    if (answer != _card.word) _shake.forward(from: 0);
  }

  void _dontKnow() {
    if (_result != null) return;
    setState(() => _result = false);
  }

  /// 결과를 서버에 보내고 다음 카드로 간다.
  Future<void> _send() async {
    final known = _result;
    if (_sending || _done || known == null) return;
    final card = _card;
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
      // 실제 키보드도 풀이 화면과 똑같이 받는다: 글자, 지우기, Enter(확인 / 결과 땐 다음 카드).
      child: Focus(
        autofocus: true,
        onKeyEvent: (node, event) => _onKey(event),
        child: _buildBody(context),
      ),
    );
  }

  /// 실제 키보드(에뮬레이터·데스크톱·테스트). 한글 입력 상태여도 키 위치로 알파벳을 정한다 ([letterFromKeyEvent]).
  KeyEventResult _onKey(KeyEvent event) {
    if (event is KeyUpEvent || _done) return KeyEventResult.ignored;
    final key = event.logicalKey;
    final letter = letterFromKeyEvent(event);
    if (letter != null) {
      _type(letter);
    } else if (key == LogicalKeyboardKey.backspace) {
      _backspace();
    } else if (key == LogicalKeyboardKey.arrowLeft || key == LogicalKeyboardKey.arrowRight) {
      _moveTo(_cursor + (key == LogicalKeyboardKey.arrowLeft ? -1 : 1));
    } else if (key == LogicalKeyboardKey.enter || key == LogicalKeyboardKey.numpadEnter) {
      // 길게 눌러 반복되는 Enter 로 확인과 다음 카드가 한꺼번에 눌리지 않게 처음 누를 때만.
      if (event is KeyDownEvent) _result == null ? _check() : _send();
    } else {
      return KeyEventResult.ignored;
    }
    return KeyEventResult.handled;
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
    final card = _card;
    final result = _result;
    // 작은 화면(568 높이 등)에서는 키를 낮춰 카드 자리를 남긴다.
    final keyHeight = MediaQuery.sizeOf(context).height < 700 ? 36.0 : 44.0;
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 4, 16, 10),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              V3IconButton(icon: Icons.close, tooltip: '닫기', onPressed: () => _close(context)),
              const SizedBox(width: 12),
              Expanded(
                child: Text(
                  '복습 ${_index + 1} / ${_cards.length}',
                  key: const ValueKey('review-progress-label'),
                  style: V3Text.title.copyWith(fontSize: 20),
                ),
              ),
              // 고양이는 머리줄 끝에 둔다 (게이지 끝을 가리지 않게, 12/08)
              const ExcludeSemantics(child: CatImage('sit_tabby', height: 40)),
            ],
          ),
          const SizedBox(height: 6),
          // 풀이 화면과 같은 이름표 달린 게이지: 끝낸 카드 / 전체 카드 (교수님 5주차 피드백)
          ProgressGauge(done: _index, total: _cards.length, unit: '장', gaugeKey: const ValueKey('review-progress')),
          const SizedBox(height: 10),
          Expanded(
            child: _CardView(
              card: card,
              letters: _letters,
              cursor: _cursor,
              onTapLetter: _moveTo,
              tries: _tries,
              hint: _hint,
              wrong: _wrong,
              result: result,
              shake: _shake,
            ),
          ),
          const SizedBox(height: 10),
          SizedBox(
            height: 48,
            child: result == null
                ? Row(
                    children: [
                      Expanded(
                        child: _Button(
                          key: const ValueKey('review-hint'),
                          icon: Icons.lightbulb_outline,
                          label: '힌트',
                          onTap: _hint ? null : () => setState(() => _hint = true),
                        ),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: _Button(
                          key: const ValueKey('review-dont-know'),
                          icon: Icons.visibility_outlined,
                          label: '모르겠어요',
                          onTap: _dontKnow,
                        ),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: _Button(
                          key: const ValueKey('review-check'),
                          label: '확인',
                          color: V3Colors.peach,
                          onTap: _canCheck ? _check : null,
                        ),
                      ),
                    ],
                  )
                : _Button(
                    key: const ValueKey('review-next'),
                    label: _sending ? '보내는 중' : (_isLast ? '결과 보기' : '다음 카드'),
                    color: V3Colors.peach,
                    onTap: _sending ? null : _send,
                  ),
          ),
          const SizedBox(height: 10),
          // 결과 때도 키보드 자리를 그대로 두고 흐리게만 한다.
          IgnorePointer(
            ignoring: result != null,
            child: AnimatedOpacity(
              opacity: result == null ? 1 : 0.4,
              duration: const Duration(milliseconds: 150),
              child: LetterKeyboard(onLetter: _type, onBackspace: _backspace, keyHeight: keyHeight),
            ),
          ),
        ],
      ),
    );
  }
}

/// 복습 카드 한 장. 크기는 화면이 정하고, 안의 내용이 달라져도 바뀌지 않는다.
class _CardView extends StatelessWidget {
  const _CardView({
    required this.card,
    required this.letters,
    required this.cursor,
    required this.onTapLetter,
    required this.tries,
    required this.hint,
    required this.wrong,
    required this.result,
    required this.shake,
  });

  final ReviewCard card;
  final List<String?> letters;
  final int cursor;
  final ValueChanged<int> onTapLetter;
  final List<String> tries;
  final bool hint;
  final bool wrong;
  final bool? result;
  final Animation<double> shake;

  @override
  Widget build(BuildContext context) {
    // 한국어 뜻이 없으면 영어 정의를 앞면 힌트로 쓴다 (정답 쪽에는 다시 쓰지 않는다).
    final meaning = card.meaningKo;
    final frontDefinition = meaning == null ? card.definitionEn : null;
    final example = card.exampleBlank ?? card.example;
    return Container(
      key: ValueKey('review-card-${card.wordId}'),
      padding: const EdgeInsets.fromLTRB(16, 14, 16, 14),
      decoration: v3Box(radius: 20, borderWidth: 2.5),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          // 뜻·예문·해석: 길면 이 안에서만 밀어 읽는다 (카드는 커지지 않는다).
          Expanded(
            child: SingleChildScrollView(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 3),
                    decoration: v3Box(color: V3Colors.butter, radius: 10, borderWidth: 1.5, shadow: false),
                    child: Text('상자 ${card.box}', style: V3Text.button.copyWith(fontSize: 13)),
                  ),
                  const SizedBox(height: 10),
                  Text(meaning != null ? '한국어 뜻' : '영어 정의', style: V3Text.caption),
                  const SizedBox(height: 2),
                  Text(meaning ?? frontDefinition ?? '뜻이 아직 없어요.', style: V3Text.title.copyWith(fontSize: 20)),
                  if (example != null) ...[
                    const SizedBox(height: 12),
                    Text('예문', style: V3Text.caption),
                    const SizedBox(height: 2),
                    // 빈칸 예문과 답을 채운 예문의 줄 수가 달라도 아래 힌트 칸이 움직이지 않게 3줄을 잡아 둔다.
                    ConstrainedBox(
                      constraints: const BoxConstraints(minHeight: 16 * 1.4 * 3),
                      child: _ExampleText(card: card, filled: result != null),
                    ),
                  ],
                  if (hint || (result != null && card.exampleKo != null)) ...[
                    const SizedBox(height: 10),
                    _ExplainSlot(card: card),
                  ],
                ],
              ),
            ),
          ),
          const SizedBox(height: 10),
          _AnswerArea(
            card: card,
            letters: letters,
            cursor: cursor,
            onTapLetter: onTapLetter,
            tries: tries,
            wrong: wrong,
            result: result,
            showDefinition: frontDefinition == null,
            shake: shake,
          ),
        ],
      ),
    );
  }
}

/// 예문. 답을 확인하면 빈칸 대신 정답이 든 원래 예문을 보여 주고 정답을 강조한다.
class _ExampleText extends StatelessWidget {
  const _ExampleText({required this.card, required this.filled});

  final ReviewCard card;
  final bool filled;

  static final _blank = RegExp(r'_{2,}');

  @override
  Widget build(BuildContext context) {
    final style = V3Text.body.copyWith(fontSize: 16, fontWeight: FontWeight.w600);
    final blank = card.exampleBlank;
    if (!filled) return Text(blank ?? card.example ?? '', key: const ValueKey('review-example'), style: style);
    final word = card.word.toLowerCase();
    final full = card.example ?? blank!.replaceFirst(_blank, word);
    // 정답이 문장 안에서 바뀐 꼴(leased 등)이면 찾지 못할 수 있다: 그때는 강조 없이 보여 준다.
    final m = RegExp(RegExp.escape(word), caseSensitive: false).firstMatch(full);
    return Text.rich(
      key: const ValueKey('review-example'),
      TextSpan(
        style: style,
        children: m == null
            ? [TextSpan(text: full)]
            : [
                TextSpan(text: full.substring(0, m.start)),
                TextSpan(text: m.group(0), style: const TextStyle(color: V3Colors.peach)),
                TextSpan(text: full.substring(m.end)),
              ],
      ),
    );
  }
}

/// 힌트 칸 (Figma panel/예문 해설). 힌트를 눌렀을 때만 보인다 (사용자 결정, 12/08: 빈 자리 상자는 두지 않음).
/// 답 자리는 카드 아래에 붙어 있어서, 이 칸이 나타나도 카드·답 자리 크기와 위치는 그대로다.
/// 예문 해석(`example_ko`)이 있으면 해석, 없으면 첫 글자. 결과 때는 해석이 있을 때만 연다.
class _ExplainSlot extends StatelessWidget {
  const _ExplainSlot({required this.card});

  final ReviewCard card;

  @override
  Widget build(BuildContext context) {
    final ko = card.exampleKo;
    final (label, text) = ko != null ? ('예문 해석', ko) : ('힌트', '첫 글자: ${card.word.isEmpty ? '' : card.word[0]}');
    return Container(
      key: const ValueKey('review-explain'),
      width: double.infinity,
      padding: const EdgeInsets.fromLTRB(12, 10, 12, 10),
      decoration: v3Box(color: const Color(0xFFFFF3D5), radius: 14, borderWidth: 2, shadow: false),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(label, style: V3Text.caption.copyWith(fontSize: 12)),
          const SizedBox(height: 4),
          Text(text, style: V3Text.body),
        ],
      ),
    );
  }
}

/// 답 자리: 제목 · 글자 칸 · 보조 줄 · 영어 정의 네 줄. 입력 중이든 결과든 높이가 같다.
class _AnswerArea extends StatelessWidget {
  const _AnswerArea({
    required this.card,
    required this.letters,
    required this.cursor,
    required this.onTapLetter,
    required this.tries,
    required this.wrong,
    required this.result,
    required this.showDefinition,
    required this.shake,
  });

  final ReviewCard card;
  final List<String?> letters;
  final int cursor;
  final ValueChanged<int> onTapLetter;
  final List<String> tries;
  final bool wrong;
  final bool? result;
  final bool showDefinition;
  final Animation<double> shake;

  static const height = 150.0;

  /// 방금 틀린 답에서 틀린 글자 (Figma 4-2c, 민성 제안서): 고치기 전까지 그 글자만 빨갛다.
  /// 지우거나 다른 글자로 바꾸면 그 칸은 풀린다.
  bool _wrongAt(int i) {
    if (result != null || tries.isEmpty || letters[i] == null) return false;
    final last = tries.last;
    return i < last.length && letters[i] == last[i] && letters[i] != card.word[i];
  }

  @override
  Widget build(BuildContext context) {
    final n = card.word.length;
    final (Color color, String title, String sub) = switch (result) {
      true => (V3Colors.mint, '정답이에요!', card.box >= 2 ? '알았음 · 숙달한 단어가 돼요' : '알았음 · 3일 뒤에 다시 나와요'),
      false => (
          _wrongColor,
          '정답은 ${card.word}예요',
          tries.isEmpty ? '몰랐음 · 내일 다시 나와요' : '내가 쓴 답: ${tries.join(' → ')} · 내일 다시 나와요',
        ),
      // 한 번 틀린 뒤에는 글자를 고치는 동안에도 남은 기회를 보여 준다 (제목은 방금 틀렸을 때만 빨갛다).
      null when tries.isNotEmpty => (V3Colors.cream, '아니에요. 한 번 더 해 볼까요?', '기회 ${_maxTries - tries.length}번 남음 · 틀린 글자를 고쳐서 다시 확인해요'),
      null => (V3Colors.cream, '뜻에 맞는 단어를 입력해요', '$n글자 · 확인은 $_maxTries번까지 할 수 있어요'),
    };
    final definition = result != null && showDefinition ? card.definitionEn : null;
    final shown = result != null ? card.word.split('') : letters;
    final typed = letters.whereType<String>().length;
    return Container(
      key: const ValueKey('review-answer'),
      height: height,
      padding: const EdgeInsets.fromLTRB(12, 10, 12, 8),
      decoration: v3Box(
        color: color,
        radius: 16,
        borderWidth: 2,
        borderColor: result == null ? V3Colors.cocoaMuted.withValues(alpha: 0.55) : V3Colors.cocoa,
        shadow: false,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _OneLine(
            title,
            key: const ValueKey('review-answer-title'),
            style: V3Text.button.copyWith(fontSize: 15, color: wrong && result == null ? PuzzleGrid.errorRed : V3Colors.cocoa),
          ),
          const SizedBox(height: 6),
          Semantics(
            label: result != null ? '정답 ${card.word}' : '입력한 글자 ${letters.map((l) => l ?? '_').join()}, $typed / $n',
            excludeSemantics: true,
            child: LayoutBuilder(
              builder: (context, box) {
                const gap = 5.0;
                final size = math.min(38.0, (box.maxWidth - gap * (n - 1)) / n).floorToDouble();
                return SizedBox(
                  height: 38,
                  // 풀이 화면과 같은 흔들림: 앞쪽 절반에 좌우로 흔들리고, 빨간 테두리는 끝으로 갈수록 옅어진다.
                  child: AnimatedBuilder(
                    animation: shake,
                    builder: (context, _) {
                      final t = shake.value;
                      final moving = t > 0 && t < 1;
                      final wiggle = moving && t < 0.5 ? math.sin(t * 2 * math.pi * 4) * (1 - t * 2) * size * 0.1 : 0.0;
                      final fade = !moving ? 0.0 : (t < 0.6 ? 1.0 : (1 - t) / 0.4);
                      return Transform.translate(
                        offset: Offset(wiggle, 0),
                        child: Row(
                          children: [
                            for (var i = 0; i < n; i++) ...[
                              if (i > 0) const SizedBox(width: gap),
                              // 풀이 화면처럼 칸을 눌러 지금 칸을 고른다 (중간 글자만 고칠 때).
                              GestureDetector(
                                behavior: HitTestBehavior.opaque,
                                onTap: result == null ? () => onTapLetter(i) : null,
                                child: _LetterBox(
                                  key: ValueKey('review-letter-$i'),
                                  size: size,
                                  letter: shown[i],
                                  current: result == null && i == cursor,
                                  wrong: _wrongAt(i),
                                  errorBorder: _wrongAt(i) ? fade : 0,
                                ),
                              ),
                            ],
                          ],
                        ),
                      );
                    },
                  ),
                );
              },
            ),
          ),
          const SizedBox(height: 6),
          _OneLine(sub, key: const ValueKey('review-answer-sub'), style: V3Text.caption.copyWith(fontSize: 12)),
          const SizedBox(height: 4),
          // 영어 정의: 결과 때만 글자를 넣고 자리는 늘 잡아 둔다 (두 줄까지).
          Expanded(
            child: Text(
              definition ?? '',
              key: const ValueKey('review-answer-definition'),
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: V3Text.body.copyWith(fontSize: 13, height: 1.25),
            ),
          ),
        ],
      ),
    );
  }
}

/// 한 줄에 다 들어가게 필요하면 글자를 줄인다 (답 자리 높이를 지키려고).
class _OneLine extends StatelessWidget {
  const _OneLine(this.text, {super.key, required this.style});

  final String text;
  final TextStyle style;

  @override
  Widget build(BuildContext context) {
    return FittedBox(
      fit: BoxFit.scaleDown,
      alignment: Alignment.centerLeft,
      child: Text(text, maxLines: 1, style: style),
    );
  }
}

class _LetterBox extends StatelessWidget {
  const _LetterBox({
    super.key,
    required this.size,
    this.letter,
    this.current = false,
    this.wrong = false,
    this.errorBorder = 0,
  });

  final double size;
  final String? letter;
  final bool current;
  final bool wrong;

  /// 틀렸을 때 잠깐 얹는 빨간 테두리의 진하기 (0 이면 없음).
  final double errorBorder;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: size,
      height: size,
      alignment: Alignment.center,
      decoration: v3Box(
        // 지금 칸이 우선: 틀린 글자 칸을 골라도 고르고 있는 게 보이게 (글자는 빨간 채로).
        color: current ? V3Colors.butter : (wrong ? V3Colors.apricot : V3Colors.paper),
        radius: size * 0.25,
        borderWidth: 1.8,
        borderColor: letter == null && !current ? V3Colors.cocoaMuted.withValues(alpha: 0.5) : V3Colors.cocoa,
        shadow: false,
      ),
      foregroundDecoration: errorBorder > 0
          ? BoxDecoration(
              borderRadius: BorderRadius.circular(size * 0.25),
              border: Border.all(color: PuzzleGrid.errorRed.withValues(alpha: errorBorder), width: 2.5),
            )
          : null,
      child: Text(letter ?? '', style: V3Text.word(size * 0.5, color: wrong ? PuzzleGrid.errorRed : V3Colors.cocoa)),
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
          SizedBox(
            height: 52,
            child: _Button(key: const ValueKey('review-close'), label: '오답 노트로', color: V3Colors.peach, onTap: onClose),
          ),
        ],
      ),
    );
  }
}

/// 버튼. 높이는 감싸는 쪽이 정한다.
class _Button extends StatelessWidget {
  const _Button({super.key, required this.label, required this.onTap, this.icon, this.color = V3Colors.paper});

  final String label;
  final IconData? icon;
  final VoidCallback? onTap;
  final Color color;

  @override
  Widget build(BuildContext context) {
    final enabled = onTap != null;
    final fg = enabled ? V3Colors.cocoa : V3Colors.cocoaMuted;
    return Semantics(
      button: true,
      enabled: enabled,
      label: label,
      excludeSemantics: true,
      child: Container(
        decoration: v3Box(color: enabled ? color : Color.lerp(color, V3Colors.cream, 0.5)!, radius: 15, borderWidth: 2.5),
        child: Material(
          type: MaterialType.transparency,
          child: InkWell(
            borderRadius: BorderRadius.circular(15),
            onTap: onTap,
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 6),
              child: Center(
                child: FittedBox(
                  fit: BoxFit.scaleDown,
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      if (icon != null) ...[Icon(icon, size: 18, color: fg), const SizedBox(width: 4)],
                      Text(label, style: V3Text.button.copyWith(fontSize: 16, color: fg)),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
