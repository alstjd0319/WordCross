// 4주차: 글자 힌트(단어당 2회, 1회 −20점, 라벤더 칸)와 정답 공개(0점).
import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:wordcross/app/theme.dart';
import 'package:wordcross/features/play/attempt.dart';
import 'package:wordcross/features/play/attempt_repository.dart';
import 'package:wordcross/features/play/fake_attempt_repository.dart';
import 'package:wordcross/features/play/fake_puzzle_repository.dart';
import 'package:supabase_flutter/supabase_flutter.dart' show PostgrestException;
import 'package:wordcross/features/play/supabase_attempt_repository.dart';

import 'check_submit_test.dart'
    show FlakyAttempts, cell, cellColor, cellText, clearWord, newAttempts, notice, openPlay, tapCheck, type;
import 'fixtures/test_puzzles.dart';

Matcher failsWith(AttemptError e) => throwsA(isA<AttemptFailure>().having((f) => f.error, 'error', e));

Future<void> tapHint(WidgetTester tester) async {
  await tester.tap(find.byKey(const ValueKey('play-hint')));
  await tester.pumpAndSettle();
}

String hintBadge(WidgetTester tester) => tester
    .widget<Text>(find.descendant(of: find.byKey(const ValueKey('play-hint')), matching: find.byType(Text)).last)
    .data!;

