import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../shared/widgets.dart';
import 'review_reminder.dart';
import 'study_providers.dart';

/// 오답 노트에 단어가 처음 들어간 때(제출 뒤 결과 화면) 부른다.
/// 복습 알림이 켜져 있는데 기기 알림이 막혀 있으면, 왜 필요한지 먼저 설명하고 받겠다고 할 때만 시스템 권한 창을 띄운다.
/// 이번 실행에서 한 번만 묻는다.
Future<void> offerReminderPermission(BuildContext context, WidgetRef ref) async {
  if (ref.read(reminderPromptShownProvider)) return;
  final settings = ref.read(notifySettingsProvider).value;
  if (settings == null || !settings.enabled) return;
  final scheduler = ref.read(reminderSchedulerProvider);
  if (await scheduler.notificationsAllowed()) return;
  ref.read(reminderPromptShownProvider.notifier).mark();
  if (!context.mounted) return;
  final yes = await showV3Dialog<bool>(
    context,
    title: '복습 알림을 받을까요?',
    message: '틀린 단어는 복습할 날이 되면\n${settings.timeLabel}에 하루 한 번 알려 드려요.\n마이페이지에서 언제든 끄거나 시간을 바꿀 수 있어요.',
    cancelLabel: '나중에',
    confirmLabel: '알림 받기',
    confirmValue: true,
  );
  if (yes != true) return;
  await scheduler.requestPermission();
  ref.invalidate(notificationsAllowedProvider);
}

/// 마이페이지에서 알림을 켜거나 시간을 바꿀 때: 기기 알림이 막혀 있으면 시스템 권한 창을 띄운다.
/// 그래도 막혀 있으면(두 번 거절해 다시 물을 수 없음) 휴대폰 설정에서 켜라고 알린다.
Future<void> ensureReminderPermission(BuildContext context, WidgetRef ref) async {
  final scheduler = ref.read(reminderSchedulerProvider);
  final messenger = ScaffoldMessenger.of(context);
  // 휴대폰 설정에서 켜고 돌아온 경우도 있으니, 이미 허용됐어도 상태를 다시 읽는다.
  if (await scheduler.notificationsAllowed()) return ref.invalidate(notificationsAllowedProvider);
  final ok = await scheduler.requestPermission();
  ref.invalidate(notificationsAllowedProvider);
  if (ok) return;
  messenger
    ..hideCurrentSnackBar()
    ..showSnackBar(const SnackBar(content: Text('휴대폰 설정 › 앱 › WordCross › 알림에서 알림을 켜 주세요.')));
}
