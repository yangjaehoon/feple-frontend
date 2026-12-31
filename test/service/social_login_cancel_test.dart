import 'package:feple/common/exception/login_canceled_exception.dart';
import 'package:feple/service/auth/apple_login_provider.dart';
import 'package:feple/service/auth/cancelable_login.dart';
import 'package:feple/service/auth/google_login_provider.dart';
import 'package:feple/service/auth/kakao_login_provider.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_sign_in/google_sign_in.dart';
import 'package:kakao_flutter_sdk_user/kakao_flutter_sdk_user.dart'
    show AuthErrorCause, KakaoAuthException;
import 'package:sign_in_with_apple/sign_in_with_apple.dart';

void main() {
  group('runCancelableLogin', () {
    test('취소로 판별된 예외는 LoginCanceledException으로 바꾼다', () async {
      await expectLater(
        runCancelableLogin<void>(
          () async => throw Exception('closed'),
          isCanceled: (_) => true,
        ),
        throwsA(isA<LoginCanceledException>()),
      );
    });

    test('취소가 아닌 예외는 그대로 올린다', () async {
      await expectLater(
        runCancelableLogin<void>(
          () async => throw StateError('failed'),
          isCanceled: (_) => false,
        ),
        throwsStateError,
      );
    });

    test('성공하면 결과를 돌려준다', () async {
      final result =
          await runCancelableLogin(() async => 42, isCanceled: (_) => true);

      expect(result, 42);
    });
  });

  group('취소 판별', () {
    test('카카오: 창 닫기와 동의 취소만 취소로 본다', () {
      expect(
        KakaoLoginProvider.isCanceled(PlatformException(code: 'CANCELED')),
        isTrue,
      );
      expect(
        KakaoLoginProvider.isCanceled(
            KakaoAuthException(AuthErrorCause.accessDenied, null)),
        isTrue,
      );
      expect(
        KakaoLoginProvider.isCanceled(PlatformException(code: 'ERROR')),
        isFalse,
      );
      expect(
        KakaoLoginProvider.isCanceled(
            KakaoAuthException(AuthErrorCause.serverError, null)),
        isFalse,
      );
    });

    test('구글: canceled 코드만 취소로 본다', () {
      expect(
        GoogleLoginProvider.isCanceled(const GoogleSignInException(
            code: GoogleSignInExceptionCode.canceled)),
        isTrue,
      );
      expect(
        GoogleLoginProvider.isCanceled(const GoogleSignInException(
            code: GoogleSignInExceptionCode.unknownError)),
        isFalse,
      );
    });

    test('Apple: canceled 코드만 취소로 본다', () {
      expect(
        AppleLoginProvider.isCanceled(
            const SignInWithAppleAuthorizationException(
                code: AuthorizationErrorCode.canceled, message: '')),
        isTrue,
      );
      expect(
        AppleLoginProvider.isCanceled(
            const SignInWithAppleAuthorizationException(
                code: AuthorizationErrorCode.failed, message: '')),
        isFalse,
      );
    });
  });
}
