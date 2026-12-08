// 4주차: 홈 화면 (Figma v3 2-1).
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:wordcross/app/app.dart';
import 'package:wordcross/features/auth/auth_providers.dart';
import 'package:wordcross/features/auth/fake_auth_repository.dart';
import 'package:wordcross/features/home/home_summary.dart';
import 'package:wordcross/features/play/attempt.dart';
import 'package:wordcross/features/play/attempt_repository.dart';
import 'package:wordcross/features/play/fake_attempt_repository.dart';
import 'package:wordcross/features/play/fake_puzzle_repository.dart';
import 'package:wordcross/features/play/play_providers.dart';
import 'package:wordcross/features/play/puzzle.dart';
import 'package:wordcross/features/play/result_screen.dart';
import 'package:wordcross/features/puzzles/puzzle_detail_screen.dart';
import 'package:wordcross/features/review/review_reminder.dart';
import 'package:wordcross/features/puzzles/puzzle_list_screen.dart';
import 'package:wordcross/features/wrong_notes/wrong_notes_screen.dart';

AttemptRecord done(String id, DateTime at, {int score = 100}) =>
    AttemptRecord(puzzleId: id, status: 'finished', startedAt: at, finishedAt: at, score: score, totalCount: 10);

/// 서버 함수(get_today_puzzle, get_my_records)가 준 값을 그대로 돌려주는 저장소.
class ServerHome extends FakeAttemptRepository {
  ServerHome(super.puzzles, {this.today, this.records = MyRecords.empty, this.fail = false});

  final TodayPuzzle? today;
  final MyRecords records;
  final bool fail;

  @override
  Future<TodayPuzzle> todayPuzzle() async {
    if (fail) throw AttemptFailure(AttemptError.network);
    return today ?? const TodayPuzzle(puzzleId: null);
  }

  @override
  Future<MyRecords> myRecords() async => records;
}

/// 로그인한 상태로 홈을 연다.
Future<FakeAttemptRepository> openHome(
  WidgetTester tester, {
  FakeAttemptRepository? attempts,
  FakePuzzleRepository? puzzles,
  ReminderScheduler? reminders,
}) async {
  final list = puzzles ?? FakePuzzleRepository();
  final repo = attempts ?? FakeAttemptRepository(list);
  final auth = FakeAuthRepository();
  addTearDown(auth.dispose);
  await auth.signUp(email: 'user@example.com', password: 'password1', nickname: '태웅');
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        authRepositoryProvider.overrideWithValue(auth),
        puzzleRepositoryProvider.overrideWithValue(list),
        attemptRepositoryProvider.overrideWithValue(repo),
        if (reminders != null) reminderSchedulerProvider.overrideWithValue(reminders),
      ],
      child: const WordCrossApp(),
    ),
  );
  await tester.pumpAndSettle();
  return repo;
}

