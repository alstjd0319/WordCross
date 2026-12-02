// 민성 님 수정 요청: 퍼즐 풀이 단어 선택·강조 (docs/changes/word-selection.md).
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:wordcross/app/theme.dart';
import 'package:wordcross/features/play/widgets/grid_spotlight.dart';
import 'package:wordcross/features/play/widgets/hint_bubble.dart';
import 'package:wordcross/features/play/widgets/letter_keyboard.dart';
import 'package:wordcross/features/play/widgets/puzzle_grid.dart';
import 'package:wordcross/features/play/widgets/zoomable_grid.dart';

import 'check_submit_test.dart' show cell, cellColor, cellText, openPlay, type;
import 'feedback_week3_test.dart' show cellsRect, expectRect, holeOf;

Rect? hole(WidgetTester tester) => tester.widget<GridSpotlight>(find.byType(GridSpotlight)).hole;
bool bubbleShown() => find.byKey(HintBubble.bodyKey).evaluate().isNotEmpty;

/// 단어를 고른 상태인지: 스포트라이트 구멍과 힌트 말풍선이 함께 있다.
void expectSelected(WidgetTester tester, bool selected) {
  expect(hole(tester) != null, selected, reason: '스포트라이트');
  expect(bubbleShown(), selected, reason: '힌트 말풍선');
}

/// 아래 버튼을 누를 수 있는지.
bool enabled(WidgetTester tester, String key) =>
    tester.widget<InkWell>(find.descendant(of: find.byKey(ValueKey(key)), matching: find.byType(InkWell))).onTap != null;

/// 격자 밖 빈 자리 (왼쪽이나 위쪽 여백)를 누른다.
Future<void> tapBlank(WidgetTester tester) async {
  final blank = tester.getRect(find.byKey(const ValueKey('grid-blank')));
  final grid = tester.getRect(find.byType(PuzzleGrid));
  final spot = grid.left - blank.left > 6 ? Offset(blank.left + 3, grid.center.dy) : Offset(grid.center.dx, blank.top + 3);
  await tester.tapAt(spot);
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('퍼즐을 열면 아무 단어도 고르지 않았고, 모든 칸이 흰 바탕이다', (tester) async {
    await openPlay(tester, select: false);
    expectSelected(tester, false);
    for (final (r, c) in [(0, 0), (0, 1), (0, 3), (1, 0), (2, 2)]) {
      expect(cellColor(tester, r, c), V3Colors.paper, reason: '($r, $c)');
    }
  });

  testWidgets('칸을 누르면 그 단어만 밝아지고 나머지는 어두워지며 말풍선이 뜬다', (tester) async {
    await openPlay(tester, select: false);
    await tester.tap(cell(0, 7));
    await tester.pumpAndSettle();
    expectSelected(tester, true);
    expectRect(holeOf(tester), cellsRect(tester, (0, 7), (0, 10)));
    expect(cellColor(tester, 0, 7), V3Colors.butter);
    expect(cellColor(tester, 0, 8), V3Colors.apricot);
    expect(cellColor(tester, 0, 0), V3Colors.paper);
  });

  testWidgets('빈 곳을 누르면 선택이 풀려 흰 칸으로 돌아가고 말풍선이 닫힌다', (tester) async {
    await openPlay(tester);
    expectSelected(tester, true);
    await tapBlank(tester);
    expectSelected(tester, false);
    expect(cellColor(tester, 0, 0), V3Colors.paper);
    expect(cellColor(tester, 0, 1), V3Colors.paper);

    // 다시 고르면 말풍선이 다시 뜬다.
    await tester.tap(cell(0, 0));
    await tester.pumpAndSettle();
    expectSelected(tester, true);
  });

  testWidgets('검은 칸을 눌러도 선택이 풀린다', (tester) async {
    await openPlay(tester);
    await tester.tap(cell(0, 6)); // 검은 칸
    await tester.pumpAndSettle();
    expectSelected(tester, false);
  });

  testWidgets('키보드·아래 버튼·이전/다음·확대 버튼은 선택을 풀지 않는다', (tester) async {
    await openPlay(tester);
    await tester.tap(find.byKey(LetterKeyboard.letterKey('B')));
    await tester.pumpAndSettle();
    expectSelected(tester, true);
    await tester.tap(find.byKey(LetterKeyboard.backspaceKey));
    await tester.pumpAndSettle();
    expectSelected(tester, true);
    for (final key in ['clue-next', 'clue-prev']) {
      await tester.tap(find.byKey(ValueKey(key)));
      await tester.pumpAndSettle();
      expectSelected(tester, true);
    }
    await tester.tap(find.byKey(ZoomableGrid.zoomButtonKey));
    await tester.pumpAndSettle();
    expect(hole(tester), isNotNull);
    await tester.tap(find.byKey(ZoomableGrid.zoomButtonKey));
    await tester.pumpAndSettle();
    // 누를 수 없는 확인 버튼을 눌러도, 그 옆을 눌러도 풀리지 않는다.
    await tester.tap(find.byKey(const ValueKey('play-check')));
    await tester.pumpAndSettle();
    expect(hole(tester), isNotNull);
  });

  testWidgets('선택이 없으면 확인·글자 힌트·정답 공개를 누를 수 없다', (tester) async {
    await openPlay(tester);
    await type(tester, 'BRANCH');
    await tester.pumpAndSettle();
    expect([for (final k in ['play-check', 'play-hint', 'play-reveal']) enabled(tester, k)], [true, true, true]);
    await tapBlank(tester);
    expect([for (final k in ['play-check', 'play-hint', 'play-reveal']) enabled(tester, k)], [false, false, false]);
  });

  testWidgets('선택 없이 글자를 치면 처음에는 1가로가 골라지고 글자가 들어간다', (tester) async {
    await openPlay(tester, select: false);
    await type(tester, 'B');
    await tester.pumpAndSettle();
    expectSelected(tester, true);
    expectRect(holeOf(tester), cellsRect(tester, (0, 0), (0, 5)));
    expect(cellText(0, 0, 'B'), findsOneWidget);
  });

  testWidgets('선택을 풀고 글자를 치면 마지막으로 골랐던 단어가 다시 골라진다', (tester) async {
    await openPlay(tester, select: false);
    await tester.tap(cell(0, 7));
    await tester.pumpAndSettle();
    await tapBlank(tester);
    expectSelected(tester, false);
    await type(tester, 'Q');
    await tester.pumpAndSettle();
    expectSelected(tester, true);
    expectRect(holeOf(tester), cellsRect(tester, (0, 7), (0, 10)));
    expect(cellText(0, 7, 'Q'), findsOneWidget);
  });
}
