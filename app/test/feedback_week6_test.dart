import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:wordcross/app/app.dart';
import 'package:wordcross/app/theme.dart';
import 'package:wordcross/features/auth/auth_providers.dart';
import 'package:wordcross/features/auth/fake_auth_repository.dart';
import 'package:wordcross/features/auth/last_email.dart';
import 'package:wordcross/features/my_page/my_page_screen.dart';
import 'package:wordcross/features/play/fake_puzzle_repository.dart';
import 'package:wordcross/features/play/play_providers.dart';

import 'fixtures/test_puzzles.dart';

/// 교수님 6주차 피드백 중 서버 없이 고친 것: 마이페이지 스크롤, 이메일 기억, 예시 글자 색, 비밀번호 눈.
class MemoryLastEmail implements LastEmailStore {
  String? email;

  @override
  Future<String?> read() async => email;

  @override
  Future<void> save(String e) async => email = e.trim();

  @override
  Future<void> clear() async => email = null;
}

Future<MemoryLastEmail> pumpApp(WidgetTester tester, {String? savedEmail}) async {
  final auth = FakeAuthRepository();
  addTearDown(auth.dispose);
  final store = MemoryLastEmail()..email = savedEmail;
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        authRepositoryProvider.overrideWithValue(auth),
        puzzleRepositoryProvider.overrideWithValue(FakePuzzleRepository(puzzles: testPuzzles)),
        lastEmailStoreProvider.overrideWithValue(store),
      ],
      child: const WordCrossApp(),
    ),
  );
  await tester.pumpAndSettle();
  return store;
}

Finder field(String label) => find.descendant(
      of: find.ancestor(of: find.text(label), matching: find.byType(Column)).first,
      matching: find.byType(TextFormField),
    );

String fieldText(WidgetTester tester, String label) => tester.widget<TextFormField>(field(label)).controller!.text;

Future<void> signUp(WidgetTester tester) async {
  await tester.tap(find.text('회원가입'));
  await tester.pumpAndSettle();
  await tester.enterText(field('닉네임'), '민성');
  await tester.enterText(field('이메일'), 'user@example.com');
  await tester.enterText(field('비밀번호'), 'password1');
  await tester.enterText(field('비밀번호 확인'), 'password1');
  await tester.tap(find.widgetWithText(FilledButton, '가입하기'));
  await tester.pumpAndSettle();
}

Finder get myPageList => find.descendant(of: find.byType(MyPageScreen), matching: find.byType(Scrollable)).first;

void main() {
  testWidgets('마이페이지에서 내려 둔 스크롤은 다른 탭에 갔다 오면 맨 위로 돌아간다', (tester) async {
    await pumpApp(tester);
    await signUp(tester);

    await tester.tap(find.text('마이페이지').last);
    await tester.pumpAndSettle();
    await tester.scrollUntilVisible(find.text('로그아웃'), 300, scrollable: myPageList);
    await tester.pumpAndSettle();
    expect(tester.state<ScrollableState>(myPageList).position.pixels, greaterThan(0));

    await tester.tap(find.text('홈').last);
    await tester.pumpAndSettle();
    await tester.tap(find.text('마이페이지').last);
    await tester.pumpAndSettle();
    expect(tester.state<ScrollableState>(myPageList).position.pixels, 0);
  });

  testWidgets('로그아웃하면 로그인 화면에 마지막 이메일이 채워져 있다 (비밀번호는 비어 있음)', (tester) async {
    final store = await pumpApp(tester);
    expect(fieldText(tester, '이메일'), isEmpty);

    await signUp(tester);
    expect(store.email, 'user@example.com');

    await tester.tap(find.text('마이페이지').last);
    await tester.pumpAndSettle();
    await tester.scrollUntilVisible(find.text('로그아웃'), 300, scrollable: myPageList);
    await tester.pumpAndSettle();
    await tester.tap(find.text('로그아웃'));
    await tester.pumpAndSettle();

    expect(find.text('십자말풀이로 익히는 토익 단어'), findsOneWidget);
    expect(fieldText(tester, '이메일'), 'user@example.com');
    expect(fieldText(tester, '비밀번호'), isEmpty);
  });

  testWidgets('앱을 새로 열어도 저장해 둔 이메일이 로그인 칸에 들어간다', (tester) async {
    await pumpApp(tester, savedEmail: 'saved@example.com');
    expect(fieldText(tester, '이메일'), 'saved@example.com');
  });

  testWidgets('비밀번호 칸의 눈 버튼으로 글자를 보이고 숨긴다', (tester) async {
    await pumpApp(tester);
    EditableText password() => tester.widget<EditableText>(find.descendant(of: field('비밀번호'), matching: find.byType(EditableText)));

    expect(password().obscureText, isTrue);
    expect(find.byTooltip('비밀번호 보기'), findsOneWidget);
    await tester.tap(find.byTooltip('비밀번호 보기'));
    await tester.pump();
    expect(password().obscureText, isFalse);
    await tester.tap(find.byTooltip('비밀번호 숨기기'));
    await tester.pump();
    expect(password().obscureText, isTrue);

    // 이메일 칸에는 눈 버튼이 없다.
    expect(find.descendant(of: field('이메일'), matching: find.byType(IconButton)), findsNothing);
  });

  test('입력 칸의 예시 글자는 입력한 글자보다 연하다', () {
    final hint = AppTheme.light.inputDecorationTheme.hintStyle!.color!;
    expect(hint.a, lessThan(0.6));
  });
}
