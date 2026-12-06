import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../auth/auth_providers.dart';
import '../play/attempt_repository.dart';
import '../play/fake_attempt_repository.dart';
import '../play/play_providers.dart';
import 'fake_study_repository.dart';
import 'review_reminder.dart';
import 'study.dart';
import 'study_repository.dart';

/// main(또는 테스트)에서 실제 구현으로 덮어쓴다. 덮어쓰지 않았고 풀이 저장소가 로컬용이면 로컬 학습 저장소를 쓴다.
final studyRepositoryProvider = Provider<StudyRepository>((ref) {
  final attempts = ref.watch(attemptRepositoryProvider);
  if (attempts is FakeAttemptRepository) return FakeStudyRepository(attempts, ref.watch(puzzleRepositoryProvider));
  throw UnimplementedError('studyRepositoryProvider를 main에서 override 해야 합니다.');
});

/// 실패한 provider 를 Riverpod 이 저절로 다시 부르지 않게 한다. 화면에 "다시 시도" 버튼이 있다.
Duration? _noRetry(int retryCount, Object error) => error is AttemptFailure || retryCount >= 3 ? null : const Duration(milliseconds: 300);

/// 오늘 복습할 카드. 복습 화면을 열 때 받고, 떠나면 버린다.
final reviewDeckProvider = FutureProvider.autoDispose<ReviewDeck>(
  (ref) => ref.watch(studyRepositoryProvider).reviewCards(),
  retry: _noRetry,
);

/// 마이페이지 통계. 제출하거나 복습하면 다시 받는다.
final myStatsProvider = FutureProvider<MyStats>(
  (ref) async {
    final userId = await ref.watch(currentUserProvider.selectAsync((u) => u?.id));
    if (userId == null) return const MyStats();
    return ref.watch(studyRepositoryProvider).myStats();
  },
  retry: _noRetry,
);

/// 복습 알림 설정 (`profiles`). 바꾸면 바로 저장한다.
final notifySettingsProvider = AsyncNotifierProvider<NotifySettingsNotifier, NotifySettings>(NotifySettingsNotifier.new);

class NotifySettingsNotifier extends AsyncNotifier<NotifySettings> {
  @override
  Future<NotifySettings> build() async {
    final userId = await ref.watch(currentUserProvider.selectAsync((u) => u?.id));
    if (userId == null) return const NotifySettings();
    return ref.watch(studyRepositoryProvider).notifySettings();
  }

  /// 저장한다. 실패하면 이전 값으로 되돌리고 [AttemptFailure]를 던진다.
  Future<void> save(NotifySettings next) async {
    final before = state.value ?? const NotifySettings();
    state = AsyncData(next);
    try {
      await ref.read(studyRepositoryProvider).saveNotifySettings(next);
    } on AttemptFailure {
      state = AsyncData(before);
      rethrow;
    }
  }
}

/// 복습하거나 제출해 오답 노트·통계가 바뀜: 오답 노트, 통계, 홈 값을 다시 받게 한다.
void invalidateStudy(Ref ref) {
  ref.invalidate(wrongWordsProvider);
  ref.invalidate(myStatsProvider);
  ref.invalidate(reviewReminderProvider);
}
