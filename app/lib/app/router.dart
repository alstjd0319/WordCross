import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../features/auth/auth_providers.dart';
import '../features/auth/login_screen.dart';
import '../features/auth/signup_screen.dart';
import '../features/home/home_screen.dart';
import '../features/my_page/my_page_screen.dart';
import '../features/play/play_screen.dart';
import '../features/play/puzzle.dart';
import '../features/play/result_screen.dart';
import '../features/puzzles/puzzle_detail_screen.dart';
import '../features/puzzles/puzzle_list_screen.dart';
import '../features/review/review_screen.dart';
import '../features/wrong_notes/wrong_notes_screen.dart';
import 'main_shell.dart';

abstract final class Routes {
  static const login = '/login';
  static const signup = '/signup';
  static const home = '/home';
  static const puzzles = '/puzzles';

  /// 난이도로 거른 퍼즐 목록.
  static String puzzlesOf(String level) => '$puzzles?level=$level';
  static const wrongNotes = '/wrong-notes';
  static const myPage = '/my';

  /// 퍼즐 상세. 하단 메뉴를 숨기려고 root navigator에 올린다.
  static String puzzleDetailPath(String puzzleId) => '$puzzles/${Uri.encodeComponent(puzzleId)}';

  /// 퍼즐 풀이. 하단 메뉴를 숨기려고 root navigator에 올린다.
  static const play = '/play/:puzzleId';
  static String playPath(String puzzleId) => '/play/${Uri.encodeComponent(puzzleId)}';

  /// 결과. 제출 직후 [ResultArgs]를 extra로 넘긴다. 하단 메뉴 없음.
  static const result = '/result/:puzzleId';
  static String resultPath(String puzzleId) => '/result/${Uri.encodeComponent(puzzleId)}';

  /// 복습 카드 (5주차). 하단 메뉴를 숨기려고 root navigator에 올린다.
  static const review = '/review';
}

/// 인증 메일 링크로 들어온 주소인지. 스킴이 붙은 전체 주소와 경로만 온 경우를 모두 본다.
bool isAuthCallback(Uri uri) => uri.host == 'login-callback' || uri.path.startsWith('/login-callback');

/// 인증 상태가 바뀌면 GoRouter가 redirect를 다시 계산하게 한다.
class _AuthRefresh extends ChangeNotifier {
  _AuthRefresh(Stream<Object?> stream) {
    _sub = stream.listen((_) => notifyListeners());
  }

  late final StreamSubscription<Object?> _sub;

  @override
  void dispose() {
    _sub.cancel();
    super.dispose();
  }
}

final routerProvider = Provider<GoRouter>((ref) {
  final auth = ref.watch(authRepositoryProvider);
  final refresh = _AuthRefresh(auth.authStateChanges());
  final rootKey = GlobalKey<NavigatorState>(debugLabel: 'root');

  final router = GoRouter(
    navigatorKey: rootKey,
    initialLocation: Routes.home,
    refreshListenable: refresh,
    redirect: (context, state) {
      final loggedIn = auth.currentUser != null;
      // 인증 메일 링크(com.wordcross.wordcross://login-callback?code=...)로 앱이 열린 경우.
      // code 처리는 supabase_flutter 가 따로 하므로, 화면은 로그인 상태에 맞는 곳으로 보낸다.
      // 처리가 끝나 로그인되면 refreshListenable 이 다시 홈으로 보낸다.
      if (isAuthCallback(state.uri)) return loggedIn ? Routes.home : Routes.login;
      final loc = state.matchedLocation;
      final onAuthPage = loc == Routes.login || loc == Routes.signup;
      if (!loggedIn) return onAuthPage ? null : Routes.login;
      if (onAuthPage) return Routes.home;
      return null;
    },
    routes: [
      GoRoute(path: Routes.login, builder: (context, state) => const LoginScreen()),
      GoRoute(path: Routes.signup, builder: (context, state) => const SignUpScreen()),
      // 하단 메뉴 4개 탭. 탭마다 화면 상태(스크롤 위치 등)를 따로 유지한다.
      // 퍼즐 풀이·결과·복습 카드는 rootKey에 올려 메뉴를 숨긴다.
      GoRoute(
        path: Routes.play,
        parentNavigatorKey: rootKey,
        builder: (context, state) => PlayScreen(puzzleId: state.pathParameters['puzzleId']!),
      ),
      GoRoute(
        path: Routes.result,
        parentNavigatorKey: rootKey,
        // 결과 값은 제출할 때만 있다. 주소로만 들어오면(앱 재시작 등) 퍼즐 목록으로 보낸다.
        redirect: (context, state) => state.extra is ResultArgs ? null : Routes.puzzles,
        builder: (context, state) => ResultScreen(args: state.extra! as ResultArgs),
      ),
      GoRoute(path: Routes.review, parentNavigatorKey: rootKey, builder: (context, state) => const ReviewScreen()),
      StatefulShellRoute.indexedStack(
        builder: (context, state, shell) => MainShell(shell: shell),
        branches: [
          StatefulShellBranch(routes: [GoRoute(path: Routes.home, builder: (context, state) => const HomeScreen())]),
          StatefulShellBranch(routes: [
            GoRoute(
              path: Routes.puzzles,
              // ?level=beginner 처럼 오면 그 난이도로 거른 채 연다 (홈의 난이도별 시작).
              builder: (context, state) => PuzzleListScreen(level: PuzzleLevel.parse(state.uri.queryParameters['level'] ?? '')),
              routes: [
                // 퍼즐 상세 (/puzzles/:puzzleId). 화면 흐름도에서 "메뉴 숨김"이라 root navigator에 올린다.
                GoRoute(
                  path: ':puzzleId',
                  parentNavigatorKey: rootKey,
                  builder: (context, state) => PuzzleDetailScreen(puzzleId: state.pathParameters['puzzleId']!),
                ),
              ],
            ),
          ]),
          StatefulShellBranch(routes: [GoRoute(path: Routes.wrongNotes, builder: (context, state) => const WrongNotesScreen())]),
          StatefulShellBranch(routes: [GoRoute(path: Routes.myPage, builder: (context, state) => const MyPageScreen())]),
        ],
      ),
    ],
  );

  ref.onDispose(() {
    router.dispose();
    refresh.dispose();
  });
  return router;
});
