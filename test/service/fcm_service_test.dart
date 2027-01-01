import 'dart:async';

import 'package:feple/screen/notification/fcm_navigation_handler.dart';
import 'package:feple/service/fcm_notification_handler.dart';
import 'package:feple/service/fcm_service.dart';
import 'package:feple/service/fcm_token_service.dart';
import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';

class MockFirebaseMessaging extends Mock implements FirebaseMessaging {}

class MockFcmNavigationHandler extends Mock implements FcmNavigationHandler {}

class MockFcmTokenService extends Mock implements FcmTokenService {}

class MockFcmNotificationHandler extends Mock implements FcmNotificationHandler {}

class MockNotificationSettings extends Mock implements NotificationSettings {}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late MockFirebaseMessaging messaging;
  late MockFcmNavigationHandler navHandler;
  late MockFcmTokenService tokenService;
  late MockFcmNotificationHandler notifHandler;
  late FcmService service;

  setUpAll(() {
    registerFallbackValue(<String, dynamic>{});
  });

  setUp(() {
    messaging = MockFirebaseMessaging();
    navHandler = MockFcmNavigationHandler();
    tokenService = MockFcmTokenService();
    notifHandler = MockFcmNotificationHandler();
    when(() => tokenService.unregister()).thenAnswer((_) async {});
    when(() => tokenService.register(language: any(named: 'language')))
        .thenAnswer((_) async {});
    when(() => notifHandler.initialize()).thenAnswer((_) async {});
    when(() => messaging.getInitialMessage()).thenAnswer((_) async => null);
    when(() => messaging.onTokenRefresh).thenAnswer((_) => const Stream.empty());
    when(() => navHandler.navigate(any())).thenAnswer((_) async {});
    service = FcmService(
      messaging: messaging,
      navHandler: navHandler,
      tokenService: tokenService,
      notifHandler: notifHandler,
      registerBackgroundHandler: () {},
    );
  });

  tearDown(() => service.stop());

  group('FcmService.resumeSession (저장된 로그인으로 앱을 다시 켰을 때)', () {
    test('권한을 묻지 않고 토큰을 서버에 등록한다', () async {
      await service.resumeSession();

      verify(() => tokenService.register(language: any(named: 'language'))).called(1);
      verify(() => notifHandler.initialize()).called(1);
      verifyNever(() => messaging.getNotificationSettings());
    });

    test('앱을 연 알림의 화면으로 이동한다', () async {
      when(() => messaging.getInitialMessage()).thenAnswer(
          (_) async => const RemoteMessage(data: {'type': 'FESTIVAL', 'linkId': '7'}));

      await service.resumeSession();

      verify(() => navHandler.navigate({'type': 'FESTIVAL', 'linkId': '7'})).called(1);
    });

    test('같은 프로세스에서 다시 불려도 앱을 연 알림은 한 번만 처리한다', () async {
      when(() => messaging.getInitialMessage()).thenAnswer(
          (_) async => const RemoteMessage(data: {'type': 'FESTIVAL', 'linkId': '7'}));

      await service.resumeSession();
      await service.resumeSession();

      verify(() => navHandler.navigate(any())).called(1);
      verify(() => tokenService.register(language: any(named: 'language'))).called(2);
    });
  });

  test('동시에 불려도 설정은 하나씩 돌아 겹치지 않는다', () async {
    var running = 0;
    var maxRunning = 0;
    when(() => notifHandler.initialize()).thenAnswer((_) async {
      running++;
      maxRunning = running > maxRunning ? running : maxRunning;
      await Future<void>.delayed(const Duration(milliseconds: 10));
      running--;
    });

    await Future.wait([service.resumeSession(), service.resumeSession()]);

    expect(maxRunning, 1);
    verify(() => tokenService.register(language: any(named: 'language'))).called(2);
  });

  group('FcmService.initWithRationale (로그인 직후)', () {
    setUp(() {
      final settings = MockNotificationSettings();
      when(() => settings.authorizationStatus).thenReturn(AuthorizationStatus.authorized);
      when(() => messaging.getNotificationSettings()).thenAnswer((_) async => settings);
      when(() => messaging.requestPermission(alert: true, badge: true, sound: true))
          .thenAnswer((_) async => settings);
    });

    test('생년월일 확인 전이면(registerToken: false) 토큰 등록을 미룬다', () async {
      await service.initWithRationale(registerToken: false);

      verifyNever(() => tokenService.register(language: any(named: 'language')));
      verify(() => notifHandler.initialize()).called(1);
    });

    test('기본값은 토큰을 등록한다', () async {
      await service.initWithRationale();

      verify(() => tokenService.register(language: any(named: 'language'))).called(1);
    });
  });

  test('언어를 바꾸면 새 언어로 토큰을 다시 등록한다', () async {
    await service.updateLanguage('en');

    verify(() => tokenService.register(language: 'en')).called(1);
  });

  group('FcmService.requestPermissionIfUndecided', () {
    void stubStatus(AuthorizationStatus status) {
      final settings = MockNotificationSettings();
      when(() => settings.authorizationStatus).thenReturn(status);
      when(() => messaging.getNotificationSettings()).thenAnswer((_) async => settings);
      when(() => messaging.requestPermission(alert: true, badge: true, sound: true))
          .thenAnswer((_) async => settings);
    }

    test('아직 묻지 않았으면 권한 창을 띄운다', () async {
      stubStatus(AuthorizationStatus.notDetermined);

      expect(await service.requestPermissionIfUndecided(), isTrue);

      verify(() => messaging.requestPermission(alert: true, badge: true, sound: true))
          .called(1);
    });

    test('안드로이드에서 완전히 거부돼 창이 안 뜨면 false를 돌려준다', () async {
      stubStatus(AuthorizationStatus.notDetermined);
      final denied = MockNotificationSettings();
      when(() => denied.authorizationStatus)
          .thenReturn(AuthorizationStatus.deniedPermanently);
      when(() => messaging.requestPermission(alert: true, badge: true, sound: true))
          .thenAnswer((_) async => denied);

      expect(await service.requestPermissionIfUndecided(), isFalse);
    });

    test('완전히 거부한 상태도 알림이 꺼진 것으로 본다', () async {
      stubStatus(AuthorizationStatus.deniedPermanently);

      expect(await service.isOsNotificationsOff(), isTrue);
    });

    test('이미 거부했으면 묻지 않고 false를 돌려준다', () async {
      stubStatus(AuthorizationStatus.denied);

      expect(await service.requestPermissionIfUndecided(), isFalse);

      verifyNever(
          () => messaging.requestPermission(alert: true, badge: true, sound: true));
    });
  });

  group('FcmService.stop', () {
    test('서버 토큰 등록을 해제한다', () async {
      await service.stop();

      verify(() => tokenService.unregister()).called(1);
    });

    test('_setup 없이 호출해도 예외 없이 완료된다 (구독이 null)', () async {
      await expectLater(service.stop(), completes);
    });

    test('설정이 도는 중에 불리면 리스너도 토큰 등록도 남지 않는다', () async {
      final events = <String>[];
      final refreshController = StreamController<String>.broadcast();
      addTearDown(refreshController.close);
      when(() => messaging.onTokenRefresh).thenAnswer((_) => refreshController.stream);
      when(() => notifHandler.initialize())
          .thenAnswer((_) => Future<void>.delayed(const Duration(milliseconds: 10)));
      when(() => tokenService.register(language: any(named: 'language')))
          .thenAnswer((_) async => events.add('register'));
      when(() => tokenService.unregister()).thenAnswer((_) async => events.add('unregister'));

      final setup = service.resumeSession();
      await service.stop();
      await setup;

      expect(events, ['unregister']);
      expect(refreshController.hasListener, isFalse);
    });

    // 등록 요청이 401로 끝나면 그 요청 안에서 로그아웃(→ stop)이 불린다.
    test('토큰 등록이 로그아웃을 불러도 서로 기다리다 멈추지 않는다', () async {
      when(() => tokenService.register(language: any(named: 'language')))
          .thenAnswer((_) => service.stop());

      await service.resumeSession().timeout(const Duration(seconds: 1));

      verify(() => tokenService.unregister()).called(greaterThanOrEqualTo(1));
    });

    test('앱을 연 알림의 조회가 로그아웃을 불러도 멈추지 않는다', () async {
      when(() => messaging.getInitialMessage()).thenAnswer(
          (_) async => const RemoteMessage(data: {'type': 'FESTIVAL', 'linkId': '7'}));
      when(() => navHandler.navigate(any())).thenAnswer((_) => service.stop());

      await service.resumeSession().timeout(const Duration(seconds: 1));

      verify(() => navHandler.navigate(any())).called(1);
    });

    test('진행 중이던 등록이 뒤늦게 끝나면 한 번 더 지우고, 다음 로그인은 그 뒤에 등록한다',
        () async {
      final events = <String>[];
      final firstRegister = Completer<void>();
      when(() => tokenService.register(language: any(named: 'language')))
          .thenAnswer((_) async {
        if (!firstRegister.isCompleted) await firstRegister.future;
        events.add('register');
      });
      when(() => tokenService.unregister())
          .thenAnswer((_) async => events.add('unregister'));
      final firstSession = service.resumeSession();
      await pumpEventQueue();

      await service.stop();
      final nextSession = service.resumeSession();
      await pumpEventQueue();
      expect(events, ['unregister']);

      firstRegister.complete();
      await Future.wait([firstSession, nextSession]);
      expect(events, ['unregister', 'register', 'unregister', 'register']);
    });

    test('토큰을 폐기하며 생긴 새 토큰을 다시 등록하지 않도록 구독부터 끊는다', () async {
      final refreshController = StreamController<String>.broadcast();
      addTearDown(refreshController.close);
      when(() => messaging.onTokenRefresh).thenAnswer((_) => refreshController.stream);
      await service.resumeSession();
      bool? listeningAtUnregister;
      when(() => tokenService.unregister()).thenAnswer((_) async {
        listeningAtUnregister = refreshController.hasListener;
      });

      await service.stop();

      expect(listeningAtUnregister, isFalse);
    });

    test('여러 번 호출해도 안전하다', () async {
      await service.stop();
      await service.stop();

      verify(() => tokenService.unregister()).called(2);
    });
  });
}
