import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:wordcross/app/app.dart';
import 'package:wordcross/app/main_shell.dart';
import 'package:wordcross/app/router.dart';
import 'package:wordcross/features/auth/auth_providers.dart';
import 'package:wordcross/features/auth/fake_auth_repository.dart';
import 'package:wordcross/features/play/attempt_repository.dart';
import 'package:wordcross/features/play/fake_attempt_repository.dart';
import 'package:wordcross/features/play/fake_puzzle_repository.dart';
import 'package:wordcross/features/play/play_providers.dart';
import 'package:wordcross/features/play/puzzle.dart';
import 'package:wordcross/features/play/puzzle_repository.dart';
import 'package:wordcross/features/puzzles/grid_preview.dart';
import 'package:wordcross/features/puzzles/puzzle_list_screen.dart';

/// 로그인한 상태로 퍼즐 탭을 연다.
Future<void> openPuzzleTab(WidgetTester tester, PuzzleRepository puzzles, {AttemptRepository? attempts}) async {
  final auth = FakeAuthRepository();
  addTearDown(auth.dispose);
  await auth.signUp(email: 'user@example.com', password: 'password1', nickname: '태웅');
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        authRepositoryProvider.overrideWithValue(auth),
        puzzleRepositoryProvider.overrideWithValue(puzzles),
        attemptRepositoryProvider.overrideWithValue(attempts ?? FakeAttemptRepository(puzzles)),
      ],
      child: const WordCrossApp(),
    ),
  );
  await tester.pumpAndSettle();
  await tester.tap(find.text('퍼즐').last);
  await tester.pumpAndSettle();
}

Finder chip(String label) => find.descendant(of: find.byType(SingleChildScrollView), matching: find.text(label));

/// 실패하는 저장소: 오류 화면과 다시 시도를 확인한다.
class _FailingRepository implements PuzzleRepository {
  int calls = 0;

  @override
  Future<List<PuzzleSummary>> listPuzzles() async {
    calls++;
    throw const PuzzleFailure('퍼즐 목록을 불러오지 못했어요. 인터넷 연결을 확인해 주세요.');
  }

  @override
  Future<PuzzleData> fetchPuzzle(String puzzleId) => throw UnimplementedError();
}

