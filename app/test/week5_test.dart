// 5주차: 복습 카드(Figma v3 4-2), 마이페이지 통계(5-1), 복습 알림·설정.
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:supabase_flutter/supabase_flutter.dart' show PostgrestException;
import 'package:wordcross/app/router.dart';
import 'package:wordcross/features/play/attempt.dart';
import 'package:wordcross/features/play/result_screen.dart';
import 'package:wordcross/app/theme.dart';
import 'package:wordcross/features/auth/auth_providers.dart';
import 'package:wordcross/features/auth/fake_auth_repository.dart';
import 'package:wordcross/features/my_page/my_page_screen.dart';
import 'package:wordcross/features/play/attempt_repository.dart';
import 'package:wordcross/features/play/fake_attempt_repository.dart';
import 'package:wordcross/features/play/fake_puzzle_repository.dart';
import 'package:wordcross/features/play/play_providers.dart';
import 'package:wordcross/features/play/widgets/letter_keyboard.dart';
import 'package:wordcross/features/play/widgets/puzzle_grid.dart' show PuzzleGrid;
import 'package:wordcross/features/review/fake_study_repository.dart';
import 'package:wordcross/features/review/review_reminder.dart';
import 'package:wordcross/features/review/study.dart';
import 'package:wordcross/features/review/study_providers.dart';
import 'package:wordcross/features/review/study_repository.dart';
import 'package:wordcross/features/wrong_notes/wrong_word.dart';

import 'fixtures/test_puzzles.dart';
import 'home_test.dart' show openHome;
import 'wrong_notes_test.dart' show openWrongNotes, ww;

/// 예약 요청을 기록하는 알림.
class RecordingScheduler implements ReminderScheduler {
  final scheduled = <DateTime?>[];
  final bodies = <String>[];

  @override
  Future<void> schedule(DateTime? at, {String title = '', String body = ''}) async {
    scheduled.add(at);
    bodies.add(body);
  }

  @override
  Stream<void> get taps => const Stream.empty();

  /// 기기 알림 허용 여부 (테스트에서 바꾼다).
  bool allowed = true;
  int asked = 0;

  @override
  Future<bool> notificationsAllowed() async => allowed;

  @override
  Future<bool> requestPermission() async {
    asked++;
    return allowed;
  }
}

/// 홈 응답에 서버 시각(server_now)을 담아 주는 저장소 (실제 서버 #34 와 같게).
class ServerNowAttempts extends FakeAttemptRepository {
  ServerNowAttempts(super.puzzles);

  @override
  Future<TodayPuzzle> todayPuzzle() async {
    await Future<void>.delayed(const Duration(milliseconds: 150)); // 실제 서버처럼 응답이 조금 늦게 온다
    final t = await super.todayPuzzle();
    return TodayPuzzle(puzzleId: t.puzzleId, progress: t.progress, serverNow: DateTime.now());
  }

  @override
  Future<MyRecords> myRecords() async {
    await Future<void>.delayed(const Duration(milliseconds: 150));
    final r = await super.myRecords();
    return MyRecords(streakDays: r.streakDays, recent: r.recent, serverNow: DateTime.now());
  }
}

