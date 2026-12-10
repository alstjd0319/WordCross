// 4주차: 오답 노트 화면 (Figma v3 4-1).
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:wordcross/features/play/attempt_repository.dart';
import 'package:wordcross/features/play/fake_attempt_repository.dart';
import 'package:wordcross/features/play/fake_puzzle_repository.dart';
import 'package:wordcross/features/play/supabase_attempt_repository.dart';
import 'package:wordcross/features/wrong_notes/wrong_word.dart';

import 'check_submit_test.dart' show openPlay;
import 'fixtures/test_puzzles.dart';
import 'puzzle_list_test.dart' show openPuzzleTab;
import 'result_screen_test.dart' show solveSomeAndSubmit;

/// 정해 둔 오답 노트를 돌려주는 저장소. 빼기도 받는다.
class WrongNotesStub extends FakeAttemptRepository {
  WrongNotesStub(List<WrongWord> words)
      : words = [...words],
        super(FakePuzzleRepository(puzzles: testPuzzles));

  final List<WrongWord> words;
  final deleted = <int>[];

  /// 빼기가 실패하게 한다 (연결 끊김).
  bool failDelete = false;

  @override
  Future<List<WrongWord>> wrongWords() async => [...words];

  @override
  Future<void> deleteWrongWord(int wordId) async {
    if (failDelete) throw AttemptFailure(AttemptError.network);
    deleted.add(wordId);
    words.removeWhere((w) => w.wordId == wordId);
  }
}

WrongWord ww(String word, {int days = 0, int box = 1, int wrong = 1, bool mastered = false, String? meaning}) => WrongWord(
      wordId: word.hashCode,
      word: word,
      meaningKo: meaning ?? '$word 뜻',
      definitionEn: 'Definition of $word',
      example: 'We use the $word here.',
      wrongCount: wrong,
      box: box,
      mastered: mastered,
      nextReviewAt: DateTime.now().add(Duration(days: days, minutes: days == 0 ? -1 : 0)),
    );

Future<WrongNotesStub> openWrongNotes(WidgetTester tester, List<WrongWord> words) async {
  final repo = WrongNotesStub(words);
  await openPuzzleTab(tester, FakePuzzleRepository(puzzles: testPuzzles), attempts: repo);
  await tester.tap(find.text('오답 노트').last);
  await tester.pumpAndSettle();
  return repo;
}

