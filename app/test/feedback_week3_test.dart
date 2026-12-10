// 교수님 3주차 피드백: 고른 단어만 밝게, 틀리면 빨간 테두리로 흔들기, 나갈 때 확인, 퍼즐 목록에 풀이 상태.
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:wordcross/app/theme.dart';
import 'package:wordcross/features/play/attempt.dart';
import 'package:wordcross/features/play/fake_attempt_repository.dart';
import 'package:wordcross/features/play/fake_puzzle_repository.dart';
import 'package:wordcross/features/play/widgets/grid_spotlight.dart';
import 'package:wordcross/features/play/widgets/puzzle_grid.dart';
import 'package:wordcross/features/puzzles/puzzle_list_screen.dart';

import 'check_submit_test.dart' show cell, cellColor, openPlay, tapCheck, type;
import 'puzzle_list_test.dart' show openPuzzleTab;

/// 스포트라이트 구멍 (화면 좌표). 격자 안 좌표를 격자 왼쪽 위만큼 옮긴다.
Rect holeOf(WidgetTester tester) {
  final hole = tester.widget<GridSpotlight>(find.byType(GridSpotlight)).hole!;
  return hole.shift(tester.getTopLeft(find.byType(PuzzleGrid)));
}

/// (r0, c0)부터 (r1, c1)까지 칸이 차지하는 사각형 (화면 좌표).
Rect cellsRect(WidgetTester tester, (int, int) from, (int, int) to) =>
    tester.getRect(cell(from.$1, from.$2)).expandToInclude(tester.getRect(cell(to.$1, to.$2)));

void expectRect(Rect a, Rect b) {
  for (final (x, y) in [(a.left, b.left), (a.top, b.top), (a.right, b.right), (a.bottom, b.bottom)]) {
    expect(x, closeTo(y, 0.5));
  }
}

