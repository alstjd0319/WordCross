import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:wordcross/features/review/local_reminder_scheduler.dart';

/// 12/08: iOS 에서 알림 권한을 늘 "허용"으로 봐서 권한 창을 한 번도 띄우지 않았고, 예약한 복습 알림이 뜨지 않았다.
/// iOS 는 플러그인의 checkPermissions 로 실제 권한을 읽어야 한다.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const channel = MethodChannel('dexterous.com/flutter/local_notifications');
  final messenger = TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;

  late bool authorized;
  late List<String> calls;

  setUp(() {
    debugDefaultTargetPlatformOverride = TargetPlatform.iOS;
    FlutterLocalNotificationsPlatform.instance = IOSFlutterLocalNotificationsPlugin();
    authorized = false;
    calls = [];
    messenger.setMockMethodCallHandler(channel, (call) async {
      calls.add(call.method);
      switch (call.method) {
        case 'initialize':
          return true;
        case 'checkPermissions':
          return <String, bool>{
            'isEnabled': authorized,
            'isSoundEnabled': authorized,
            'isAlertEnabled': authorized,
            'isBadgeEnabled': false,
            'isProvisionalEnabled': false,
            'isCriticalEnabled': false,
            'isProvidesAppNotificationSettingsEnabled': false,
            'isCarPlayEnabled': false,
          };
        case 'requestPermissions':
          authorized = true;
          return true;
      }
      return null;
    });
  });

  tearDown(() {
    messenger.setMockMethodCallHandler(channel, null);
    debugDefaultTargetPlatformOverride = null;
  });

  test('iOS: 아직 허용하지 않았으면 허용 안 됨으로 본다 (그래야 권한 창을 띄운다)', () async {
    final scheduler = LocalReminderScheduler();
    expect(await scheduler.notificationsAllowed(), isFalse);
    expect(calls, contains('checkPermissions'));
  });

  test('iOS: 권한을 받은 뒤에는 허용됨', () async {
    final scheduler = LocalReminderScheduler();
    expect(await scheduler.requestPermission(), isTrue);
    expect(await scheduler.notificationsAllowed(), isTrue);
  });
}
