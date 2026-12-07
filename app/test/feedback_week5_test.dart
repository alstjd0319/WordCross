// 교수님 5주차 피드백: 진행 게이지 위치·이름표, 실시간 점수, 서버 기준 시각, 어두운 막 경계 번짐,
// ✕로 힌트를 닫으면 선택도 풀기, 최근 기록 시간 글꼴·색.
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:wordcross/app/theme.dart';
import 'package:wordcross/features/auth/auth_providers.dart';
import 'package:wordcross/features/auth/auth_repository.dart';
import 'package:wordcross/features/play/attempt.dart';
import 'package:wordcross/features/play/fake_attempt_repository.dart';
import 'package:wordcross/features/play/fake_puzzle_repository.dart';
import 'package:wordcross/features/play/play_providers.dart';
import 'package:wordcross/features/play/play_screen.dart';
import 'package:wordcross/features/play/widgets/grid_spotlight.dart';
import 'package:wordcross/features/play/widgets/puzzle_grid.dart';
import 'package:wordcross/features/wrong_notes/wrong_word.dart';

import 'check_submit_test.dart' show FlakyAttempts, cell, newAttempts, openPlay, tapCheck, type;
import 'fixtures/test_puzzles.dart';
import 'home_test.dart' show openHome;

/// 서버처럼 풀이 응답마다 실시간 값(total_score·server_now 등)을 붙여 주는 저장소.
/// 서버 시계는 기기보다 [serverAhead]만큼 빠르다 (에뮬레이터 시계를 바꾼 것과 같은 상황).
class LiveAttempts extends FlakyAttempts {
  LiveAttempts({this.serverAhead = Duration.zero, this.checkScore = 0})
      : super(FakeAttemptRepository(
          FakePuzzleRepository(puzzles: testPuzzles),
          isCorrect: testIsCorrect,
          answerOf: (_, clueId) => testAnswers[clueId],
        ));

  final Duration serverAhead;

  /// 확인 응답의 total_score. 화면이 격자 계산 대신 서버 값을 쓰는지 보려고 일부러 다른 값을 준다.
  final int checkScore;

  LiveStats _live(int total) => LiveStats(
        totalScore: total,
        maxScore: 2400,
        solvedCount: 0,
        wordCount: 24,
        serverNow: DateTime.now().add(serverAhead),
        elapsedSec: 0,
      );

  @override
  Future<AttemptStart> start(String puzzleId) async {
    final s = await super.start(puzzleId);
    return AttemptStart(attemptId: s.attemptId, resumed: s.resumed, words: s.words, startedAt: s.startedAt, live: _live(0));
  }

  @override
  Future<CheckResult> check({
    required int attemptId,
    required int clueId,
    required String guess,
    required String requestId,
  }) async {
    final r = await super.check(attemptId: attemptId, clueId: clueId, guess: guess, requestId: requestId);
    return CheckResult(
      correct: r.correct,
      solved: r.solved,
      revealed: r.revealed,
      tries: r.tries,
      triesLeft: r.triesLeft,
      score: r.score,
      counted: r.counted,
      answer: r.answer,
      live: _live(checkScore),
    );
  }
}

String scoreLabel(WidgetTester tester) => tester.widget<Text>(find.byKey(const ValueKey('play-score'))).textSpan!.toPlainText();

ProviderContainer containerOf(WidgetTester tester) => ProviderScope.containerOf(tester.element(find.byType(MaterialApp)));