void main() {
  group('고른 단어만 밝게 (스포트라이트)', () {
    testWidgets('1가로를 고르면 그 단어 자리만 구멍이 뚫리고, 칸마다 덮던 그늘은 없다', (tester) async {
      await openPlay(tester);
      // 1가로 BRANCH 는 0행 0~5열.
      expectRect(holeOf(tester), cellsRect(tester, (0, 0), (0, 5)));
      expect(cellColor(tester, 0, 0), V3Colors.butter);
      final foreground = tester
          .widgetList<DecoratedBox>(find.descendant(of: cell(2, 2), matching: find.byType(DecoratedBox)))
          .where((b) => b.position == DecorationPosition.foreground);
      expect(foreground, isEmpty);
    });

    testWidgets('다른 단어를 고르면 구멍이 미끄러져 간다', (tester) async {
      await openPlay(tester);
      final before = holeOf(tester);
      await tester.tap(cell(0, 7));
      await tester.pump();
      await tester.pump(GridSpotlight.duration ~/ 2);
      final middle = tester.widget<GridSpotlight>(find.byType(GridSpotlight));
      expect(middle.hole, isNotNull);
      await tester.pumpAndSettle();
      final after = holeOf(tester);
      expect(after.left, greaterThan(before.left));
      // 2가로 MALL 은 0행 7~10열.
      expectRect(after, cellsRect(tester, (0, 7), (0, 10)));
      // 어두운 막 위의 칸을 눌러도 그대로 골라진다 (막이 터치를 막지 않음).
      expect(cellColor(tester, 0, 7), V3Colors.butter);
    });

    Rect? hole(WidgetTester tester) => tester.widget<GridSpotlight>(find.byType(GridSpotlight)).hole;

    testWidgets('격자 둘레 빈 곳을 누르면 풀리고, 칸을 누르면 다시 켜진다', (tester) async {
      await openPlay(tester);
      expect(hole(tester), isNotNull);
      final blank = tester.getRect(find.byKey(const ValueKey('grid-blank')));
      final grid = tester.getRect(find.byType(PuzzleGrid));
      // 격자 밖 빈 자리 (왼쪽이나 위쪽 여백)
      final spot = grid.left - blank.left > 6 ? Offset(blank.left + 3, grid.center.dy) : Offset(grid.center.dx, blank.top + 3);
      await tester.tapAt(spot);
      await tester.pumpAndSettle();
      expect(hole(tester), isNull);

      await tester.tap(cell(0, 7));
      await tester.pumpAndSettle();
      expect(hole(tester), isNotNull);
    });

    testWidgets('검은 칸을 눌러도 풀리고, 글자를 치면 다시 켜진다', (tester) async {
      await openPlay(tester);
      await tester.tap(cell(0, 6)); // 검은 칸
      await tester.pumpAndSettle();
      expect(hole(tester), isNull);
      await type(tester, 'B');
      await tester.pumpAndSettle();
      expect(hole(tester), isNotNull);
    });
  });

  group('틀리면 빨간 테두리', () {
    testWidgets('틀리면 그 단어 칸이 잠깐 빨간 테두리로 흔들리고 사라진다', (tester) async {
      await openPlay(tester);
      await type(tester, 'AAAAAA');
      await tester.tap(find.byKey(const ValueKey('play-check')));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 150));
      expect(find.byKey(const ValueKey('cell-error')), findsNWidgets(6));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('cell-error')), findsNothing);
    });

    testWidgets('맞히면 빨간 테두리가 없다', (tester) async {
      await openPlay(tester);
      await type(tester, 'BRANCH');
      await tester.tap(find.byKey(const ValueKey('play-check')));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 150));
      expect(find.byKey(const ValueKey('cell-error')), findsNothing);
      await tester.pumpAndSettle();
    });
  });

  group('나갈 때 확인', () {
    testWidgets('입력한 글자가 있으면 묻고, 계속 풀기를 누르면 그대로다', (tester) async {
      await openPlay(tester);
      await type(tester, 'BRA');
      await tester.tap(find.byKey(const ValueKey('play-close')));
      await tester.pumpAndSettle();
      expect(find.text('그만 풀까요?'), findsOneWidget);
      expect(find.textContaining('확인하지 않은 글자는 사라져요'), findsOneWidget);
      expect(find.textContaining('맞힌 단어와 받은 힌트는 저장돼요'), findsOneWidget);
      await tester.tap(find.text('계속 풀기'));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('play-close')), findsOneWidget);
    });

    testWidgets('나가기를 누르면 나간다', (tester) async {
      await openPlay(tester);
      await type(tester, 'BRA');
      await tester.tap(find.byKey(const ValueKey('play-close')));
      await tester.pumpAndSettle();
      await tester.tap(find.text('나가기'));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('play-close')), findsNothing);
    });

    testWidgets('안드로이드 뒤로 가기도 먼저 묻는다', (tester) async {
      await openPlay(tester);
      await type(tester, 'BRA');
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(find.text('그만 풀까요?'), findsOneWidget);
    });

    testWidgets('맞힌 단어만 있으면 글자가 사라진다는 말은 하지 않는다', (tester) async {
      await openPlay(tester);
      await type(tester, 'BRANCH');
      await tapCheck(tester);
      await tester.tap(find.byKey(const ValueKey('play-close')));
      await tester.pumpAndSettle();
      expect(find.text('그만 풀까요?'), findsOneWidget);
      expect(find.textContaining('확인하지 않은 글자는 사라져요'), findsNothing);
    });

    testWidgets('아무것도 입력하지 않았으면 묻지 않고 나간다', (tester) async {
      await openPlay(tester);
      await tester.tap(find.byKey(const ValueKey('play-close')));
      await tester.pumpAndSettle();
      expect(find.text('그만 풀까요?'), findsNothing);
      expect(find.byKey(const ValueKey('play-close')), findsNothing);
    });
  });

  group('퍼즐 목록의 풀이 상태', () {
    test('attempts 행을 퍼즐별로 묶는다', () {
      final now = DateTime.utc(2026, 11, 30, 12);
      final p = PuzzleProgress.fromRows([
        {'puzzle_id': 'beg-001', 'status': 'finished', 'score': 1200, 'total_count': 19},
        {'puzzle_id': 'beg-001', 'status': 'finished', 'score': 1500, 'total_count': 19},
        {'puzzle_id': 'beg-002', 'status': 'in_progress', 'started_at': '2026-11-30T10:00:00Z'},
        {'puzzle_id': 'beg-003', 'status': 'in_progress', 'started_at': '2026-11-29T10:00:00Z'}, // 24시간 지남
        {'puzzle_id': 'beg-004', 'status': 'abandoned', 'score': 300, 'total_count': 19},
        {'puzzle_id': 'mid-001', 'status': 'finished', 'score': 900, 'total_count': 28},
        {'puzzle_id': 'mid-001', 'status': 'in_progress', 'started_at': '2026-11-30T11:00:00Z'},
      ], now: now);
      expect((p['beg-001']!.status, p['beg-001']!.bestScore, p['beg-001']!.maxScore), (PuzzleStatus.finished, 1500, 1900));
      expect(p['beg-002']!.status, PuzzleStatus.inProgress);
      expect(p.containsKey('beg-003'), isFalse);
      expect(p.containsKey('beg-004'), isFalse);
      // 다시 푸는 중이면 푸는 중으로 보이되, 지난 최고 점수는 남는다.
      expect((p['mid-001']!.status, p['mid-001']!.bestScore), (PuzzleStatus.inProgress, 900));
    });

    testWidgets('완료·푸는 중·시작 전을 카드에 보여 준다', (tester) async {
      final puzzles = FakePuzzleRepository();
      final attempts = FakeAttemptRepository(puzzles);
      final done = await attempts.start('beg-001');
      await attempts.finish(done.attemptId);
      await attempts.start('beg-002');
      await openPuzzleTab(tester, puzzles, attempts: attempts);

      Finder status(String id) => find.byKey(ValueKey('status-$id'));
      expect(find.descendant(of: status('beg-001'), matching: find.text('완료')), findsOneWidget);
      expect(find.descendant(of: status('beg-002'), matching: find.text('푸는 중')), findsOneWidget);
      expect(find.descendant(of: status('mid-001'), matching: find.text('시작 전')), findsOneWidget);
      expect(find.text('최고 0점'), findsOneWidget);
      expect(find.byType(PuzzleCard), findsWidgets);
      // 최고 점수가 없는 카드도 셋째 줄을 두어 모든 카드 높이가 같다
      expect(find.byKey(const ValueKey('best-beg-002')), findsOneWidget);
      final heights = {
        for (final c in tester.widgetList<PuzzleCard>(find.byType(PuzzleCard)))
          tester.getSize(find.byWidget(c)).height.roundToDouble(),
      };
      expect(heights, hasLength(1));
    });
  });
}
