import 'dart:async';
import 'dart:ui' show Color;

import 'package:flutter/foundation.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:flutter_timezone/flutter_timezone.dart';
import 'package:timezone/data/latest.dart' as tzdata;
import 'package:timezone/timezone.dart' as tz;

import 'review_reminder.dart';

/// 실제 기기 알림 (flutter_local_notifications). 예약할 때는 권한을 묻지 않는다.
/// Android 13 이상의 알림 권한은 [requestPermission]을 부르는 곳(제출 뒤 안내 창, 마이페이지 알림 설정)에서만 묻는다.
///
/// 정확한 시각 권한(exact alarm)이 필요 없는 "대략 그 시각" 방식으로 예약한다. 복습 알림은 몇 분 늦어도 괜찮고,
/// 정확한 시각 권한은 스토어 심사 대상이라서다.
class LocalReminderScheduler implements ReminderScheduler {
  final _plugin = FlutterLocalNotificationsPlugin();
  final _taps = StreamController<void>.broadcast();
  Future<void>? _ready;

  static const _id = 1;

  @override
  Stream<void> get taps => _taps.stream;

  Future<void> _init() => _ready ??= () async {
        tzdata.initializeTimeZones();
        try {
          tz.setLocalLocation(tz.getLocation((await FlutterTimezone.getLocalTimezone()).identifier));
        } catch (e) {
          // 시간대를 모르면 UTC 로 둔다 (알림 시각이 어긋날 수 있음).
          debugPrint('복습 알림: 기기 시간대를 읽지 못했어요 ($e)');
        }
        await _plugin.initialize(
          settings: const InitializationSettings(
            // 알림 작은 아이콘: 흰색 십자 실루엣 (색 있는 앱 아이콘은 상태 표시줄에서 회색 네모로 보인다)
            android: AndroidInitializationSettings('@drawable/ic_stat_wordcross'),
            iOS: DarwinInitializationSettings(
              requestAlertPermission: false,
              requestBadgePermission: false,
              requestSoundPermission: false,
            ),
          ),
          onDidReceiveNotificationResponse: (_) => _taps.add(null),
        );
        // 알림을 눌러 꺼져 있던 앱이 켜졌으면, 화면이 준비된 뒤 오답 노트로 가도록 알린다.
        final launch = await _plugin.getNotificationAppLaunchDetails();
        if (launch?.didNotificationLaunchApp ?? false) Timer(const Duration(milliseconds: 300), () => _taps.add(null));
      }();

  /// 앱을 켤 때 부른다 (알림을 눌러 켜졌는지 알아내려고).
  Future<void> start() => _init();

  AndroidFlutterLocalNotificationsPlugin? get _android =>
      _plugin.resolvePlatformSpecificImplementation<AndroidFlutterLocalNotificationsPlugin>();

  IOSFlutterLocalNotificationsPlugin? get _ios =>
      _plugin.resolvePlatformSpecificImplementation<IOSFlutterLocalNotificationsPlugin>();

  @override
  Future<bool> notificationsAllowed() async {
    try {
      await _init();
      final android = _android;
      if (android != null) return await android.areNotificationsEnabled() ?? true;
      // iOS: 아직 묻지 않았거나(notDetermined) 거절했으면 false. 12/08: 예전엔 iOS를 늘 허용으로 봐서
      // 권한 창을 한 번도 띄우지 않았고, 그래서 예약한 알림이 하나도 뜨지 않았다.
      final ios = _ios;
      if (ios != null) return (await ios.checkPermissions())?.isEnabled ?? true;
      return true;
    } catch (_) {
      return true;
    }
  }

  @override
  Future<bool> requestPermission() async {
    try {
      await _init();
      final android = _android;
      if (android != null) return await android.requestNotificationsPermission() ?? false;
      final ios = _ios;
      if (ios != null) return await ios.requestPermissions(alert: true, badge: false, sound: true) ?? false;
      return true;
    } catch (_) {
      return false;
    }
  }

  @override
  Future<void> schedule(DateTime? at, {String title = '', String body = ''}) async {
    try {
      await _init();
      await _plugin.cancel(id: _id);
      if (at == null) return;
      // 권한이 없어도 예약은 둔다. 나중에 허용하면 그대로 뜬다.
      await _plugin.zonedSchedule(
        id: _id,
        scheduledDate: tz.TZDateTime.from(at, tz.local),
        notificationDetails: const NotificationDetails(
          android: AndroidNotificationDetails(
            'review_reminder',
            '복습 알림',
            channelDescription: '복습할 단어가 있으면 하루 한 번 정한 시간에 알려 줘요.',
            icon: 'ic_stat_wordcross',
            color: Color(0xFFF49D5E), // 알림 아이콘·앱 이름 강조색: v3 피치
          ),
          iOS: DarwinNotificationDetails(),
        ),
        androidScheduleMode: AndroidScheduleMode.inexactAllowWhileIdle,
        // 첫 알림 뒤로 매일 같은 시각에 되풀이 (앱을 열지 않아도 다음 날 다시 부른다)
        matchDateTimeComponents: DateTimeComponents.time,
        title: title,
        body: body,
      );
    } catch (e) {
      // 알림을 못 걸어도 앱은 그대로 쓴다.
      debugPrint('복습 알림을 예약하지 못했어요: $e');
    }
  }
}