void main() {
  group('홈 계산', () {
    final now = DateTime(2026, 11, 30, 15);

    test('연속 학습 일수', () {
      expect(streakDays(const [], now), 0);
      expect(streakDays([done('a', now), done('b', now.subtract(const Duration(days: 1)))], now), 2);
      // 오늘 아직 안 풀었어도 어제까지 이어졌으면 센다.
      expect(streakDays([done('a', now.subtract(const Duration(days: 1))), done('b', now.subtract(const Duration(days: 2)))], now), 2);
      // 하루 빠지면 끊긴다.
      expect(streakDays([done('a', now), done('b', now.subtract(const Duration(days: 2)))], now), 1);
      expect(streakDays([done('a', now.subtract(const Duration(days: 3)))], now), 0);
      // 진행 중 기록은 세지 않는다.
      expect(streakDays([AttemptRecord(puzzleId: 'a', status: 'in_progress', startedAt: now)], now), 0);
    });

    test('최근 기록은 제출한 것만 최신 순으로 3개', () {
      final r = recentRecords([
        done('a', now.subtract(const Duration(days: 3))),
        done('b', now),
        AttemptRecord(puzzleId: 'c', status: 'in_progress', startedAt: now),
        done('d', now.subtract(const Duration(days: 1))),
        done('e', now.subtract(const Duration(days: 5))),
      ]);
      expect(r.map((e) => e.puzzleId), ['b', 'd', 'a']);
    });

    test('며칠 전', () {
      expect(relativeDay(now, now), '오늘');
      expect(relativeDay(now.subtract(const Duration(days: 1)), now), '어제');
      expect(relativeDay(now.subtract(const Duration(days: 3)), now), '3일 전');
    });

    test('오늘의 퍼즐은 초급·중급에서 날마다 돌아가며 고른다', () {
      PuzzleSummary p(String id, String level) => PuzzleSummary(id: id, level: level, rows: 9, cols: 9, wordCount: 10);
      final all = [p('adv-001', 'advanced'), p('mid-001', 'intermediate'), p('beg-002', 'beginner'), p('beg-001', 'beginner')];
      final picks = {for (var d = 0; d < 3; d++) pickTodayPuzzle(all, now.add(Duration(days: d)))!.id};
      expect(picks, {'beg-001', 'beg-002', 'mid-001'});
      expect(pickTodayPuzzle(all, now)!.id, pickTodayPuzzle(all, now.add(const Duration(hours: 5)))!.id); // 같은 날은 같은 퍼즐
      expect(pickTodayPuzzle([p('adv-001', 'advanced')], now), isNull);
    });
  });

  group('홈 화면', () {
    testWidgets('인사, 오늘의 퍼즐, 난이도별 시작, 복습 줄을 보여 준다', (tester) async {
      await openHome(tester);
      expect(find.text('안녕하세요, 태웅님'), findsOneWidget);
      expect(find.text('오늘도 한 판 풀어 볼까요?'), findsOneWidget);
      final today = pickTodayPuzzle(await FakePuzzleRepository().listPuzzles(), DateTime.now())!;
      expect(find.descendant(of: find.byKey(const ValueKey('home-today')), matching: find.text(today.title)), findsOneWidget);
      expect(find.text('시작하기'), findsOneWidget);
      expect(find.byKey(const ValueKey('home-streak')), findsNothing); // 아직 푼 퍼즐이 없다
      expect(find.text('복습할 단어 0개'), findsOneWidget);
      expect(find.textContaining('아직 푼 퍼즐이 없어요'), findsOneWidget);
    });

    testWidgets('오늘의 퍼즐 시작하기는 퍼즐 상세로 간다', (tester) async {
      await openHome(tester);
      await tester.tap(find.byKey(const ValueKey('home-today-start')));
      await tester.pumpAndSettle();
      expect(find.byType(PuzzleDetailScreen), findsOneWidget);
    });

    testWidgets('난이도별 시작은 그 난이도로 거른 퍼즐 목록을 연다', (tester) async {
      await openHome(tester);
      await tester.tap(find.byKey(const ValueKey('home-level-intermediate')));
      await tester.pumpAndSettle();
      expect(find.byType(PuzzleListScreen), findsOneWidget);
      expect(find.byType(PuzzleCard), findsNWidgets(2));
      expect(find.text('중급 #001'), findsOneWidget);
      expect(find.text('초급 #001'), findsNothing);
    });

    testWidgets('퍼즐을 제출하면 최근 기록과 연속 학습 일수가 보인다', (tester) async {
      final puzzles = FakePuzzleRepository();
      final repo = FakeAttemptRepository(puzzles);
      final a = await repo.start('beg-002');
      await repo.finish(a.attemptId);
      await openHome(tester, attempts: repo);
      expect(find.text('1일 연속'), findsOneWidget);
      await tester.scrollUntilVisible(find.text('0점'), 200, scrollable: find.byType(Scrollable).first);
      expect(find.text('초급 #002'), findsWidgets);
      expect(find.text('0점'), findsOneWidget);
      expect(find.text('오늘'), findsOneWidget);
    });

    testWidgets('오늘의 퍼즐·연속 학습 일수·최근 기록은 서버가 준 값을 보여 준다', (tester) async {
      final puzzles = FakePuzzleRepository();
      final now = DateTime.now();
      await openHome(
        tester,
        puzzles: puzzles,
        attempts: ServerHome(
          puzzles,
          today: const TodayPuzzle(
            puzzleId: 'mid-002',
            progress: PuzzleProgress(status: PuzzleStatus.inProgress, bestScore: 1500),
          ),
          records: MyRecords(streakDays: 4, recent: [
            RecentRecord(attemptId: 9, puzzleId: 'mid-001', level: 'intermediate', score: 2100, finishedAt: now),
            RecentRecord(attemptId: 8, puzzleId: 'beg-001', level: 'beginner', score: 1700, finishedAt: now.subtract(const Duration(days: 1))),
            RecentRecord(attemptId: 7, puzzleId: 'beg-002', level: 'beginner', score: 900, finishedAt: now.subtract(const Duration(days: 2))),
            RecentRecord(attemptId: 6, puzzleId: 'beg-003', level: 'beginner', score: 800, finishedAt: now.subtract(const Duration(days: 3))),
          ]),
        ),
      );
      final card = find.byKey(const ValueKey('home-today'));
      expect(find.descendant(of: card, matching: find.text('중급 #002')), findsOneWidget);
      expect(find.descendant(of: card, matching: find.text('최고 1500점')), findsOneWidget);
      expect(find.descendant(of: card, matching: find.text('이어 풀기')), findsOneWidget);
      expect(find.text('4일 연속'), findsOneWidget);
      await tester.scrollUntilVisible(find.text('900점'), 200, scrollable: find.byType(Scrollable).first);
      expect(find.text('2100점'), findsOneWidget);
      expect(find.text('어제'), findsOneWidget);
      expect(find.text('800점'), findsNothing); // 최근 기록은 3개까지
    });

    testWidgets('오늘의 퍼즐을 못 받으면 그렇다고 알리고 시작 버튼을 막는다', (tester) async {
      final puzzles = FakePuzzleRepository();
      await openHome(tester, puzzles: puzzles, attempts: ServerHome(puzzles, fail: true));
      expect(find.text('오늘의 퍼즐을 불러오지 못했어요'), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('home-today-start')));
      await tester.pumpAndSettle();
      expect(find.byType(PuzzleDetailScreen), findsNothing);
    });

    testWidgets('최근 기록을 누르면 그 결과를 다시 보고, 닫으면 홈으로 돌아온다', (tester) async {
      final puzzles = FakePuzzleRepository();
      final repo = FakeAttemptRepository(puzzles);
      final a = await repo.start('beg-002');
      await repo.finish(a.attemptId);
      await openHome(tester, attempts: repo);
      final row = find.byKey(ValueKey('home-recent-${a.attemptId}'));
      // 아래 메뉴에 가리지 않게 끝까지 내린다.
      await tester.drag(find.byType(Scrollable).first, const Offset(0, -800));
      await tester.pumpAndSettle();
      await tester.tap(row);
      await tester.pumpAndSettle();
      expect(find.byType(ResultScreen), findsOneWidget);
      expect(find.text('초급 #002'), findsOneWidget);
      await tester.tap(find.byTooltip('닫기'));
      await tester.pumpAndSettle();
      expect(find.byType(ResultScreen), findsNothing);
      expect(find.byKey(const ValueKey('home-list')), findsOneWidget); // 홈으로 돌아옴 (끝까지 내려 둔 채라 맨 위 인사는 화면 밖일 수 있음)
    });

    testWidgets('결과를 못 불러오면 알린다', (tester) async {
      final puzzles = FakePuzzleRepository();
      await openHome(
        tester,
        puzzles: puzzles,
        attempts: ServerHome(puzzles, records: MyRecords(streakDays: 1, recent: [
          RecentRecord(attemptId: 404, puzzleId: 'beg-001', level: 'beginner', score: 100, finishedAt: DateTime.now()),
        ])),
      );
      final row = find.byKey(const ValueKey('home-recent-404'));
      // 아래 메뉴에 가리지 않게 끝까지 내린다.
      await tester.drag(find.byType(Scrollable).first, const Offset(0, -800));
      await tester.pumpAndSettle();
      await tester.tap(row);
      await tester.pumpAndSettle();
      expect(find.byType(ResultScreen), findsNothing);
      expect(find.textContaining('결과를 불러오지 못했어요.'), findsOneWidget);
    });

    testWidgets('복습 줄은 오답 노트로 간다', (tester) async {
      await openHome(tester);
      await tester.scrollUntilVisible(find.byKey(const ValueKey('home-review')), 200, scrollable: find.byType(Scrollable).first);
      await tester.tap(find.byKey(const ValueKey('home-review')));
      await tester.pumpAndSettle();
      expect(find.byType(WrongNotesScreen), findsOneWidget);
    });

    testWidgets('작은 화면(360×640)에서도 넘치지 않는다', (tester) async {
      tester.view.physicalSize = const Size(360, 640);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await openHome(tester);
      expect(tester.takeException(), isNull);
    });
  });
}