void main() {
  group('오답 단어', () {
    final now = DateTime(2026, 11, 30, 12);

    test('get_wrong_words 행을 읽는다', () {
      final w = WrongWord.fromJson({
        'word_id': 5, 'word': 'lease', 'meaning_ko': '임대하다', 'definition_en': ' ', 'example': 'They lease it.',
        'example_ko': '그들은 그것을 임대한다.',
        'wrong_count': 2, 'box': 2, 'next_review_at': '2026-12-03T00:00:00Z', 'mastered': false,
      });
      expect((w.word, w.meaningKo, w.definitionEn, w.exampleKo, w.wrongCount, w.box), ('LEASE', '임대하다', null, '그들은 그것을 임대한다.', 2, 2));
    });

    test('상태와 남은 날', () {
      final due = WrongWord(wordId: 1, word: 'A', nextReviewAt: now.subtract(const Duration(hours: 1)));
      final later = WrongWord(wordId: 2, word: 'B', nextReviewAt: now.add(const Duration(days: 3)));
      final done = WrongWord(wordId: 3, word: 'C', nextReviewAt: now, mastered: true);
      expect([due.statusAt(now), later.statusAt(now), done.statusAt(now)], [ReviewStatus.due, ReviewStatus.upcoming, ReviewStatus.mastered]);
      expect(later.daysUntilReview(now), 3);
    });

    test('순서: 오늘 → 가까운 복습일 → 숙달, 같으면 많이 틀린 순', () {
      final list = WrongWord.sorted([
        WrongWord(wordId: 1, word: 'MASTER', nextReviewAt: now, mastered: true),
        WrongWord(wordId: 2, word: 'LATER', nextReviewAt: now.add(const Duration(days: 3))),
        WrongWord(wordId: 3, word: 'SOON', nextReviewAt: now.add(const Duration(days: 1))),
        WrongWord(wordId: 4, word: 'DUEONE', nextReviewAt: now, wrongCount: 1),
        WrongWord(wordId: 5, word: 'DUETWO', nextReviewAt: now, wrongCount: 3),
      ], now);
      expect(list.map((w) => w.word), ['DUETWO', 'DUEONE', 'SOON', 'LATER', 'MASTER']);
    });

    test('Supabase: get_wrong_words 를 부른다', () async {
      final repo = SupabaseAttemptRepository((f, p) async {
        expect(f, 'get_wrong_words');
        return [
          {'word_id': 1, 'word': 'NOTE', 'next_review_at': '2026-12-01T00:00:00Z'},
        ];
      });
      expect((await repo.wrongWords()).single.word, 'NOTE');
    });

    test('가짜 저장소: 제출하면 틀린·못 푼 단어가 쌓이고, 다시 틀리면 횟수가 오른다', () async {
      final at = DateTime(2026, 11, 30, 9);
      final repo = FakeAttemptRepository(
        FakePuzzleRepository(puzzles: testPuzzles),
        isCorrect: testIsCorrect,
        answerOf: (_, id) => testAnswers[id],
        clock: () => at,
      );
      for (var round = 0; round < 2; round++) {
        final id = (await repo.start('beg-001')).attemptId;
        await repo.check(attemptId: id, clueId: 1, guess: 'BRANCH', requestId: 'r$round');
        await repo.finish(id);
      }
      final words = await repo.wrongWords();
      expect(words.length, 23); // 한 번에 맞힌 BRANCH 만 빠진다
      expect(words.any((w) => w.word == 'BRANCH'), isFalse);
      final mall = words.firstWhere((w) => w.word == 'MALL');
      expect((mall.wrongCount, mall.box, mall.nextReviewAt), (2, 1, at.add(const Duration(days: 1))));
    });
  });

  group('오답 노트 화면', () {
    testWidgets('오늘 복습할 단어 수와 상태별 표시', (tester) async {
      await openWrongNotes(tester, [
        ww('LEASE', box: 1),
        ww('INVOICE', box: 2, wrong: 3),
        ww('VENDOR', days: 3, box: 2),
        ww('SCHEDULE', mastered: true, wrong: 2),
      ]);
      expect(tester.widget<Text>(find.byKey(const ValueKey('wrong-due-count'))).data, '2개');
      expect(find.text('상자 1: 1개 · 상자 2: 1개'), findsOneWidget);
      expect(find.text('오늘'), findsNWidgets(2));
      expect(find.text('3일 뒤'), findsOneWidget);
      expect(find.text('숙달'), findsNWidgets(2)); // 필터 칩 + 표시
      expect(find.text('오답 3회'), findsOneWidget);
    });

    testWidgets('필터: 복습 예정은 숙달을 빼고, 숙달은 숙달만', (tester) async {
      await openWrongNotes(tester, [ww('LEASE'), ww('SCHEDULE', mastered: true)]);
      await tester.tap(find.text('복습 예정'));
      await tester.pumpAndSettle();
      expect(find.text('LEASE'), findsOneWidget);
      expect(find.text('SCHEDULE'), findsNothing);
      await tester.tap(find.text('숙달').first);
      await tester.pumpAndSettle();
      expect(find.text('LEASE'), findsNothing);
      expect(find.text('SCHEDULE'), findsOneWidget);
    });

    testWidgets('단어를 누르면 영어 정의와 예문을 펼친다', (tester) async {
      await openWrongNotes(tester, [ww('LEASE')]);
      expect(find.text('Definition of LEASE'), findsNothing);
      await tester.tap(find.byKey(const ValueKey('wrong-LEASE')));
      await tester.pumpAndSettle();
      expect(find.text('Definition of LEASE'), findsOneWidget);
      expect(find.text('We use the LEASE here.'), findsOneWidget);
      expect(find.text('예문 해석'), findsNothing); // 해석이 없는 단어
    });

    testWidgets('예문 해석이 있으면 예문 아래에 보여 준다', (tester) async {
      final word = WrongWord(
        wordId: 1,
        word: 'LEASE',
        example: 'We signed the lease.',
        exampleKo: '우리는 임대 계약서에 서명했다.',
        nextReviewAt: DateTime.now(),
      );
      await openWrongNotes(tester, [word]);
      expect(find.text('우리는 임대 계약서에 서명했다.'), findsNothing);
      await tester.tap(find.byKey(const ValueKey('wrong-LEASE')));
      await tester.pumpAndSettle();
      expect(find.text('예문 해석'), findsOneWidget);
      expect(find.text('우리는 임대 계약서에 서명했다.'), findsOneWidget);
    });

    testWidgets('펼친 단어는 먼저 묻고 오답 노트에서 뺄 수 있다', (tester) async {
      final repo = await openWrongNotes(tester, [ww('LEASE'), ww('MERGE')]);
      expect(find.byKey(const ValueKey('wrong-delete-LEASE')), findsNothing); // 펼쳐야 보인다
      await tester.tap(find.byKey(const ValueKey('wrong-LEASE')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('wrong-delete-LEASE')));
      await tester.pumpAndSettle();
      expect(find.text('LEASE 단어를 뺄까요?'), findsOneWidget);
      await tester.tap(find.text('그대로 두기'));
      await tester.pumpAndSettle();
      expect(repo.deleted, isEmpty);

      await tester.tap(find.byKey(const ValueKey('wrong-delete-LEASE')));
      await tester.pumpAndSettle();
      await tester.tap(find.text('빼기'));
      await tester.pumpAndSettle();
      expect(repo.deleted, ['LEASE'.hashCode]);
      expect(find.byKey(const ValueKey('wrong-LEASE')), findsNothing);
      expect(find.byKey(const ValueKey('wrong-MERGE')), findsOneWidget);
      expect(find.text('LEASE 단어를 오답 노트에서 뺐어요'), findsOneWidget);
    });

    testWidgets('빼지 못하면 알리고 단어는 그대로다', (tester) async {
      final repo = await openWrongNotes(tester, [ww('LEASE')]);
      repo.failDelete = true;
      await tester.tap(find.byKey(const ValueKey('wrong-LEASE')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('wrong-delete-LEASE')));
      await tester.pumpAndSettle();
      await tester.tap(find.text('빼기'));
      await tester.pumpAndSettle();
      expect(find.textContaining('빼지 못했어요'), findsOneWidget);
      expect(find.byKey(const ValueKey('wrong-LEASE')), findsOneWidget);
    });

    testWidgets('틀린 단어가 없으면 안내를 보여 준다', (tester) async {
      await openWrongNotes(tester, const []);
      expect(find.text('아직 틀린 단어가 없어요'), findsOneWidget);
      expect(tester.widget<Text>(find.byKey(const ValueKey('wrong-due-count'))).data, '0개');
    });

    testWidgets('복습 시작은 복습 카드를 연다 (5주차)', (tester) async {
      await openWrongNotes(tester, [ww('LEASE')]);
      await tester.tap(find.byKey(const ValueKey('wrong-start-review')));
      await tester.pumpAndSettle();
      expect(find.text('복습 1 / 1'), findsOneWidget);
      expect(find.text('LEASE 뜻'), findsOneWidget);
    });

    testWidgets('오늘 복습할 단어가 없으면 복습 시작은 안내만', (tester) async {
      await openWrongNotes(tester, [ww('LEASE', days: 2)]);
      await tester.tap(find.byKey(const ValueKey('wrong-start-review')));
      await tester.pump();
      expect(find.text('오늘 복습할 단어가 없어요'), findsOneWidget);
    });

    testWidgets('퍼즐을 제출하고 오답 노트로 가면 틀린 단어가 보인다', (tester) async {
      await openPlay(tester);
      await solveSomeAndSubmit(tester);
      final button = find.byKey(const ValueKey('result-wrong-notes'));
      await tester.scrollUntilVisible(button, 400, scrollable: find.byType(Scrollable).first);
      await tester.tap(button);
      await tester.pumpAndSettle();
      expect(find.text('MALL'), findsOneWidget);
      expect(find.text('BRANCH'), findsNothing);
      expect(find.text('오답 2회'), findsNothing);
      expect(find.text('1일 뒤'), findsWidgets);
    });
  });
}