void main() {
  group('실시간 값 읽기', () {
    test('풀이 응답의 total_score·server_now 를 읽고, 없으면 null', () {
      final r = CheckResult.fromJson({
        'correct': true,
        'tries': 1,
        'tries_left': 4,
        'score': 100,
        'total_score': 270,
        'max_score': 1900,
        'solved_count': 3,
        'word_count': 19,
        'server_now': '2026-12-07T05:10:12Z',
        'elapsed_sec': 412,
      });
      final live = r.live!;
      expect((live.totalScore, live.maxScore, live.solvedCount, live.wordCount, live.elapsedSec), (270, 1900, 3, 19, 412));
      expect(live.serverNow, DateTime.utc(2026, 12, 7, 5, 10, 12));
      expect(CheckResult.fromJson({'correct': false, 'tries': 1, 'tries_left': 4}).live, isNull);
      expect(LetterHint.fromJson({'index': 0, 'letter': 'a', 'total_score': 5}).live?.totalScore, 5);
    });

    test('천 단위 쉼표', () {
      expect([commaNumber(0), commaNumber(950), commaNumber(1900), commaNumber(12345)], ['0', '950', '1,900', '12,345']);
    });
  });

  group('실시간 점수', () {
    testWidgets('로컬 모드: 맞히면 맞힌 단어 점수의 합으로 바로 오른다', (tester) async {
      await openPlay(tester);
      expect(scoreLabel(tester), '0점 / 2,400');
      await type(tester, 'BRANCH');
      await tapCheck(tester);
      expect(scoreLabel(tester), '100점 / 2,400');
    });

    testWidgets('서버가 total_score 를 주면 그 값을 보여 준다', (tester) async {
      await openPlay(tester, attempts: LiveAttempts(checkScore: 777));
      await type(tester, 'BRANCH');
      await tapCheck(tester);
      expect(scoreLabel(tester), '777점 / 2,400');
    });
  });

  group('진행 게이지', () {
    testWidgets('이름표("진행")와 단어 수가 붙어 있고, 맞히면 오른다', (tester) async {
      await openPlay(tester);
      final gauge = find.byKey(const ValueKey('play-progress'));
      expect(find.descendant(of: gauge, matching: find.text('진행')), findsOneWidget);
      expect(find.descendant(of: gauge, matching: find.text('0 / 24 단어')), findsOneWidget);
      await type(tester, 'BRANCH');
      await tapCheck(tester);
      expect(find.descendant(of: gauge, matching: find.text('1 / 24 단어')), findsOneWidget);
    });

    for (final size in const [Size(411, 914), Size(360, 800)]) {
      testWidgets('제목줄과 격자 사이 빈 곳의 가운데에 있다 (${size.width.toInt()}×${size.height.toInt()})', (tester) async {
        tester.view.physicalSize = size;
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.reset);
        await openPlay(tester);
        final header = tester.getRect(find.byKey(const ValueKey('play-close')));
        final gauge = tester.getRect(find.byKey(const ValueKey('play-progress')));
        final grid = tester.getRect(find.byType(PuzzleGrid));
        expect(gauge.top, greaterThan(header.bottom));
        expect(gauge.bottom, lessThan(grid.top));
        // 격자 자리 윗변과 격자 사이 빈 곳의 가운데 (위아래 여백이 같다)
        final area = tester.getRect(find.byType(InteractiveViewer));
        final above = gauge.top - area.top, below = grid.top - gauge.bottom;
        expect((above - below).abs(), lessThan(1.5));
      });
    }

    testWidgets('빈 곳이 좁은 작은 화면(320×568)에서는 격자 위에 따로 자리를 두고 겹치지 않는다', (tester) async {
      tester.view.physicalSize = const Size(320, 568);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await openPlay(tester);
      final gauge = tester.getRect(find.byKey(const ValueKey('play-progress')));
      final grid = tester.getRect(find.byType(PuzzleGrid));
      expect(gauge.bottom, lessThanOrEqualTo(grid.top));
      expect(tester.takeException(), isNull);
    });
  });

  group('서버 기준 시각 (기기 시계가 서버와 다를 때)', () {
    testWidgets('풀이 응답의 server_now 로 기기 시계 차이를 재고, 이어 풀 때도 잰다', (tester) async {
      final attempts = LiveAttempts(serverAhead: const Duration(days: 1));
      await openPlay(tester, attempts: attempts);
      final container = containerOf(tester);
      final serverNow = container.read(serverNowProvider)();
      // 기기 시계가 서버보다 하루 늦다 → 서버 기준 지금은 기기 시계 + 1일
      expect(serverNow.difference(DateTime.now()).inHours, inInclusiveRange(23, 24));
    });

    test('서버 시각을 받은 뒤에는 기기 시계를 바꿔도 서버 기준 지금 시각이 튀지 않는다', () {
      var device = DateTime.utc(2026, 12, 6, 13);
      final container = ProviderContainer(overrides: [
        serverClockProvider.overrideWith(() => ServerClock(deviceClock: () => device)),
      ]);
      addTearDown(container.dispose);
      // 서버 시각을 받기 전에는 기기 시계
      expect(container.read(serverNowProvider)(), device);
      final server = DateTime.utc(2026, 12, 6, 13, 0, 30);
      container.read(serverClockProvider.notifier).measure(server);
      // 기기 시계를 하루 뒤로 바꿔도 (에뮬레이터 날짜 변경) 서버 기준 시각은 그대로 흐른다
      device = device.add(const Duration(days: 1));
      final now = container.read(serverNowProvider)();
      expect(now.difference(server).inSeconds, inInclusiveRange(0, 2));
      // 기준점이 바뀌면 serverNowProvider 값도 다른 값으로 바뀐다. 같은 값이면 이것을 watch 하는
      // 퍼즐 목록 상태 등이 다시 계산되지 않는다 (에뮬레이터 확인 때 목록이 "시작 전"으로 남았던 원인).
      final before2h = container.read(serverNowProvider);
      container.read(serverClockProvider.notifier).measure(server.add(const Duration(hours: 2)));
      final after2h = container.read(serverNowProvider);
      expect(after2h, isNot(equals(before2h)));
      expect(after2h().difference(server).inMinutes, inInclusiveRange(119, 121));
      container.read(serverClockProvider.notifier).measure(server);
      // 1초 안의 차이로는 기준점을 바꾸지 않는다 (목록·홈이 괜히 다시 계산되지 않게)
      final before = container.read(serverClockProvider);
      container.read(serverClockProvider.notifier).measure(server.add(const Duration(milliseconds: 300)));
      expect(container.read(serverClockProvider), same(before));
    });

    test('오답 노트: 서버가 준 due 를 기기 시계보다 믿는다', () {
      final tomorrow = DateTime.now().add(const Duration(days: 1));
      final w = WrongWord(wordId: 1, word: 'NOTE', nextReviewAt: tomorrow, due: true);
      expect(w.statusAt(DateTime.now()), ReviewStatus.due);
      final local = WrongWord(wordId: 2, word: 'RENT', nextReviewAt: tomorrow);
      expect(local.statusAt(DateTime.now()), ReviewStatus.upcoming);
      expect(WrongWord.fromJson({'word_id': 3, 'word': 'pet', 'next_review_at': '2026-12-08T00:00:00Z', 'due': false}).due, isFalse);
    });

    test('퍼즐 목록 "푸는 중": 서버 기준 지금 시각으로 24시간을 잰다', () {
      final started = DateTime.utc(2026, 12, 6, 12);
      final record = AttemptRecord(puzzleId: 'beg-001', status: 'in_progress', startedAt: started);
      // 서버 기준으로는 23시간 지남 → 푸는 중
      expect(PuzzleProgress.fromRecords([record], now: started.add(const Duration(hours: 23)))['beg-001']?.status, PuzzleStatus.inProgress);
      // 기기 시계가 하루 빨라 25시간 지난 것처럼 보이면 시작 전으로 보인다 → 그래서 서버 기준 시각을 쓴다
      expect(PuzzleProgress.fromRecords([record], now: started.add(const Duration(hours: 25)))['beg-001'], isNull);
    });

    test('홈 응답(오늘의 퍼즐·내 기록)의 server_now 를 읽고, 없으면 null', () {
      final t = TodayPuzzle.fromJson({'puzzle_id': 'beg-001', 'server_now': '2026-12-07T03:00:00Z'});
      expect(t.serverNow, DateTime.utc(2026, 12, 7, 3));
      final r = MyRecords.fromJson({'streak_days': 2, 'recent': [], 'server_now': '2026-12-07T03:00:00Z'});
      expect(r.serverNow, DateTime.utc(2026, 12, 7, 3));
      expect(TodayPuzzle.fromJson({'puzzle_id': null}).serverNow, isNull);
      expect(MyRecords.fromJson({'streak_days': 0, 'recent': []}).serverNow, isNull);
    });

    for (final which in ['오늘의 퍼즐', '내 기록']) {
      test('앱을 켜고 홈이 $which 을 받으면, 퍼즐을 열기 전에도 서버 시계를 맞춘다', () async {
        final server = DateTime.now().toUtc().add(const Duration(days: 1));
        final container = ProviderContainer(overrides: [
          currentUserProvider.overrideWith((ref) => Stream.value(const AppUser(id: 'u1', email: 'u1@test'))),
          attemptRepositoryProvider.overrideWithValue(_HomeClockAttempts(server)),
        ]);
        addTearDown(container.dispose);
        expect(container.read(serverNowProvider)().difference(DateTime.now()).inHours, 0);
        // 홈 화면처럼 계속 지켜본다 (지켜보는 곳이 없으면 로그인 정보를 받기 전에 정리된다)
        if (which == '오늘의 퍼즐') {
          await container.listen(todayPuzzleProvider.future, (_, _) {}).read();
        } else {
          await container.listen(myRecordsProvider.future, (_, _) {}).read();
        }
        expect(container.read(serverNowProvider)().difference(DateTime.now()).inHours, inInclusiveRange(23, 24));
      });
    }
  });

  group('스포트라이트 경계', () {
    testWidgets('노란 테두리 선 없이, 칸 크기에 맞춰 넓게 번진다', (tester) async {
      await openPlay(tester);
      expect(find.byKey(const ValueKey('grid-spotlight-hole')), findsNothing); // 경계를 또렷하게 하던 선은 없다
      final spot = tester.widget<GridSpotlight>(find.byType(GridSpotlight));
      final shade = tester.widget<CustomPaint>(find.byKey(const ValueKey('grid-spotlight-shade'))).painter! as SpotlightShade;
      expect(shade.holeSigma, closeTo(GridSpotlight.holeSigmaFor(spot.cell), 0.01));
      expect(shade.holeSigma, greaterThanOrEqualTo(GridSpotlight.edgeSigma)); // 예전(4px)보다 좁지 않게
      expect(GridSpotlight.holeSigmaFor(44), closeTo(6.6, 0.01)); // 칸이 크면(9×9 격자) 그만큼 넓게
    });
  });

  group('힌트 말풍선 ✕', () {
    testWidgets('✕로 닫으면 고른 단어 강조(어두운 막)도 꺼진다', (tester) async {
      await openPlay(tester);
      expect(find.byKey(const ValueKey('grid-spotlight-shade')), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('hint-close')));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('grid-spotlight-shade')), findsNothing);
      expect(find.byKey(const ValueKey('hint-bubble')), findsNothing);
      // 칸을 누르면 다시 골라지고 말풍선이 뜬다
      await tester.tap(cell(0, 0));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('grid-spotlight-shade')), findsOneWidget);
      expect(find.byKey(const ValueKey('hint-bubble')), findsOneWidget);
    });
  });

  group('홈 최근 기록', () {
    testWidgets('기록 시간은 제목·점수와 같은 글꼴(Jua)에 옅은 회색', (tester) async {
      final puzzles = FakePuzzleRepository();
      final repo = FakeAttemptRepository(puzzles);
      final a = await repo.start('beg-002');
      await repo.finish(a.attemptId);
      await openHome(tester, attempts: repo);
      final day = find.byKey(ValueKey('home-recent-day-${a.attemptId}'));
      await tester.scrollUntilVisible(day, 200, scrollable: find.byType(Scrollable).first);
      final text = tester.widget<Text>(day);
      expect(text.data, '오늘');
      expect(text.style?.fontFamily, V3Fonts.jua);
      expect(text.style?.color, V3Colors.faint);
    });
  });

  testWidgets('게이지는 단어마다 한 칸으로 눈금을 나눈다', (tester) async {
    Future<void> pump(int total) => tester.pumpWidget(
          MaterialApp(home: Scaffold(body: SizedBox(width: 300, child: ProgressGauge(done: 1, total: total)))),
        );
    await pump(20);
    final ticks = tester.widget<CustomPaint>(find.byKey(ProgressGauge.ticksKey));
    expect((ticks.painter! as GaugeTicks).count, 20);
    // 1칸만 찼어도 눈금은 막대 전체 폭에 그린다
    expect(tester.getSize(find.byKey(ProgressGauge.ticksKey)).width, greaterThan(100));
    await pump(1); // 한 칸이면 나눌 선이 없다
    expect(find.byKey(ProgressGauge.ticksKey), findsNothing);
    await pump(ProgressGauge.maxTicks + 1); // 너무 많으면 그리지 않는다
    expect(find.byKey(ProgressGauge.ticksKey), findsNothing);
  });

  test('ProgressGauge 는 끝낸 단어 비율을 그린다', () {
    expect(const ProgressGauge(done: 3, total: 19).done, 3);
    expect(newAttempts(), isA<FlakyAttempts>());
  });
}


/// 홈 응답에 서버 시각(기기보다 [serverNow] 만큼 다른)을 붙여 주는 저장소.
class _HomeClockAttempts extends FakeAttemptRepository {
  _HomeClockAttempts(this.serverNow) : super(FakePuzzleRepository(puzzles: testPuzzles));

  final DateTime serverNow;

  @override
  Future<TodayPuzzle> todayPuzzle() async => TodayPuzzle(puzzleId: 'beg-001', serverNow: serverNow);

  @override
  Future<MyRecords> myRecords() async => MyRecords(serverNow: serverNow);
}