import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:flutter_timezone/flutter_timezone.dart';
import 'package:timezone/data/latest.dart' as tzdata;
import 'package:timezone/timezone.dart' as tz;

import 'review_reminder.dart';

/// 실제 기기 알림 (flutter_local_notifications). Android 13 이상은 처음 예약할 때 알림 권한을 묻는다.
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
            android: AndroidInitializationSettings('@mipmap/ic_launcher'),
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

  @override
  Future<void> schedule(DateTime? at, {String title = '', String body = ''}) async {
    try {
      await _init();
      await _plugin.cancel(id: _id);
      if (at == null) return;
      await _plugin
          .resolvePlatformSpecificImplementation<AndroidFlutterLocalNotificationsPlugin>()
          ?.requestNotificationsPermission();
      await _plugin
          .resolvePlatformSpecificImplementation<IOSFlutterLocalNotificationsPlugin>()
          ?.requestPermissions(alert: true, badge: false, sound: true);
      await _plugin.zonedSchedule(
        id: _id,
        scheduledDate: tz.TZDateTime.from(at, tz.local),
        notificationDetails: const NotificationDetails(
          android: AndroidNotificationDetails(
            'review_reminder',
            '복습 알림',
            channelDescription: '복습할 단어가 있으면 하루 한 번 정한 시간에 알려 줘요.',
          ),
          iOS: DarwinNotificationDetails(),
        ),
        androidScheduleMode: AndroidScheduleMode.inexactAllowWhileIdle,
        title: title,
        body: body,
      );
    } catch (e) {
      // 알림을 못 걸어도 앱은 그대로 쓴다.
      debugPrint('복습 알림을 예약하지 못했어요: $e');
    }
  }
}