void main() {
  group('PuzzleLevel·PuzzleSummary', () {
    test('예상 시간은 난이도별 단어당 시간으로 어림한다 (Figma v3 2-2 예시와 같게)', () {
      expect(PuzzleLevel.beginner.estimatedMinutes(18), 6);
      expect(PuzzleLevel.intermediate.estimatedMinutes(28), 12);
      expect(PuzzleLevel.advanced.estimatedMinutes(32), 20);
      expect(PuzzleLevel.beginner.estimatedMinutes(0), 1);
    });

    test('목록은 초급 → 중급 → 고급, 같은 난이도는 id 순', () {
      PuzzleSummary p(String id, String level) => PuzzleSummary(id: id, level: level, rows: 9, cols: 9, wordCount: 10);
      final list = [p('adv-001', 'advanced'), p('beg-002', 'beginner'), p('mid-001', 'intermediate'), p('beg-001', 'beginner')]
        ..sort(PuzzleSummary.compare);
      expect(list.map((e) => e.id), ['beg-001', 'beg-002', 'mid-001', 'adv-001']);
      expect(list.first.title, '초급 #001');
      expect(list.first.sizeLabel, '9×9');
    });

    test('puzzles 테이블 행을 읽는다', () {
      final s = PuzzleSummary.fromJson({'id': 'mid-012', 'level': 'intermediate', 'rows': 13, 'cols': 13, 'word_count': 28});
      expect(s.title, '중급 #012');
      expect(s.wordCount, 28);
      expect(s.estimatedMinutes, 12);
    });
  });

  testWidgets('샘플 퍼즐이 난이도 순으로 카드로 나오고, 필터로 거른다', (tester) async {
    await openPuzzleTab(tester, FakePuzzleRepository());

    expect(find.byType(MainNavBar), findsOneWidget);
    expect(find.text('초급 #001'), findsOneWidget);
    expect(find.text('중급 #001'), findsOneWidget);
    // 고급 카드는 화면 아래쪽이라 스크롤해서 확인한다.
    await tester.scrollUntilVisible(find.text('고급 #002'), 200, scrollable: find.byType(Scrollable).last);
    expect(find.text('고급 #002'), findsOneWidget);

    await tester.tap(chip('중급'));
    await tester.pumpAndSettle();
    expect(find.byType(PuzzleCard), findsNWidgets(2));
    expect(find.text('초급 #001'), findsNothing);
    expect(find.text('중급 #002'), findsOneWidget);

    await tester.tap(chip('전체'));
    await tester.pumpAndSettle();
    expect(find.text('초급 #001'), findsOneWidget);
  });

  testWidgets('카드를 누르면 상세(미리보기·크기·단어·예상 시간·규칙)가 열리고, 시작하기로 풀이가 열린다', (tester) async {
    final repo = FakePuzzleRepository();
    await openPuzzleTab(tester, repo);
    final first = (await repo.listPuzzles()).first;
    final puzzle = await repo.fetchPuzzle(first.id);
    final minutes = first.estimatedMinutes;
    final across = puzzle.clues.where((c) => c.dir == Direction.across).length;

    expect(find.text('${first.sizeLabel} · 단어 ${first.wordCount}개 · 약 $minutes분'), findsOneWidget);

    await tester.tap(find.text(first.title));
    await tester.pumpAndSettle();
    expect(find.text('퍼즐 상세'), findsOneWidget);
    expect(find.byType(MainNavBar), findsNothing);
    expect(find.byType(GridPreview), findsOneWidget);
    expect(find.text(first.title), findsOneWidget);
    expect(find.text(first.sizeLabel), findsOneWidget);
    expect(find.text('${first.wordCount}개'), findsOneWidget);
    expect(find.text('약 $minutes분'), findsOneWidget);
    // 규칙 카드는 작은 화면에서 아래쪽이라 스크롤해서 확인한다.
    final rule = find.text('가로 $across개 · 세로 ${first.wordCount - across}개 단어가 들어 있어요');
    await tester.scrollUntilVisible(rule, 120, scrollable: find.byType(Scrollable).first);
    expect(rule, findsOneWidget);

    await tester.tap(find.text('시작하기'));
    await tester.pumpAndSettle();
    expect(find.text('0 / ${first.wordCount} 단어'), findsOneWidget);
  });

  testWidgets('상세 버튼은 푸는 중이면 이어 풀기, 끝냈으면 다시 풀기', (tester) async {
    final puzzles = FakePuzzleRepository();
    final attempts = FakeAttemptRepository(puzzles);
    await attempts.start('beg-001');
    final done = await attempts.start('beg-002');
    await attempts.finish(done.attemptId);
    await openPuzzleTab(tester, puzzles, attempts: attempts);
    Future<String?> label(String title) async {
      await tester.tap(find.text(title));
      await tester.pumpAndSettle();
      final text = find.descendant(of: find.byKey(const ValueKey('detail-start')), matching: find.byType(Text));
      final value = tester.widget<Text>(text).data;
      await tester.tap(find.byTooltip('뒤로'));
      await tester.pumpAndSettle();
      return value;
    }

    expect(await label('초급 #001'), '이어 풀기');
    expect(await label('초급 #002'), '다시 풀기');
    expect(await label('중급 #001'), '시작하기');
  });

  testWidgets('없는 퍼즐의 상세를 열면 오류와 다시 시도 버튼을 보여 준다', (tester) async {
    await openPuzzleTab(tester, FakePuzzleRepository());
    final router = ProviderScope.containerOf(tester.element(find.byType(MaterialApp))).read(routerProvider);
    router.go(Routes.puzzleDetailPath('nope-999'));
    await tester.pumpAndSettle();
    expect(find.text('퍼즐을 찾을 수 없어요.'), findsOneWidget);
    expect(find.text('다시 시도'), findsOneWidget);
  });

  testWidgets('공개된 퍼즐이 없으면 안내를 보여 준다', (tester) async {
    await openPuzzleTab(tester, FakePuzzleRepository(puzzles: const {}));
    expect(find.text('아직 공개된 퍼즐이 없어요'), findsOneWidget);
  });

  testWidgets('불러오지 못하면 오류와 다시 시도 버튼을 보여 준다', (tester) async {
    final repo = _FailingRepository();
    await openPuzzleTab(tester, repo);
    expect(find.text('퍼즐 목록을 불러오지 못했어요. 인터넷 연결을 확인해 주세요.'), findsOneWidget);

    // 홈(로컬 모드의 오늘의 퍼즐)도 목록을 읽으므로, 다시 시도 전후로 센다.
    final before = repo.calls;
    await tester.tap(find.text('다시 시도'));
    await tester.pumpAndSettle();
    expect(repo.calls, before + 1);
  });
}
