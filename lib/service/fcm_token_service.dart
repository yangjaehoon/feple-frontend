import 'dart:async';
import 'dart:io';
import 'package:feple/auth/token_store.dart';
import 'package:feple/network/dio_client.dart';
import 'package:firebase_crashlytics/firebase_crashlytics.dart';
import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter/foundation.dart';

class FcmTokenService {
  final FirebaseMessaging _messaging;

  // APNs/FCM 토큰 조회는 네트워크·플랫폼 상태에 따라 오래 걸릴 수 있어 상한을 둔다
  // (unregister와 동일). 없으면 로그인 직후 토큰 등록이 무기한 매달릴 수 있음.
  static const _tokenTimeout = Duration(seconds: 5);

  FcmTokenService(this._messaging);

  /// 진행 중인 토큰 폐기. 시간이 지나도 네이티브 쪽 폐기는 계속되므로, 끝나기 전에
  /// 받은 토큰은 곧 쓸 수 없게 된다.
  Future<void>? _tokenDeletion;

  Future<void> register({String language = 'ko'}) async {
    try {
      await _tokenDeletion?.timeout(_tokenTimeout, onTimeout: () {});
      if (Platform.isIOS) {
        await _messaging.getAPNSToken().timeout(_tokenTimeout);
      }
      final token = await _messaging.getToken().timeout(_tokenTimeout);
      if (token != null) await sendToServer(token, language: language);
    } catch (e, st) {
      _reportFailure('토큰 등록', e, st);
    }
  }

  Future<void> sendToServer(String token, {String language = 'ko'}) async {
    try {
      await DioClient.dio.post('/users/device-token', data: {
        'token': token,
        'platform': Platform.isIOS ? 'ios' : 'android',
        'language': language,
        // 이 앱은 알림을 읽으면 아이콘 숫자를 스스로 맞춘다(`AppBadge`). 서버는 이 값을
        // 보낸 iOS 기기에만 푸시로 숫자를 보낸다 — 못 지우는 옛 버전에는 숫자가 남는다.
        'supportsBadge': true,
      });
      debugPrint('[FCM] 토큰 서버 등록 완료');
    } catch (e, st) {
      _reportFailure('토큰 서버 등록', e, st);
    }
  }

  /// 이 기기가 지금 계정의 푸시를 더 받지 않게 한다.
  ///
  /// 로그인이 만료돼 끝난 세션은 서버 등록을 지울 권한이 없다. 이때와 서버 삭제가
  /// 실패했을 때는 기기의 토큰을 폐기해, 서버에 남은 등록으로 오는 푸시를 막는다
  /// (다음 로그인의 [register]가 새 토큰을 받는다).
  Future<void> unregister() async {
    try {
      if (await _deleteFromServer()) return;
      final deletion = _messaging.deleteToken();
      // 실패는 아래에서 기록한다 — 나중에 기다리는 쪽에서는 끝났는지만 중요하다
      _tokenDeletion = deletion.catchError((Object _) {});
      await deletion.timeout(_tokenTimeout);
    } catch (e, st) {
      _reportFailure('기기 토큰 폐기', e, st);
    }
  }

  /// 서버에 등록이 남아 있을 수 있으면 false.
  Future<bool> _deleteFromServer() async {
    try {
      final jwt = await TokenStore.readAccessToken();
      if (jwt == null || jwt.isEmpty) return false;
      final token = await _messaging.getToken().timeout(_tokenTimeout);
      if (token == null) return true;
      await DioClient.dio.delete('/users/device-token', data: {'token': token});
      debugPrint('[FCM] 토큰 서버 삭제 완료');
      return true;
    } catch (e, st) {
      _reportFailure('토큰 서버 삭제', e, st);
      return false;
    }
  }

  void _reportFailure(String action, Object e, StackTrace st) {
    debugPrint('[FCM] $action 실패: $e');
    unawaited(FirebaseCrashlytics.instance.recordError(e, st, fatal: false, reason: 'FCM $action failed'));
  }
}
