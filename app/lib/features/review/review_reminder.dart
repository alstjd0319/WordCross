import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../auth/auth_providers.dart';
import '../play/attempt_repository.dart';
import 'study.dart';
import 'study_providers.dart';

/// 복습 알림 (5주차, 기획서 4장: 하루 1회 이하, 사용자가 정한 시간에 로컬 알림).
///
/// 예약은 늘 한 개만 둔다. 앱을 열 때, 제출·복습으로 오답 노트가 바뀔 때, 알림 설정을 바꿀 때 다시 계산한다.
/// 알림 시각에 복습할 단어가 있을 때만 알린다: 지금 복습할 단어가 있으면 다음 알림 시간,
/// 없으면 가장 이른 복습일이 지난 뒤의 첫 알림 시간.
DateTime? nextReminderAt({
  required NotifySettings settings,
  required DateTime now,
  required int dueCount,
  DateTime? nextReviewAt,
}) {
  if (!settings.enabled) return null;
  DateTime at(DateTime day, [int plusDays = 0]) => DateTime(day.year, day.month, day.day + plusDays, settings.hour, settings.minute);
  var first = at(now);
  if (!first.isAfter(now)) first = at(now, 1);
  if (dueCount > 0) return first;
  if (nextReviewAt == null) return null;
  final review = nextReviewAt.toLocal();
  var candidate = at(review);
  if (candidate.isBefore(review)) candidate = at(review, 1);
  return candidate.isBefore(first) ? first : candidate;
}

/// 알림 문구. 오늘 알림이고 지금 복습할 단어 수를 알면 그 수를 넣는다.
String reminderBody({required DateTime at, required DateTime now, required int dueCount}) {
  final sameDay = at.year == now.year && at.month == now.month && at.day == now.day;
  return sameDay && dueCount > 0 ? '오늘 복습할 단어가 $dueCount개 있어요. 복습 카드로 다시 만나 봐요.' : '복습할 단어가 기다리고 있어요. 복습 카드로 다시 만나 봐요.';
}

/// 기기 알림 예약. main 에서 실제 구현(flutter_local_notifications)으로 덮어쓴다. 테스트·기본값은 아무것도 하지 않는다.
abstract interface class ReminderScheduler {
  /// 예약을 [at]으로 바꾼다. null 이면 예약을 지운다.
  Future<void> schedule(DateTime? at, {String title, String body});

  /// 알림을 눌러 앱을 열었을 때 알린다 (앱이 꺼져 있다 켜진 경우 포함).
  Stream<void> get taps;

  /// 기기 알림이 허용돼 있는지. 묻지 않고 확인만 한다. 알 수 없으면 true.
  Future<bool> notificationsAllowed();

  /// 기기 알림 권한을 묻는다 (Android 13 이상은 시스템 창). 허용됐으면 true.
  /// 앱을 켤 때가 아니라 사용자가 알림과 관련된 일을 할 때만 부른다 (12/07: 켜자마자 설명 없이 묻던 것을 고침).
  Future<bool> requestPermission();
}

class NoReminderScheduler implements ReminderScheduler {
  const NoReminderScheduler();

  @override
  Future<void> schedule(DateTime? at, {String title = '', String body = ''}) async {}

  @override
  Stream<void> get taps => const Stream.empty();

  @override
  Future<bool> notificationsAllowed() async => true;

  @override
  Future<bool> requestPermission() async => true;
}

final reminderSchedulerProvider = Provider<ReminderScheduler>((ref) => const NoReminderScheduler());

/// 기기 알림이 허용돼 있는지 (마이페이지에서 꺼져 있으면 안내). 권한을 물은 뒤 다시 받는다.
final notificationsAllowedProvider = FutureProvider<bool>((ref) => ref.watch(reminderSchedulerProvider).notificationsAllowed());

/// 이번 실행에서 알림 권한 안내 창을 이미 보였는지. 같은 실행 중에는 다시 묻지 않는다.
class ReminderPromptShown extends Notifier<bool> {
  @override
  bool build() => false;

  void mark() => state = true;
}

final reminderPromptShownProvider = NotifierProvider<ReminderPromptShown, bool>(ReminderPromptShown.new);

/// 지금 예약한 복습 알림 시각 (없으면 null). 하단 메뉴 화면이 watch 해서 로그인한 동안 늘 최신으로 둔다.
final reviewReminderProvider = FutureProvider<DateTime?>(
  (ref) async {
    final scheduler = ref.watch(reminderSchedulerProvider);
    final userId = await ref.watch(currentUserProvider.selectAsync((u) => u?.id));
    if (userId == null) {
      await scheduler.schedule(null);
      return null;
    }
    final settings = await ref.watch(notifySettingsProvider.future);
    if (!settings.enabled) {
      await scheduler.schedule(null);
      return null;
    }
    final deck = await ref.watch(studyRepositoryProvider).reviewCards(limit: 1);
    final now = DateTime.now();
    final at = nextReminderAt(settings: settings, now: now, dueCount: deck.dueCount, nextReviewAt: deck.nextReviewAt);
    await scheduler.schedule(
      at,
      title: 'WordCross 복습 시간이에요',
      body: at == null ? '' : reminderBody(at: at, now: now, dueCount: deck.dueCount),
    );
    return at;
  },
  // 실패하면(연결 끊김 등) 지금 예약을 그대로 두고, 다음에 앱을 열거나 오답 노트가 바뀔 때 다시 계산한다.
  retry: (count, error) => error is AttemptFailure || count >= 2 ? null : const Duration(seconds: 2),
);