void main() {
  group('응답 읽기', () {
    test('start_attempt 의 hint_letters 와 reveal_letter 응답', () {
      final w = WordProgress.fromJson(jsonDecode('''
        {"clue_id": 3, "letter_hints": 2, "tries_left": 4,
         "hint_letters": [{"index": 0, "letter": "b"}, {"index": 3, "letter": "N"}]}''') as Map<String, dynamic>);
      expect(w.hintLetters, {0: 'B', 3: 'N'});
      expect(w.hintsLeft, 0);
      final h = LetterHint.fromJson({'index': 2, 'letter': 'a', 'letter_hints': 1});
      expect((h.index, h.letter, h.letterHints), (2, 'A', 1));
    });

    test('Supabase: reveal_letter·reveal_word 를 부르고 오류를 옮긴다', () async {
      final calls = <(String, Map<String, dynamic>)>[];
      final repo = SupabaseAttemptRepository((f, p) async {
        calls.add((f, p));
        return f == 'reveal_letter' ? {'index': 1, 'letter': 'R', 'letter_hints': 1} : {'answer': 'BRANCH'};
      });
      final h = await repo.revealLetter(attemptId: 7, clueId: 1, requestId: 'r1');
      expect((h.index, h.letter), (1, 'R'));
      expect(await repo.revealWord(attemptId: 7, clueId: 1, requestId: 'r2'), 'BRANCH');
      expect(calls.map((c) => c.$1), ['reveal_letter', 'reveal_word']);
      expect(calls.first.$2, {'p_attempt_id': 7, 'p_clue_id': 1, 'p_request_id': 'r1'});

      await repo.revealLetter(attemptId: 7, clueId: 1, requestId: 'r3', index: 3);
      expect(calls.last.$2, {'p_attempt_id': 7, 'p_clue_id': 1, 'p_request_id': 'r3', 'p_index': 3});
    });

    test('서버에 아직 함수가 없으면 준비 중이라고 알려 준다', () async {
      final repo = SupabaseAttemptRepository(
        (_, _) async => throw const PostgrestException(message: 'Could not find the function', code: 'PGRST202'),
      );
      await expectLater(repo.revealLetter(attemptId: 1, clueId: 1, requestId: 'r'), failsWith(AttemptError.notReady));
      await expectLater(repo.wrongWords(), failsWith(AttemptError.notReady));
    });
  });

  group('가짜 저장소 (서버 규칙)', () {
    late FakeAttemptRepository repo;
    late int attempt;
    var n = 0;

    setUp(() async {
      repo = FakeAttemptRepository(
        FakePuzzleRepository(puzzles: testPuzzles),
        isCorrect: testIsCorrect,
        answerOf: (_, id) => testAnswers[id],
      );
      attempt = (await repo.start('beg-001')).attemptId;
    });

    Future<LetterHint> hint(int clue, [String? id]) =>
        repo.revealLetter(attemptId: attempt, clueId: clue, requestId: id ?? 'h${n++}');

    test('앞에서부터 안 보이는 칸을 채우고, 단어당 2번까지', () async {
      expect(((await hint(1)).index, (await hint(1)).index), (0, 1));
      await expectLater(hint(1), failsWith(AttemptError.noHintsLeft));
    });

    test('칸 위치를 주면 그 칸을 채우고, 이미 보이는 칸이면 거절한다', () async {
      final h = await repo.revealLetter(attemptId: attempt, clueId: 1, requestId: 'i3', index: 3);
      expect((h.index, h.letter), (3, 'N'));
      await expectLater(
        repo.revealLetter(attemptId: attempt, clueId: 1, requestId: 'i3b', index: 3),
        failsWith(AttemptError.nothingToReveal),
      );
      // 1세로 BAGGAGE 를 맞히면 1가로의 첫 칸(B)도 이미 보인다.
      await repo.check(attemptId: attempt, clueId: 13, guess: 'BAGGAGE', requestId: 'c');
      await expectLater(
        repo.revealLetter(attemptId: attempt, clueId: 1, requestId: 'i0', index: 0),
        failsWith(AttemptError.nothingToReveal),
      );
    });

    test('같은 요청 번호는 한 번만 센다', () async {
      final a = await hint(1, 'same');
      final b = await hint(1, 'same');
      expect((a.index, b.index, b.letterHints), (0, 0, 1));
    });

    test('맞힌 교차 단어로 보이는 칸은 건너뛴다', () async {
      // 1세로 BAGGAGE 를 맞히면 1가로의 첫 칸(B)은 이미 보인다.
      await repo.check(attemptId: attempt, clueId: 13, guess: 'BAGGAGE', requestId: 'c');
      expect((await hint(1)).index, 1);
    });

    test('힌트 2번 쓰고 맞히면 60점, 정답 공개는 0점', () async {
      await hint(1);
      await hint(1);
      final r = await repo.check(attemptId: attempt, clueId: 1, guess: 'BRANCH', requestId: 'c');
      expect(r.score, 60);
      expect(await repo.revealWord(attemptId: attempt, clueId: 2, requestId: 'w'), 'MALL');
      final result = await repo.finish(attempt);
      expect((result.score, result.correct), (60, 1));
      expect(result.words.firstWhere((w) => w.clueId == 2).revealed, isTrue);
      expect(result.letterHints, 2);
    });

    test('맞힌 단어에는 힌트도 공개도 안 된다', () async {
      await repo.check(attemptId: attempt, clueId: 1, guess: 'BRANCH', requestId: 'c');
      await expectLater(hint(1), failsWith(AttemptError.nothingToReveal));
    });

    test('로컬 모드(정답 모름)에서는 쓸 수 없다', () async {
      final local = FakeAttemptRepository(FakePuzzleRepository(puzzles: testPuzzles), isCorrect: testIsCorrect);
      final id = (await local.start('beg-001')).attemptId;
      await expectLater(local.revealLetter(attemptId: id, clueId: 1, requestId: 'x'), failsWith(AttemptError.unavailable));
    });
  });

  group('풀이 화면', () {
    testWidgets('글자 힌트를 누르면 라벤더 칸이 채워지고, 2번 쓰면 더 못 누른다', (tester) async {
      await openPlay(tester);
      expect(hintBadge(tester), '2');
      await tapHint(tester);
      expect(cellText(0, 0, 'B'), findsOneWidget);
      expect(cellColor(tester, 0, 1), isNot(V3Colors.lavender));
      expect(notice(tester), '1번째 글자는 B예요. 맞히면 −20점 (힌트 1번 남음)');
      expect(hintBadge(tester), '1');

      await tapHint(tester);
      expect(cellText(0, 1, 'R'), findsOneWidget);
      expect(cellColor(tester, 0, 1), V3Colors.lavender);
      expect(hintBadge(tester), '0');
      final button = tester.widget<InkWell>(find.descendant(of: find.byKey(const ValueKey('play-hint')), matching: find.byType(InkWell)));
      expect(button.onTap, isNull);
    });

    testWidgets('노란 칸의 글자를 알려 주고, 다음 빈칸으로 넘어간다', (tester) async {
      final attempts = newAttempts();
      await openPlay(tester, attempts: attempts);
      // 1가로 BRANCH 의 4번째 칸 (0,3)
      await tester.tap(cell(0, 3));
      await tester.pump();
      await tapHint(tester);
      expect(attempts.hintIndexes, [3]);
      expect(cellText(0, 3, 'N'), findsOneWidget);
      expect(cellText(0, 0, 'B'), findsNothing);
      expect(notice(tester), '4번째 글자는 N예요. 맞히면 −20점 (힌트 1번 남음)');
      // 노란 칸이 (0,4)로 넘어가 이어서 칠 수 있다.
      expect(cellColor(tester, 0, 4), V3Colors.butter);
      expect(cellColor(tester, 0, 3), V3Colors.lavender);
    });

    testWidgets('노란 칸이 이미 보이는 칸이면 글자 힌트를 누를 수 없다', (tester) async {
      final attempts = newAttempts();
      final start = await attempts.inner.start('beg-001');
      await attempts.inner.revealLetter(attemptId: start.attemptId, clueId: 1, requestId: 'h1', index: 2);
      await openPlay(tester, attempts: attempts);
      await tester.tap(cell(0, 2));
      await tester.pump();
      final button = tester.widget<InkWell>(find.descendant(of: find.byKey(const ValueKey('play-hint')), matching: find.byType(InkWell)));
      expect(button.onTap, isNull);
      await tester.tap(cell(0, 1));
      await tester.pump();
      final again = tester.widget<InkWell>(find.descendant(of: find.byKey(const ValueKey('play-hint')), matching: find.byType(InkWell)));
      expect(again.onTap, isNotNull);
    });

    testWidgets('힌트 칸은 잠겨서 나머지만 쳐도 되고, 맞히면 점수가 깎인다', (tester) async {
      await openPlay(tester);
      await tapHint(tester);
      await type(tester, 'RANCH');
      expect(cellText(0, 0, 'B'), findsOneWidget);
      await tapCheck(tester);
      expect(notice(tester), '정답이에요! +80점');
    });

    testWidgets('확인 5번을 다 쓴 단어는 글자 힌트 숫자도 0이다', (tester) async {
      await openPlay(tester);
      expect(hintBadge(tester), '2');
      for (final (i, guess) in ['AAAAAA', 'CCCCCC', 'DDDDDD', 'EEEEEE', 'FFFFFF'].indexed) {
        if (i > 0) await clearWord(tester, 6);
        await type(tester, guess);
        await tapCheck(tester);
      }
      expect(notice(tester), '확인 5번을 다 썼어요. 정답 공개만 할 수 있어요.');
      expect(hintBadge(tester), '0');
      final button = tester.widget<InkWell>(find.descendant(of: find.byKey(const ValueKey('play-hint')), matching: find.byType(InkWell)));
      expect(button.onTap, isNull);
    });

    testWidgets('정답 공개는 먼저 묻고, 공개하면 단어가 채워지고 더 풀 수 없다', (tester) async {
      await openPlay(tester);
      await tester.tap(find.byKey(const ValueKey('play-reveal')));
      await tester.pumpAndSettle();
      expect(find.text('정답을 볼까요?'), findsOneWidget);
      await tester.tap(find.text('계속 풀기'));
      await tester.pumpAndSettle();
      expect(cellText(0, 0, 'B'), findsNothing);

      await tester.tap(find.byKey(const ValueKey('play-reveal')));
      await tester.pumpAndSettle();
      await tester.tap(find.text('정답 보기'));
      await tester.pumpAndSettle();
      expect(cellText(0, 5, 'H'), findsOneWidget);
      expect(cellColor(tester, 0, 3), V3Colors.mint);
      expect(notice(tester), '정답은 BRANCH예요. 이 단어는 0점이고 오답 노트에 들어가요.');
      expect(find.text('1 / 24 단어'), findsOneWidget);
      expect(hintBadge(tester), '0'); // 공개한 단어에는 쓸 수 있는 힌트가 없다
    });

    testWidgets('다시 열면 받은 힌트 글자를 서버 기록대로 보여 준다', (tester) async {
      final attempts = newAttempts();
      final start = await attempts.inner.start('beg-001');
      await attempts.inner.revealLetter(attemptId: start.attemptId, clueId: 1, requestId: 'h1');
      await openPlay(tester, attempts: attempts);
      expect(cellText(0, 0, 'B'), findsOneWidget);
      // 지금 칸(0,0)은 버터색이라 다른 단어로 옮겨서 색을 본다.
      await tester.tap(cell(0, 7));
      await tester.pump();
      expect(cellColor(tester, 0, 0), V3Colors.lavender);
    });

    testWidgets('연결이 끊긴 글자 힌트는 같은 요청 번호로 다시 보내 한 번만 깎인다', (tester) async {
      final attempts = newAttempts()
        ..failHint = AttemptError.network
        ..loseResponse = true;
      await openPlay(tester, attempts: attempts);
      await tapHint(tester);
      expect(notice(tester), '연결을 확인해 주세요.');
      await tester.tap(find.text('다시 시도'));
      await tester.pumpAndSettle();
      expect(attempts.requestIds.toSet().length, 1);
      expect(hintBadge(tester), '1');
    });

    testWidgets('로컬 모드에서는 쓸 수 없다고 알려 준다', (tester) async {
      final local = FlakyAttempts(FakeAttemptRepository(FakePuzzleRepository(puzzles: testPuzzles), isCorrect: testIsCorrect));
      await openPlay(tester, attempts: local);
      await tapHint(tester);
      expect(notice(tester), '로컬 모드에서는 쓸 수 없어요.');
    });
  });
}
