import 'dart:async';
import 'package:feple/app.dart';
import 'package:feple/common/app_events.dart';
import 'package:feple/common/language/language.dart';
import 'package:feple/common/util/permission_rationale.dart';
import 'package:feple/screen/notification/fcm_navigation_handler.dart';
import 'package:feple/service/fcm_notification_handler.dart';
import 'package:feple/service/fcm_token_service.dart';
import 'package:firebase_crashlytics/firebase_crashlytics.dart';
import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';

@pragma('vm:entry-point')
Future<void> _firebaseMessagingBackgroundHandler(RemoteMessage message) async {
  debugPrint('[FCM] 백그라운드 메시지 수신');
}

class FcmService {
  // 협력 객체(navHandler/tokenService/notifHandler)를 생성자 주입 가능하게 해서
  // 테스트에서 페이크로 교체할 수 있게 함 — 인자 없이 부르면 기존과 동일하게
  // 기본 구현으로 조립됨 (FcmService.instance는 이 기본 경로를 사용)
  factory FcmService({
    FirebaseMessaging? messaging,
    FcmNavigationHandler? navHandler,
    FcmTokenService? tokenService,
    FcmNotificationHandler? notifHandler,
    void Function()? registerBackgroundHandler,
  }) {
    final resolvedMessaging = messaging ?? FirebaseMessaging.instance;
    final resolvedNavHandler = navHandler ?? FcmNavigationHandler();
    return FcmService._(
      messaging: resolvedMessaging,
      navHandler: resolvedNavHandler,
      tokenService: tokenService ?? FcmTokenService(resolvedMessaging),
      notifHandler: notifHandler ??
          FcmNotificationHandler(
            FlutterLocalNotificationsPlugin(),
            onTap: resolvedNavHandler.navigate,
          ),
      registerBackgroundHandler:
          registerBackgroundHandler ?? _registerDefaultBackgroundHandler,
    );
  }

  static void _registerDefaultBackgroundHandler() =>
      FirebaseMessaging.onBackgroundMessage(_firebaseMessagingBackgroundHandler);

  FcmService._({
    required FirebaseMessaging messaging,
    required FcmNavigationHandler navHandler,
    required FcmTokenService tokenService,
    required FcmNotificationHandler notifHandler,
    required void Function() registerBackgroundHandler,
  })  : _messaging = messaging,
        _navHandler = navHandler,
        _tokenService = tokenService,
        _notifHandler = notifHandler,
        _registerBackgroundHandler = registerBackgroundHandler;

  static final instance = FcmService();

  final FirebaseMessaging _messaging;
  final FcmNavigationHandler _navHandler;
  final FcmNotificationHandler _notifHandler;
  final FcmTokenService _tokenService;
  final void Function() _registerBackgroundHandler;

  StreamSubscription? _messageSubscription;
  StreamSubscription? _tokenSubscription;
  StreamSubscription? _openedAppSubscription;
  bool _initialMessageHandled = false;

  /// 마지막으로 시작한 설정 또는 정리. 다음 작업은 이게 끝난 뒤에 돈다.
  Future<void> _pendingSetup = Future.value();

  /// 마지막으로 시작한 토큰 등록. 설정과 달리 [stop]이 기다리지 않는다.
  Future<void> _tokenTasks = Future.value();
  bool _isRegistering = false;

  /// [stop]할 때마다 올라간다 — 그 전에 시작한 설정과 등록은 이어서 하지 않는다.
  int _stopGeneration = 0;

  /// 로그인을 마친 직후에 부른다. 알림 권한을 처음 요청하는 경우 사전 설명
  /// 바텀시트를 먼저 표시하고, 이미 권한이 결정된 경우(허용/거부)에는 바텀시트
  /// 없이 바로 진행한다.
  ///
  /// [registerToken]이 false면 토큰 서버 등록을 [resumeSession]으로 미룬다 —
  /// 생년월일 확인 전 사용자는 서버가 403(AGE_VERIFICATION_REQUIRED)으로 거부한다.
  Future<void> initWithRationale({bool registerToken = true}) =>
      _reportingFailure('initWithRationale', () async {
        _registerBackgroundHandler();
        await _requestPermissionWithRationale();
        await _setupInOrder(registerToken: registerToken);
      });