void main() {
  group('응답 읽기', () {
    test('get_review_cards · review_word · get_my_stats · profiles', () {
      final deck = ReviewDeck.fromJson({
        'due_count': 7,
        'next_review_at': '2026-12-08T11:00:00+00:00',
        'cards': [
          {'word_id': 31, 'word': 'budget', 'meaning_ko': '예산', 'definition_en': 'a plan', 'example_blank': 'over _____.', 'example': 'over budget.', 'example_ko': '예산 초과.', 'box': 2, 'wrong_count': 3},
        ],
      });
      expect((deck.dueCount, deck.cards.single.word, deck.cards.single.box), (7, 'BUDGET', 2));
      expect((deck.cards.single.example, deck.cards.single.exampleKo), ('over budget.', '예산 초과.'));
      expect(deck.nextReviewAt, DateTime.utc(2026, 12, 8, 11));

      final r = ReviewOutcome.fromJson({'known': true, 'counted': false, 'box': 2, 'mastered': false, 'due_left': 6});
      expect((r.known, r.counted, r.box, r.dueLeft), (true, false, 2, 6));

      final s = MyStats.fromJson({
        'plays': 12, 'accuracy': 0.841, 'total_time_sec': 18720,
        'levels': [{'level': 'beginner', 'puzzles': 12, 'cleared': 6, 'plays': 9, 'accuracy': 0.9}],
        'wrong_notes': {'total': 40, 'due': 7, 'mastered': 8}, 'reviews': {'total': 55, 'today': 9},
      });
      expect((s.plays, s.accuracyPercent, s.totalTimeLabel, s.levels.single.cleared, s.wrongDue), (12, 84, '5시간 12분', 6, 7));

      final n = NotifySettings.fromRow({'notify_enabled': false, 'notify_time': '07:30:00'});
      expect((n.enabled, n.hour, n.minute, n.timeLabel, n.timeValue), (false, 7, 30, '오전 7:30', '07:30'));
      expect(const NotifySettings().timeLabel, '오후 8:00');
    });

    test('Supabase: 함수 이름·인자, 오류 옮기기, 알림 설정 저장', () async {
      final calls = <(String, Map<String, dynamic>)>[];
      Map<String, dynamic>? saved;
      final repo = SupabaseStudyRepository(
        (f, p) async {
          calls.add((f, p));
          if (f == 'review_word') throw const PostgrestException(message: 'already_mastered');
          return f == 'get_review_cards' ? {'due_count': 0, 'cards': []} : {'plays': 1};
        },
        readProfile: () async => {'notify_enabled': true, 'notify_time': '21:15:00'},
        updateProfile: (v) async => saved = v,
      );
      await repo.reviewCards(limit: 1);
      expect(calls.last.$1, 'get_review_cards');
      expect(calls.last.$2, {'p_limit': 1});
      await expectLater(
        repo.reviewWord(wordId: 3, known: true, requestId: 'r'),
        throwsA(isA<AttemptFailure>().having((e) => e.error, 'error', AttemptError.cardGone)),
      );
      expect(calls.last.$2, {'p_word_id': 3, 'p_known': true, 'p_request_id': 'r'});
      expect((await repo.myStats()).plays, 1);
      expect((await repo.notifySettings()).timeLabel, '오후 9:15');
      await repo.saveNotifySettings(const NotifySettings(enabled: false, hour: 7, minute: 5));
      expect(saved, {'notify_enabled': false, 'notify_time': '07:05'});
    });
  });

  group('복습 상자 (로컬 저장소, 서버 review_word 와 같은 규칙)', () {
    late FakeAttemptRepository attempts;
    late FakeStudyRepository study;
    var now = DateTime(2026, 12, 7, 9);

    setUp(() async {
      now = DateTime(2026, 12, 7, 9);
      final puzzles = FakePuzzleRepository(puzzles: testPuzzles);
      attempts = FakeAttemptRepository(puzzles, isCorrect: testIsCorrect, clock: () => now);
      study = FakeStudyRepository(attempts, puzzles);
      // 퍼즐 하나를 아무것도 안 풀고 제출 → 모든 단어가 1번 상자, 다음 날 복습
      final a = await attempts.start('beg-001');
      await attempts.finish(a.attemptId);
    });

    test('다음 날이 되면 카드가 나오고, 1번 상자 알았음 → 2번 상자 3일 뒤 → 다시 알았음 → 숙달', () async {
      expect((await study.reviewCards()).cards, isEmpty);
      now = now.add(const Duration(days: 1, minutes: 1));
      final deck = await study.reviewCards();
      expect(deck.dueCount, 24);
      expect(deck.cards.length, 20); // 한 번에 20장
      final id = deck.cards.first.wordId;

      final first = await study.reviewWord(wordId: id, known: true, requestId: 'a');
      expect((first.box, first.mastered, first.counted), (2, false, true));
      expect(first.nextReviewAt, now.add(const Duration(days: 3)));
      // 복습 날짜 전 "알았음"은 상자를 옮기지 않는다
      final early = await study.reviewWord(wordId: id, known: true, requestId: 'b');
      expect((early.counted, early.box, early.mastered), (false, 2, false));

      now = now.add(const Duration(days: 3, minutes: 1));
      final second = await study.reviewWord(wordId: id, known: true, requestId: 'c');
      expect(second.mastered, isTrue);
      await expectLater(
        study.reviewWord(wordId: id, known: true, requestId: 'd'),
        throwsA(isA<AttemptFailure>().having((e) => e.error, 'error', AttemptError.cardGone)),
      );
    });

    test('몰랐음 → 1번 상자 내일, 같은 요청 번호는 한 번만', () async {
      now = now.add(const Duration(days: 1, minutes: 1));
      final id = (await study.reviewCards()).cards.first.wordId;
      final a = await study.reviewWord(wordId: id, known: false, requestId: 'x');
      final b = await study.reviewWord(wordId: id, known: false, requestId: 'x');
      expect((a.box, a.nextReviewAt), (1, now.add(const Duration(days: 1))));
      expect(identical(a, b), isTrue);
      expect((await study.myStats()).reviewsTotal, 1);
    });

    test('통계: 끝낸 풀이·정답률·난이도별 퍼즐 수', () async {
      final s = await study.myStats();
      expect((s.plays, s.accuracyPercent, s.wrongTotal), (1, 0, 24));
      final beginner = s.levels.firstWhere((l) => l.level == 'beginner');
      expect((beginner.cleared, beginner.plays), (1, 1));
      expect(beginner.puzzles, greaterThanOrEqualTo(1));
    });
  });

  group('복습 알림 시각', () {
    const at8 = NotifySettings();
    final morning = DateTime(2026, 12, 7, 9);

    test('지금 복습할 단어가 있으면 오늘 저녁 8시, 8시가 지났으면 내일 8시', () {
      expect(nextReminderAt(settings: at8, now: morning, dueCount: 3), DateTime(2026, 12, 7, 20));
      expect(nextReminderAt(settings: at8, now: DateTime(2026, 12, 7, 21), dueCount: 3), DateTime(2026, 12, 8, 20));
    });

    test('없으면 가장 이른 복습일 뒤의 첫 알림 시간, 그것도 없으면 예약하지 않음', () {
      expect(nextReminderAt(settings: at8, now: morning, dueCount: 0, nextReviewAt: DateTime(2026, 12, 9, 10)), DateTime(2026, 12, 9, 20));
      expect(nextReminderAt(settings: at8, now: morning, dueCount: 0, nextReviewAt: DateTime(2026, 12, 9, 21)), DateTime(2026, 12, 10, 20));
      // 오늘 저녁 전에 복습 차례가 오는 단어도 오늘 알린다 (그날 안에 차례가 되는 단어)
      expect(nextReminderAt(settings: at8, now: morning, dueCount: 0, nextReviewAt: DateTime(2026, 12, 7, 15)), DateTime(2026, 12, 7, 20));
      expect(nextReminderAt(settings: at8, now: morning, dueCount: 0), isNull);
      expect(nextReminderAt(settings: at8.copyWith(enabled: false), now: morning, dueCount: 5), isNull);
    });

    test('문구: 매일 되풀이하므로 날마다 달라지는 단어 수는 넣지 않는다', () {
      expect(reminderText, isNot(contains(RegExp(r'[0-9]'))));
    });
  });

  group('복습 카드 화면 (입력 방식, 12/08)', () {
    Future<void> openReview(WidgetTester tester, List<WrongWord> words) async {
      await openWrongNotes(tester, words);
      await tester.tap(find.byKey(const ValueKey('wrong-start-review')));
      await tester.pumpAndSettle();
    }

    Future<void> typeWord(WidgetTester tester, String word) async {
      for (final l in word.split('')) {
        await tester.tap(find.byKey(LetterKeyboard.letterKey(l)));
      }
      await tester.pump();
    }

    Future<void> tapKey(WidgetTester tester, String key) async {
      await tester.tap(find.byKey(ValueKey(key)));
      await tester.pumpAndSettle();
    }

    String text(WidgetTester tester, String key) =>
        tester.widget<Text>(find.descendant(of: find.byKey(ValueKey(key)), matching: find.byType(Text), matchRoot: true).first).data!;

    testWidgets('맞히면 알았음, 모르겠어요는 몰랐음으로 넘기고, 끝나면 결과를 보여 주고 오답 노트로 돌아간다', (tester) async {
      await openReview(tester, [ww('LEASE'), ww('AGENDA', box: 2)]);
      expect(find.text('복습 1 / 2'), findsOneWidget);
      // 풀이 화면과 같은 이름표 달린 게이지 (끝낸 카드 / 전체)
      final gauge = find.byKey(const ValueKey('review-progress'));
      expect(find.descendant(of: gauge, matching: find.text('진행')), findsOneWidget);
      expect(find.descendant(of: gauge, matching: find.text('0 / 2 장')), findsOneWidget);
      // 빈칸 예문, 정답은 아직 없다
      expect(find.text('We use the _____ here.'), findsOneWidget);
      expect(text(tester, 'review-answer-title'), '뜻에 맞는 단어를 입력해 주세요');
      expect(find.byKey(const ValueKey('review-next')), findsNothing);

      // 다 채우기 전에는 확인을 누를 수 없다
      await typeWord(tester, 'LEAS');
      await tapKey(tester, 'review-check');
      expect(find.byKey(const ValueKey('review-next')), findsNothing);
      await typeWord(tester, 'E');
      await tapKey(tester, 'review-check');
      expect(text(tester, 'review-answer-title'), '정답이에요!');
      expect(text(tester, 'review-answer-sub'), '알았음 · 3일 뒤에 다시 나와요');
      expect(text(tester, 'review-answer-definition'), 'Definition of LEASE');
      // 예문에 정답이 채워진다
      expect(find.textContaining('We use the LEASE here.', findRichText: true), findsOneWidget);
      // 키보드는 그대로 있고 흐려진다
      expect(find.byType(LetterKeyboard), findsOneWidget);
      expect(text(tester, 'review-next'), '다음 카드');
      await tapKey(tester, 'review-next');

      expect(find.text('복습 2 / 2'), findsOneWidget);
      expect(find.descendant(of: gauge, matching: find.text('1 / 2 장')), findsOneWidget);
      expect(text(tester, 'review-answer-title'), '뜻에 맞는 단어를 입력해 주세요'); // 앞 카드의 입력이 남지 않는다
      await tapKey(tester, 'review-dont-know');
      expect(text(tester, 'review-answer-title'), '정답: AGENDA');
      expect(text(tester, 'review-answer-sub'), '몰랐음 · 내일 다시 나와요');
      expect(text(tester, 'review-next'), '결과 보기'); // 마지막 카드
      await tapKey(tester, 'review-next');
      expect(find.text('복습 끝!'), findsOneWidget);
      expect(find.text('알았음 1개 · 몰랐음 1개'), findsOneWidget);

      await tapKey(tester, 'review-close');
      expect(find.byKey(const ValueKey('wrong-start-review')), findsOneWidget);
    });

    testWidgets('틀리면 한 번 더, 두 번 틀리면 몰랐음 (내가 쓴 답을 보여 준다)', (tester) async {
      await openReview(tester, [ww('LEASE')]);
      await typeWord(tester, 'LEAVE');
      await tapKey(tester, 'review-check');
      expect(text(tester, 'review-answer-title'), '틀렸어요, 한 번 더 입력해 주세요');
      expect(text(tester, 'review-answer-sub'), startsWith('기회 1번 남음'));
      expect(find.byKey(const ValueKey('review-next')), findsNothing);
      // 틀린 글자(4번째 V)만 빨갛다
      Color letterColor(int i) => tester
          .widget<Text>(find.descendant(of: find.byKey(ValueKey('review-letter-$i')), matching: find.byType(Text)))
          .style!
          .color!;
      expect([for (var i = 0; i < 5; i++) letterColor(i) == PuzzleGrid.errorRed], [false, false, false, true, false]);
      // 같은 답 그대로는 확인할 수 없다 (버튼·Enter 둘 다): 두 번째 기회가 그대로 남는다
      await tapKey(tester, 'review-check');
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await tester.pumpAndSettle();
      expect(text(tester, 'review-answer-sub'), startsWith('기회 1번 남음'));
      // 한 글자를 바꿨다가 되돌려도 같은 답이면 여전히 안 된다
      await tester.tap(find.byKey(LetterKeyboard.backspaceKey));
      await typeWord(tester, 'E');
      await tapKey(tester, 'review-check');
      expect(text(tester, 'review-answer-sub'), startsWith('기회 1번 남음'));
      await tester.tap(find.byKey(LetterKeyboard.backspaceKey));
      await tester.tap(find.byKey(LetterKeyboard.backspaceKey));
      await typeWord(tester, 'SH');
      await tapKey(tester, 'review-check');
      expect(text(tester, 'review-answer-title'), '정답: LEASE');
      expect(text(tester, 'review-answer-sub'), '내가 쓴 답: LEAVE → LEASH · 내일 다시 나와요');
      await tapKey(tester, 'review-next');
      expect(find.text('알았음 0개 · 몰랐음 1개'), findsOneWidget);
    });

    testWidgets('풀이 화면처럼 칸을 눌러(또는 ←/→) 중간 글자만 바꿀 수 있다', (tester) async {
      await openReview(tester, [ww('LEASE')]);
      await typeWord(tester, 'LDWES');
      await tapKey(tester, 'review-check');
      expect(text(tester, 'review-answer-title'), '틀렸어요, 한 번 더 입력해 주세요');
      // 가운데 칸을 눌러 그 글자만 바꾼다: 쓰면 다음 칸으로 넘어간다
      await tapKey(tester, 'review-letter-1');
      await typeWord(tester, 'EAS'); // LEASS, 지금 칸은 마지막
      // 고치는 동안에도 남은 기회를 보여 준다
      expect(text(tester, 'review-answer-title'), '틀렸어요, 한 번 더 입력해 주세요');
      expect(text(tester, 'review-answer-sub'), startsWith('기회 1번 남음'));
      // 실제 키보드 ←/→ 로도 칸을 옮긴다
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowLeft);
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
      // 지우기는 지금 칸 글자를 지우고 그 칸에 머문다 → 다시 쓴다
      await tester.tap(find.byKey(LetterKeyboard.backspaceKey));
      await typeWord(tester, 'E');
      await tapKey(tester, 'review-check');
      expect(text(tester, 'review-answer-title'), '정답이에요!');
      // 결과 때는 칸을 눌러도 바뀌지 않는다
      await tapKey(tester, 'review-letter-0');
      expect(text(tester, 'review-answer-title'), '정답이에요!');
    });

    testWidgets('틀리면 풀이 화면처럼 글자 칸이 흔들리고 틀린 글자에 빨간 테두리가 잠깐 생긴다', (tester) async {
      await openReview(tester, [ww('LEASE')]);
      await typeWord(tester, 'LEAVE');
      final rest = tester.getRect(find.byKey(const ValueKey('review-letter-0')));
      await tester.tap(find.byKey(const ValueKey('review-check')));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 30));
      expect(tester.getRect(find.byKey(const ValueKey('review-letter-0'))), isNot(rest)); // 흔들리는 중
      final error = find.byWidgetPredicate((w) =>
          w is Container && w.foregroundDecoration is BoxDecoration && (w.foregroundDecoration! as BoxDecoration).border != null);
      expect(error, findsOneWidget); // 틀린 글자 한 칸에만
      expect(find.descendant(of: find.byKey(const ValueKey('review-letter-3')), matching: error, matchRoot: true), findsOneWidget);
      await tester.pumpAndSettle();
      expect(tester.getRect(find.byKey(const ValueKey('review-letter-0'))), rest); // 제자리로
      expect(error, findsNothing); // 테두리는 사라지고 빨간 글자만 남는다
    });

    testWidgets('힌트: 예문 해석이 없으면 첫 글자를 알려 주고, 힌트를 쓰고 맞혀도 알았음', (tester) async {
      await openReview(tester, [ww('LEASE')]);
      expect(find.byKey(const ValueKey('review-explain')), findsNothing); // 누르기 전엔 칸이 없다
      await tapKey(tester, 'review-hint');
      expect(find.text('첫 글자: L'), findsOneWidget);
      await typeWord(tester, 'LEASE');
      await tapKey(tester, 'review-check');
      expect(text(tester, 'review-answer-title'), '정답이에요!');
    });

    testWidgets('입력 중·틀림·정답·몰랐음 어느 상태든 카드·답 자리·버튼 줄·키보드의 크기와 위치가 같다', (tester) async {
      await openReview(tester, [ww('LEASE'), ww('AGENDA')]);
      List<Rect> rects() => [
            tester.getRect(find.byKey(ValueKey('review-card-${'LEASE'.hashCode}')).evaluate().isEmpty
                ? find.byKey(ValueKey('review-card-${'AGENDA'.hashCode}'))
                : find.byKey(ValueKey('review-card-${'LEASE'.hashCode}'))),
            tester.getRect(find.byKey(const ValueKey('review-answer'))),
            tester.getRect(find.byType(LetterKeyboard)),
          ];
      final before = rects();
      await tapKey(tester, 'review-hint');
      expect(rects(), before);
      await typeWord(tester, 'LEAVE');
      await tapKey(tester, 'review-check');
      expect(rects(), before);
      await tester.tap(find.byKey(LetterKeyboard.backspaceKey));
      await typeWord(tester, 'H');
      await tapKey(tester, 'review-check');
      expect(rects(), before); // 몰랐음
      final next = tester.getRect(find.byKey(const ValueKey('review-next')));
      await tapKey(tester, 'review-next');
      expect(rects(), before);
      expect(tester.getRect(find.byKey(const ValueKey('review-check'))).bottom, next.bottom);
      await typeWord(tester, 'AGENDA');
      await tapKey(tester, 'review-check');
      expect(rects(), before); // 정답
    });

    testWidgets('실제 키보드: 풀이 화면처럼 글자·지우기, Enter 로 확인하고 결과에서 Enter 면 다음 카드', (tester) async {
      await openReview(tester, [ww('LEASE'), ww('AGENDA')]);
      Future<void> press(LogicalKeyboardKey key) async {
        await tester.sendKeyEvent(key);
        await tester.pumpAndSettle();
      }

      for (final k in [LogicalKeyboardKey.keyL, LogicalKeyboardKey.keyE, LogicalKeyboardKey.keyA, LogicalKeyboardKey.keyV]) {
        await press(k);
      }
      await press(LogicalKeyboardKey.backspace);
      for (final k in [LogicalKeyboardKey.keyS, LogicalKeyboardKey.keyE]) {
        await press(k);
      }
      await press(LogicalKeyboardKey.enter);
      expect(text(tester, 'review-answer-title'), '정답이에요!');
      // 결과 땐 글자를 눌러도 들어가지 않고, Enter 는 다음 카드
      await press(LogicalKeyboardKey.keyQ);
      await press(LogicalKeyboardKey.enter);
      expect(find.text('복습 2 / 2'), findsOneWidget);
      expect(text(tester, 'review-answer-title'), '뜻에 맞는 단어를 입력해 주세요');
    });

    testWidgets('작은 화면(320×568)·긴 단어·긴 뜻에서도 넘치지 않는다', (tester) async {
      tester.view.physicalSize = const Size(320, 568);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await openReview(tester, [ww('ACCOMMODATION', meaning: '숙박 시설, 숙소; 편의, 도움; 적응, 조절이 필요한 상황에 대한 아주 긴 설명')]);
      await tapKey(tester, 'review-hint');
      await typeWord(tester, 'ACCOMMODATIOM');
      await tapKey(tester, 'review-check');
      await tester.tap(find.byKey(LetterKeyboard.backspaceKey));
      await typeWord(tester, 'X');
      await tapKey(tester, 'review-check');
      expect(text(tester, 'review-answer-title'), '정답: ACCOMMODATION');
      expect(tester.takeException(), isNull);
    });
  });

  group('마이페이지', () {
    Future<FakeAttemptRepository> openMyPage(WidgetTester tester, {ReminderScheduler? reminders}) async {
      final puzzles = FakePuzzleRepository(puzzles: testPuzzles);
      final repo = FakeAttemptRepository(puzzles, isCorrect: testIsCorrect);
      final a = await repo.start('beg-001');
      await repo.finish(a.attemptId);
      await openHome(tester, attempts: repo, puzzles: puzzles, reminders: reminders);
      await tester.tap(find.text('마이페이지').last);
      await tester.pumpAndSettle();
      return repo;
    }

    testWidgets('학습 통계와 난이도별 현황을 보여 준다', (tester) async {
      await openMyPage(tester);
      expect(find.byKey(const ValueKey('stat-plays')), findsOneWidget);
      expect(find.descendant(of: find.byKey(const ValueKey('stat-plays')), matching: find.text('1판')), findsOneWidget);
      expect(find.descendant(of: find.byKey(const ValueKey('stat-accuracy')), matching: find.text('0%')), findsOneWidget);
      expect(find.text('1일'), findsOneWidget); // 연속 학습
      final list = find.descendant(of: find.byType(MyPageScreen), matching: find.byType(Scrollable)).first;
      await tester.scrollUntilVisible(find.byKey(const ValueKey('stat-level-advanced')), 200, scrollable: list);
      expect(find.byKey(const ValueKey('stat-level-beginner')), findsOneWidget);
      expect(find.textContaining('1 / 1 퍼즐 · 1판'), findsOneWidget);
    });

    testWidgets('복습 알림을 끄면 저장되고 알림 시간이 흐려진다', (tester) async {
      await openMyPage(tester);
      final list = find.descendant(of: find.byType(MyPageScreen), matching: find.byType(Scrollable)).first;
      await tester.scrollUntilVisible(find.byKey(const ValueKey('notify-switch')), 200, scrollable: list);
      await tester.pumpAndSettle();
      expect(find.text('오후 8:00'), findsOneWidget);
      expect(tester.widget<Switch>(find.byKey(const ValueKey('notify-switch'))).value, isTrue);
      await tester.tap(find.byKey(const ValueKey('notify-switch')));
      await tester.pumpAndSettle();
      expect(tester.widget<Switch>(find.byKey(const ValueKey('notify-switch'))).value, isFalse);
      expect(tester.widget<InkWell>(find.byKey(const ValueKey('notify-time'))).onTap, isNull);
    });

    testWidgets('기기 알림이 막혀 있으면 알리고, 알림을 켤 때 권한을 묻는다', (tester) async {
      final scheduler = RecordingScheduler()..allowed = false;
      await openMyPage(tester, reminders: scheduler);
      expect(scheduler.asked, 0); // 앱을 켜고 화면을 옮겨도 묻지 않는다
      final list = find.descendant(of: find.byType(MyPageScreen), matching: find.byType(Scrollable)).first;
      await tester.scrollUntilVisible(find.byKey(const ValueKey('notify-blocked')), 200, scrollable: list);
      await tester.pumpAndSettle();
      expect(find.textContaining('기기 알림이 꺼져 있어'), findsOneWidget);

      await tester.tap(find.byKey(const ValueKey('notify-switch'))); // 끄기: 묻지 않는다
      await tester.pumpAndSettle();
      expect(scheduler.asked, 0);
      expect(find.byKey(const ValueKey('notify-blocked')), findsNothing);
      await tester.tap(find.byKey(const ValueKey('notify-switch'))); // 켜기: 묻는다
      await tester.pumpAndSettle();
      expect(scheduler.asked, 1);
      expect(find.textContaining('휴대폰 설정'), findsOneWidget); // 여전히 막혀 있으면 설정에서 켜라고

      scheduler.allowed = true;
      await tester.tap(find.byKey(const ValueKey('notify-blocked')));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('notify-blocked')), findsNothing);
    });

    testWidgets('알림 시간 창은 한국어 (취소·확인)', (tester) async {
      await openMyPage(tester);
      final list = find.descendant(of: find.byType(MyPageScreen), matching: find.byType(Scrollable)).first;
      await tester.scrollUntilVisible(find.byKey(const ValueKey('notify-time')), 200, scrollable: list);
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('notify-time')));
      await tester.pumpAndSettle();
      expect(find.text('복습 알림 시간'), findsOneWidget);
      expect(find.text('취소'), findsOneWidget);
      expect(find.text('확인'), findsOneWidget);
      expect(find.text('Cancel'), findsNothing);
      await tester.tap(find.text('취소'));
      await tester.pumpAndSettle();
    });

    testWidgets('뒤에 내려 두었던 앱으로 돌아오면 복습 알림을 다시 예약한다 (알림이 울린 뒤에도 이어지게)', (tester) async {
      final scheduler = RecordingScheduler();
      await openMyPage(tester, reminders: scheduler);
      final before = scheduler.scheduled.length;
      expect(before, greaterThan(0));
      expect(scheduler.bodies.last, reminderText); // 매일 되풀이: 날마다 달라지는 단어 수는 넣지 않는다
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
      await tester.pump();
      expect(scheduler.scheduled.length, before); // 내려 두는 동안은 그대로
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await tester.pumpAndSettle();
      expect(scheduler.scheduled.length, greaterThan(before));
    });

    testWidgets('출처 및 라이선스를 연다', (tester) async {
      await openMyPage(tester);
      final list = find.descendant(of: find.byType(MyPageScreen), matching: find.byType(Scrollable)).first;
      await tester.scrollUntilVisible(find.text('출처 및 라이선스'), 200, scrollable: list);
      await tester.pumpAndSettle();
      await tester.tap(find.text('출처 및 라이선스'));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('credits')), findsOneWidget);
      expect(find.textContaining('Tatoeba'), findsOneWidget);
    });
  });

  testWidgets('홈 → 퍼즐 → 상세 → 시작해서 제출해도 결과 화면이 그대로 남는다 (알림 막힘, 홈 응답에 서버 시각)', (tester) async {
    final scheduler = RecordingScheduler()..allowed = false;
    // 실제 서버처럼 홈 응답에 서버 시각을 담는다 (#34). 제출하면 홈 값을 다시 받으며 서버 시계가 바뀐다.
    final puzzles = FakePuzzleRepository();
    // 실제 앱처럼 홈 → 퍼즐 탭 → 상세 → 시작하기로 들어간다 (하단 메뉴 화면이 알림 설정을 먼저 읽어 둔 상태)
    await openHome(tester, reminders: scheduler, puzzles: puzzles, attempts: ServerNowAttempts(puzzles));
    await tester.tap(find.text('퍼즐').last);
    await tester.pumpAndSettle();
    await tester.tap(find.text('초급 #001'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('시작하기'));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('play-submit')));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(FilledButton, '제출'));
    await tester.pumpAndSettle();
    expect(find.text('퍼즐 완료!'), findsOneWidget);
    expect(find.text('복습 알림을 받을까요?'), findsOneWidget);
    await tester.tap(find.text('나중에'));
    await tester.pumpAndSettle();
    expect(find.text('퍼즐 완료!'), findsOneWidget); // 안내 창을 닫아도 결과 화면은 그대로
  });

  group('제출 뒤 알림 권한 안내', () {
    Future<(RecordingScheduler, AttemptResult)> openResult(WidgetTester tester, {required bool allowed, required bool justSubmitted}) async {
      final scheduler = RecordingScheduler()..allowed = allowed;
      final puzzles = FakePuzzleRepository(puzzles: testPuzzles);
      final repo = FakeAttemptRepository(puzzles, isCorrect: testIsCorrect);
      final a = await repo.start('beg-001');
      final result = await repo.finish(a.attemptId); // 못 푼 단어가 오답 노트로 들어간다
      await openHome(tester, attempts: repo, puzzles: puzzles, reminders: scheduler);
      ProviderScope.containerOf(tester.element(find.byType(MaterialApp))).read(routerProvider).push(
            Routes.resultPath('beg-001'),
            extra: ResultArgs(puzzleId: 'beg-001', level: 'beginner', result: result, justSubmitted: justSubmitted),
          );
      await tester.pumpAndSettle();
      return (scheduler, result);
    }

    testWidgets('기기 알림이 막혀 있으면 설명하고, 받겠다고 하면 그때 권한을 묻는다 (한 번만)', (tester) async {
      final (scheduler, _) = await openResult(tester, allowed: false, justSubmitted: true);
      expect(find.text('복습 알림을 받을까요?'), findsOneWidget);
      expect(scheduler.asked, 0); // 설명 창이 먼저, 시스템 창은 아직
      await tester.tap(find.text('알림 받기'));
      await tester.pumpAndSettle();
      expect(scheduler.asked, 1);
      // 같은 실행에서 다시 제출해도 또 묻지 않는다
      await tester.tap(find.byTooltip('닫기'));
      await tester.pumpAndSettle();
    });

    testWidgets('나중에를 누르면 묻지 않는다', (tester) async {
      final (scheduler, _) = await openResult(tester, allowed: false, justSubmitted: true);
      await tester.tap(find.text('나중에'));
      await tester.pumpAndSettle();
      expect(scheduler.asked, 0);
      expect(find.text('복습 알림을 받을까요?'), findsNothing);
    });

    testWidgets('이미 허용했거나, 최근 기록에서 다시 볼 때는 안내하지 않는다', (tester) async {
      await openResult(tester, allowed: true, justSubmitted: true);
      expect(find.text('복습 알림을 받을까요?'), findsNothing);
    });

    testWidgets('최근 기록에서 다시 보는 결과에는 안내하지 않는다', (tester) async {
      await openResult(tester, allowed: false, justSubmitted: false);
      expect(find.text('복습 알림을 받을까요?'), findsNothing);
    });
  });

  test('복습 알림 예약: 로그인하면 계산해서 예약하고, 알림을 끄면 지운다', () async {
    final scheduler = RecordingScheduler();
    final puzzles = FakePuzzleRepository(puzzles: testPuzzles);
    // 오답 노트 시계를 이틀 뒤로: 제출한 단어들이 이미 복습 차례다
    final attempts = FakeAttemptRepository(puzzles, isCorrect: testIsCorrect, clock: () => DateTime.now().add(const Duration(days: 2)));
    final a = await attempts.start('beg-001');
    await attempts.finish(a.attemptId);
    final auth = FakeAuthRepository();
    addTearDown(auth.dispose);
    await auth.signUp(email: 'user@example.com', password: 'password1', nickname: '태웅');
    final container = ProviderContainer(overrides: [
      authRepositoryProvider.overrideWithValue(auth),
      puzzleRepositoryProvider.overrideWithValue(puzzles),
      attemptRepositoryProvider.overrideWithValue(attempts),
      reminderSchedulerProvider.overrideWithValue(scheduler),
    ]);
    addTearDown(container.dispose);
    // 로그인 상태는 스트림으로 들어온다: 지켜보기 시작한 뒤 로그인한다.
    final sub = container.listen(reviewReminderProvider, (_, _) {});
    addTearDown(sub.close);
    await auth.signIn(email: 'user@example.com', password: 'password1');

    final at = await container.read(reviewReminderProvider.future);
    expect(at, isNotNull);
    expect((at!.hour, at.minute), (20, 0)); // 기본 저녁 8시
    expect(scheduler.scheduled, [at]);
    expect(scheduler.asked, 0); // 예약하면서 권한을 묻지 않는다

    await container.read(notifySettingsProvider.notifier).save(const NotifySettings(enabled: false));
    expect(await container.read(reviewReminderProvider.future), isNull);
    expect(scheduler.scheduled.last, isNull);
  });

  test('글꼴 통일: 본문·설명도 제목·버튼과 같은 Jua (영단어·숫자만 Fredoka)', () {
    expect([V3Text.title, V3Text.button, V3Text.body, V3Text.caption].map((t) => t.fontFamily).toSet(), {V3Fonts.jua});
    final theme = AppTheme.light;
    expect([theme.textTheme.bodyLarge, theme.textTheme.bodyMedium, theme.textTheme.bodySmall, theme.textTheme.labelSmall].map((t) => t!.fontFamily).toSet(), {V3Fonts.jua});
    expect(V3Text.word(16).fontFamily, V3Fonts.fredoka);
  });
}
