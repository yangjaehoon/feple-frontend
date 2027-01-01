import 'dart:io';

import 'package:feple/service/fcm_notification_handler.dart';
import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';

class MockLocalNotifications extends Mock
    implements FlutterLocalNotificationsPlugin {}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late MockLocalNotifications plugin;
  late List<Map<String, dynamic>> tappedPayloads;
  late FcmNotificationHandler handler;

  setUpAll(() => registerFallbackValue(const InitializationSettings()));

  setUp(() {
    plugin = MockLocalNotifications();
    tappedPayloads = [];
    handler = FcmNotificationHandler(
      plugin,
      onTap: (data) async => tappedPayloads.add(data),
    );
  });

  test('초기화만으로 iOS 권한 창을 띄우지 않는다', () async {
    when(() => plugin.initialize(
          settings: any(named: 'settings'),
          onDidReceiveNotificationResponse:
              any(named: 'onDidReceiveNotificationResponse'),
        )).thenAnswer((_) async => true);

    await handler.initialize();

    final settings = verify(() => plugin.initialize(
          settings: captureAny(named: 'settings'),
          onDidReceiveNotificationResponse:
              any(named: 'onDidReceiveNotificationResponse'),
        )).captured.single as InitializationSettings;
    expect(settings.iOS!.requestAlertPermission, isFalse);
    expect(settings.iOS!.requestBadgePermission, isFalse);
    expect(settings.iOS!.requestSoundPermission, isFalse);
  });

  test('뒤에서 받는 푸시도 같은 채널을 쓰도록 매니페스트에 등록돼 있다', () {
    final manifest =
        File('android/app/src/main/AndroidManifest.xml').readAsStringSync();

    expect(
      manifest,
      matches(RegExp('default_notification_channel_id"\\s+'
          'android:value="${FcmNotificationHandler.channelId}"')),
    );
  });

  group('FcmNotificationHandler.handleForeground', () {
    test('notification 페이로드가 없으면 로컬 알림을 띄우지 않는다', () async {
      final message = RemoteMessage(data: const {'type': 'COMMENT'});

      await handler.handleForeground(message);

      verifyNever(
        () => plugin.show(
          id: any(named: 'id'),
          title: any(named: 'title'),
          body: any(named: 'body'),
          notificationDetails: any(named: 'notificationDetails'),
          payload: any(named: 'payload'),
        ),
      );
    });
  });
}