  /// 저장된 로그인으로 앱을 다시 켰을 때와 생년월일 확인을 마쳤을 때 부른다.
  /// 이게 없으면 콜드스타트 뒤에는 알림 탭 이동·앞화면 알림·토큰 갱신 반영이
  /// 모두 빠진다(로그인 화면을 거칠 때만 설정되던 회귀).
  ///
  /// 권한은 묻지 않는다 — 권한 안내는 로그인 때 한 번이면 되고, 앱을 켤 때마다
  /// 뜨면 안 된다.
  Future<void> resumeSession() => _reportingFailure('resumeSession', () async {
        _registerBackgroundHandler();
        await _setupInOrder(registerToken: true);
      });

  Future<void> _requestPermissionWithRationale() async {
    final current = await _messaging.getNotificationSettings();
    final needsRationale = current.authorizationStatus == AuthorizationStatus.notDetermined;

    bool requestPermission = true;
    if (needsRationale) {
      final ctx = App.navigatorKey.currentContext;
      if (ctx != null && ctx.mounted) {
        requestPermission = await PermissionRationale.showNotification(ctx);
      }
    }

    if (requestPermission) {
      final settings = await _messaging.requestPermission(alert: true, badge: true, sound: true);
      debugPrint('[FCM] 권한 상태: ${settings.authorizationStatus}');
    }
  }

  /// 실패해도 로그인·앱 시작 흐름을 막지 않도록 여기서 삼키되, Crashlytics에는
  /// non-fatal로 남김 — ic_notification 리소스 누락이 debugPrint로만 남아 오래
  /// 눈에 안 띄었던 사고 이후 추가됨.
  Future<void> _reportingFailure(String action, Future<void> Function() body) async {
    try {
      await body();
    } catch (e, st) {
      debugPrint('[FCM] $action failed: $e');
      unawaited(FirebaseCrashlytics.instance.recordError(e, st, fatal: false, reason: 'FCM $action failed'));
    }
  }

  String _currentLanguage() => currentLanguage.locale.languageCode;

  /// 기기 알림이 실질적으로 꺼져 있는지 여부.
  /// denied·deniedPermanently(거부)와 notDetermined(최초 안내에서 '나중에' 선택 등 아직 결정 안 됨)는
  /// 알림이 안 오는 상태라 true. provisional(iOS 조용한 알림)은 알림이 켜진
  /// 상태로 간주해 false.
  Future<bool> isOsNotificationsOff() async {
    final settings = await _messaging.getNotificationSettings();
    final status = settings.authorizationStatus;
    return status == AuthorizationStatus.denied ||
        status == AuthorizationStatus.deniedPermanently ||
        status == AuthorizationStatus.notDetermined;
  }

  /// 아직 권한을 묻지 않은 기기면 시스템 권한 창을 띄우고 true를 돌려준다.
  /// 창을 띄울 수 없으면 false — 이때는 OS 설정에서만 바꿀 수 있다. 안드로이드는
  /// 전에 완전히 거부한 기기도 '묻지 않음'으로 알려 줄 수 있어 요청 결과까지 본다.
  Future<bool> requestPermissionIfUndecided() async {
    final current = await _messaging.getNotificationSettings();
    if (current.authorizationStatus != AuthorizationStatus.notDetermined) {
      return false;
    }
    final requested =
        await _messaging.requestPermission(alert: true, badge: true, sound: true);
    return requested.authorizationStatus != AuthorizationStatus.deniedPermanently;
  }

  // 로그아웃 시 호출
  // JWT가 아직 유효한 시점에 호출해야 함 (TokenStore.clear() 전)
  //
  // 설정과 같은 줄에 세운다 — 콜드스타트 설정이 도는 중에 로그아웃하면, 줄을
  // 건너뛴 정리가 먼저 끝나고 남은 설정이 뒤늦게 리스너를 걸어 로그아웃한 기기가
  // 이전 계정의 알림을 계속 받는다.
  Future<void> stop() {
    _stopGeneration++;
    // 진행 중인 등록은 기다리지 않는다([_setup] 참고). 뒤늦게 서버에 등록될 수
    // 있으므로 끝난 뒤 한 번 더 지운다 — 다음 로그인의 등록은 이 뒤에 돈다.
    if (_isRegistering) {
      unawaited(_chainTokenTask(_tokenService.unregister));
    }
    return _enqueue(() async {
      // 구독을 먼저 끊는다 — 토큰을 폐기하면 새 토큰이 발급되면서 onTokenRefresh가
      // 울려 로그아웃한 기기를 다시 등록하려 한다.
      await _cancelSubscriptions();
      await _tokenService.unregister();
    });
  }

