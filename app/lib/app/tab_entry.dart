import 'package:flutter_riverpod/flutter_riverpod.dart';

/// 하단 메뉴 탭 번호. [MainNavBar]의 순서와 같다.
abstract final class MainTab {
  static const home = 0;
  static const puzzles = 1;
  static const wrongNotes = 2;
  static const myPage = 3;
}

/// 하단 메뉴에서 탭을 누를 때마다 바뀌는 값: (누른 탭 번호, 몇 번째 누름인지).
///
/// 탭 화면은 다른 탭에 가 있는 동안에도 상태(스크롤 위치)를 그대로 들고 있으므로,
/// 다시 들어왔을 때 맨 위로 올리고 싶은 화면은 이 값을 듣는다.
class TabEntries extends Notifier<(int, int)> {
  @override
  (int, int) build() => (-1, 0);

  void entered(int tab) => state = (tab, state.$2 + 1);
}

final tabEntriesProvider = NotifierProvider<TabEntries, (int, int)>(TabEntries.new);
