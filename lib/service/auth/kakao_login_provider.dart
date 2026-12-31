import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:kakao_flutter_sdk_user/kakao_flutter_sdk_user.dart';

import '../../model/user_model.dart' as app;
import 'auth_token_exchanger.dart';
import 'cancelable_login.dart';

/// 카카오 로그인(카카오톡 앱 → 실패 시 웹 로그인 폴백) 흐름.
class KakaoLoginProvider {
  KakaoLoginProvider(this._tokenExchanger);

  final AuthTokenExchanger _tokenExchanger;

  Future<app.AppUser> login() async {
    final token =
        await runCancelableLogin(_requestToken, isCanceled: isCanceled);
    return _tokenExchanger.exchangeKakaoToken(token.accessToken);
  }

  /// 카카오톡 앱/커스텀탭을 그냥 닫으면 `PlatformException(CANCELED)`, 웹 로그인
  /// 동의 화면에서 [취소]를 누르면 리다이렉트에 `error=access_denied`가 실려
  /// `KakaoAuthException`이 온다 — 둘 다 사용자가 그만둔 것이다.
  @visibleForTesting
  static bool isCanceled(Object error) =>
      _isClosedByUser(error) ||
      (error is KakaoAuthException &&
          error.error == AuthErrorCause.accessDenied);

  static bool _isClosedByUser(Object error) =>
      error is PlatformException && error.code == 'CANCELED';

  Future<OAuthToken> _requestToken() async {
    if (!await _isTalkInstalled()) {
      return UserApi.instance.loginWithKakaoAccount();
    }
    try {
      return await UserApi.instance.loginWithKakaoTalk();
    } on PlatformException catch (e) {
      // 사용자가 직접 취소한 경우 웹 로그인으로 넘어가지 않음
      if (_isClosedByUser(e)) rethrow;
      return UserApi.instance.loginWithKakaoAccount();
    }
  }

  Future<bool> _isTalkInstalled() async {
    try {
      return await isKakaoTalkInstalled();
    } catch (_) {
      debugPrint('[Auth] KakaoTalk 설치 확인 실패: 웹 로그인으로 폴백');
      return false;
    }
  }
}