  /// 앱 언어를 바꿨을 때 부른다 — 서버는 기기에 등록된 언어로 푸시를 보낸다.
  Future<void> updateLanguage(String languageCode) =>
      _registerToken(languageCode);

  /// 현재 걸린 FCM 스트림 구독 3종을 모두 해제하고 참조를 비운다.
  Future<void> _cancelSubscriptions() async {
    await Future.wait([
      if (_messageSubscription != null) _messageSubscription!.cancel(),
      if (_tokenSubscription != null) _tokenSubscription!.cancel(),
      if (_openedAppSubscription != null) _openedAppSubscription!.cancel(),
    ]);
    _messageSubscription = null;
    _tokenSubscription = null;
    _openedAppSubscription = null;
  }

  /// 설정이 겹치지 않게 하나씩 돌린다 — 로그인 때 설정이 권한 안내 창에서
  /// 기다리는 동안 생년월일 확인 뒤 설정이 시작되면, 한쪽의 구독 해제가 다른
  /// 쪽이 구독을 걸기 전에 끝나 리스너(onTokenRefresh 등)가 중복으로 남는다.
  Future<void> _setupInOrder({required bool registerToken}) async {
    final generation = _stopGeneration;
    final openedBy = await _enqueue(() => _setup(generation));
    if (generation != _stopGeneration) return;
    if (registerToken) _listenTokenRefresh();
    await Future.wait([
      if (registerToken) _registerToken(_currentLanguage()),
      if (openedBy != null)
        _navHandler.navigate(Map<String, dynamic>.from(openedBy.data)),
    ]);
  }

  /// 설정과 정리([stop])를 부른 순서대로 하나씩 돌린다.
  /// 앞선 작업의 실패는 그 호출부가 이미 받았으므로 여기서는 무시하고 잇는다.
  Future<T> _enqueue<T>(Future<T> Function() task) {
    final next = _pendingSetup.catchError((Object _) {}).then((_) => task());
    _pendingSetup = next;
    return next;
  }

  /// 리스너를 걸고, 앱을 연 알림이 있으면 돌려준다.
  ///
  /// 로그인 만료로 끝날 수 있는 네트워크 요청은 여기서 기다리지 않는다 — 그 요청이
  /// 로그아웃을 부르면 [stop]은 이 설정을, 설정은 요청을, 요청은 로그아웃을 기다려
  /// 모두 멈춘다.
  Future<RemoteMessage?> _setup(int generation) async {
    if (generation != _stopGeneration) return null;
    await _notifHandler.initialize();

    await _cancelSubscriptions();

    _messageSubscription = FirebaseMessaging.onMessage.listen((message) {
      AppEvents.pushReceived.value++;
      _notifHandler.handleForeground(message);
    });

    _openedAppSubscription = FirebaseMessaging.onMessageOpenedApp.listen(
      (msg) => _navHandler.navigate(Map<String, dynamic>.from(msg.data)),
    );

    // 앱을 연 알림은 프로세스당 한 번만 처리한다 — 콜드스타트 설정 뒤 같은
    // 프로세스에서 다시 로그인하거나 생년월일 확인을 마쳐 _setup이 또 돌 때,
    // 플랫폼이 같은 메시지를 다시 돌려주면 같은 화면이 두 번 열린다.
    if (_initialMessageHandled) return null;
    _initialMessageHandled = true;
    return _messaging.getInitialMessage();
  }

  void _listenTokenRefresh() {
    unawaited(_tokenSubscription?.cancel());
    _tokenSubscription = _messaging.onTokenRefresh.listen((token) {
      _runTokenTask(
          () => _tokenService.sendToServer(token, language: _currentLanguage()));
    });
  }

  Future<void> _registerToken(String language) =>
      _runTokenTask(() => _tokenService.register(language: language));

  /// 토큰 등록을 하나씩 돌린다. 기다리는 사이 [stop]됐으면 등록하지 않는다.
  Future<void> _runTokenTask(Future<void> Function() task) {
    final generation = _stopGeneration;
    return _chainTokenTask(() async {
      if (generation != _stopGeneration) return;
      _isRegistering = true;
      try {
        await task();
      } finally {
        _isRegistering = false;
      }
    });
  }

  Future<void> _chainTokenTask(Future<void> Function() task) {
    final next = _tokenTasks.catchError((Object _) {}).then((_) => task());
    _tokenTasks = next;
    return next;
  }
}
