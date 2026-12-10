import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:wordcross/app/app.dart';
import 'package:wordcross/features/auth/auth_providers.dart';
import 'package:wordcross/features/auth/fake_auth_repository.dart';
import 'package:wordcross/features/play/attempt.dart';
import 'package:wordcross/features/play/fake_attempt_repository.dart';
import 'package:wordcross/features/play/fake_puzzle_repository.dart';
import 'package:wordcross/features/play/play_providers.dart';
import 'package:wordcross/features/puzzles/puzzle_detail_screen.dart';

import 'fixtures/test_puzzles.dart';

/// 교수님 12/08 피드백: 다 풀지 않고 두면 초기화된다는 것을 미리 알린다.
void main() {
  const general = '시작하고 24시간이 지나면 처음부터 다시 풀어요';
  final started = DateTime.utc(2026, 12, 10, 9);

  String notice(Duration passed) {
    final now = started.add(passed);
    final record = AttemptRecord.fromRow(
      {'puzzle_id': 'beg-001', 'status': 'in_progress', 'started_at': started.toIso8601String()},
    );
    final progress = PuzzleProgress.fromRecords([record], now: now)['beg-001'] ?? PuzzleProgress.none;
    return expiryNotice(progress, now);
  }

  test('푸는 중이면 남은 시간을 내림해서 알리고, 지났으면 일반 안내로 돌아간다', () {
    expect(expiryNotice(PuzzleProgress.none, started), general);
    expect(notice(const Duration(minutes: 1)), '23시간 안에 끝내지 않으면 처음부터 다시 풀어요');
    expect(notice(const Duration(hours: 23)), '1시간 안에 끝내지 않으면 처음부터 다시 풀어요');
    expect(notice(const Duration(hours: 23, minutes: 30)), '30분 안에 끝내지 않으면 처음부터 다시 풀어요');
    expect(notice(const Duration(hours: 23, minutes: 59, seconds: 30)), general);
    expect(notice(const Duration(hours: 24)), general);
  });

  testWidgets('작은 화면에서도 시작 전에 안내가 보이고, 나갈 때도 24시간을 알려 준다', (tester) async {
    tester.view.physicalSize = const Size(320, 568);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final puzzles = FakePuzzleRepository(puzzles: testPuzzles);
    final auth = FakeAuthRepository();
    addTearDown(auth.dispose);
    await auth.signUp(email: 'user@example.com', password: 'password1', nickname: '민성');
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          authRepositoryProvider.overrideWithValue(auth),
          puzzleRepositoryProvider.overrideWithValue(puzzles),
          attemptRepositoryProvider.overrideWithValue(FakeAttemptRepository(puzzles)),
        ],
        child: const WordCrossApp(),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('퍼즐').last);
    await tester.pumpAndSettle();
    await tester.tap(find.text('초급 #001'));
    await tester.pumpAndSettle();
    expect(find.text(general).hitTestable(), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('detail-start')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('key-A')));
    await tester.pumpAndSettle();
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(find.textContaining('시작하고 24시간 안에 이어 풀 수 있어요.'), findsOneWidget);
    expect(tester.takeException(), isNull);

    await tester.tap(find.text('나가기'));
    await tester.pumpAndSettle();
    expect(find.text('이어 풀기'), findsOneWidget);
    expect(find.text('23시간 안에 끝내지 않으면 처음부터 다시 풀어요').hitTestable(), findsOneWidget);
  });
}
