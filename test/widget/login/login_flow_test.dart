import 'dart:async';

import 'package:easy_localization/easy_localization.dart';
import 'package:feple/common/data/preference/app_preferences.dart';
import 'package:feple/common/util/login_gate.dart';
import 'package:feple/common/widget/w_app_text_field.dart';
import 'package:feple/login/s_login.dart';
import 'package:feple/login/s_verify_email.dart';
import 'package:feple/model/user_model.dart';
import 'package:feple/provider/user_provider.dart';
import 'package:feple/service/auth_service.dart';
import 'package:firebase_auth/firebase_auth.dart' show FirebaseAuthException;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'login_test_harness.dart';

const _email = 'user@example.com';
const _password = 'password123';

/// 로그인 버튼을 누른 뒤의 흐름 — 성공 마무리, 실패별 안내, 인증 화면 연결.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late MockAuthService authService;
  late MockFcmService fcmService;

  setUpAll(() async {
    // 로그인 마무리(setUser)가 Prefs를 쓴다.
    SharedPreferences.setMockInitialValues({});
    await AppPreferences.init();
  });

  setUp(() {
    setUpSecureStorageMock();
    authService = MockAuthService();
    fcmService = MockFcmService();
    when(() => authService.signOut()).thenAnswer((_) async {});
    when(() => fcmService.initWithRationale(
        registerToken: any(named: 'registerToken'))).thenAnswer((_) async {});
  });
  tearDown(tearDownSecureStorageMock);

  Future<List<bool?>> openLogin(WidgetTester tester) => pumpPushedScreen<bool>(
        tester,
        openLoginScreen,
        authService: authService,
        fcmService: fcmService,
      );

  void stubEmailLogin(Future<AppUser> Function() answer) =>
      when(() => authService.loginWithEmail(any(), any()))
          .thenAnswer((_) => answer());

  Future<void> submitEmailLogin(WidgetTester tester) async {
    await tester.enterText(find.byType(TextField).first, _email);
    await tester.enterText(find.byType(TextField).last, _password);
    await tester.tap(find.text('login'.tr()));
    await tester.pumpAndSettle();
  }

  Future<void> tapKakao(WidgetTester tester) async {
    await tester.tap(find.byWidgetPredicate(
      (w) => w is Semantics && w.properties.label == 'kakao_login_btn'.tr(),
    ));
    await tester.pumpAndSettle();
  }

  int? currentUserId(WidgetTester tester) => tester
      .element(find.byType(MaterialApp))
      .read<UserProvider>()
      .currentUserId;

  group('로그인 성공', () {
    testWidgets('사용자를 저장하고 푸시를 등록한 뒤 true로 화면을 닫는다', (tester) async {
      stubEmailLogin(() async => AppUser(id: 42, nickname: '테스터'));
      final results = await openLogin(tester);

      await submitEmailLogin(tester);

      verify(() => authService.loginWithEmail(_email, _password)).called(1);
      verify(() => fcmService.initWithRationale(registerToken: true)).called(1);
      expect(currentUserId(tester), 42);
      expect(results, [true]);
      expect(find.byType(LoginScreen), findsNothing);
    });

    testWidgets('생년월일 확인 전이면 푸시 토큰 등록을 미룬다', (tester) async {
      stubEmailLogin(() async => AppUser(id: 42, ageVerificationRequired: true));
      await openLogin(tester);

      await submitEmailLogin(tester);

      verify(() => fcmService.initWithRationale(registerToken: false)).called(1);
    });

    testWidgets('로그인 중 키보드 완료를 다시 눌러도 요청은 한 번만 나간다', (tester) async {
      final response = Completer<AppUser>();
      stubEmailLogin(() => response.future);
      final results = await openLogin(tester);
      await tester.enterText(find.byType(TextField).first, _email);
      await tester.enterText(find.byType(TextField).last, _password);
      final submit = tester
          .widget<AppTextField>(find.byType(AppTextField).last)
          .onSubmitted!;

      submit('');
      await tester.pump();
      submit('');
      await tester.pump();

      verify(() => authService.loginWithEmail(any(), any())).called(1);

      response.complete(AppUser(id: 42));
      await tester.pumpAndSettle();
      expect(results, [true]);
    });
  });

  group('로그인 실패 안내', () {
    testWidgets('Firebase 오류는 해당 문구를 보여주고 화면을 유지한다', (tester) async {
      when(() => authService.firebaseErrorKey('wrong-password'))
          .thenReturn('auth_err_invalid_credential');
      stubEmailLogin(
          () async => throw FirebaseAuthException(code: 'wrong-password'));
      final results = await openLogin(tester);

      await submitEmailLogin(tester);

      expect(find.text('auth_err_invalid_credential'.tr()), findsOneWidget);
      expect(results, isEmpty);
      expect(currentUserId(tester), isNull);
    });

    testWidgets('정지된 계정은 정지 안내를 보여주고 외부 세션을 정리한다', (tester) async {
      stubEmailLogin(() async => throw UserBannedException());
      await openLogin(tester);

      await submitEmailLogin(tester);

      expect(find.text('account_banned_message'.tr()), findsOneWidget);
      verify(() => authService.signOut()).called(1);
    });

    testWidgets('나이 제한은 안내와 함께 고객센터 링크를 보여준다', (tester) async {
      stubEmailLogin(() async => throw AgeRestrictedException());
      await openLogin(tester);

      await submitEmailLogin(tester);

      expect(find.text('age_gate_restricted_message'.tr()), findsOneWidget);
      expect(find.text('age_gate_wrong_date'.tr()), findsOneWidget);
    });

    testWidgets('카카오 로그인을 취소하면 오류 문구를 띄우지 않는다', (tester) async {
      when(() => authService.loginWithKakao())
          .thenAnswer((_) async => throw PlatformException(code: 'CANCELED'));
      await openLogin(tester);

      await tapKakao(tester);

      verify(() => authService.loginWithKakao()).called(1);
      expect(find.text('login_failed'.tr()), findsNothing);
    });

    testWidgets('카카오 로그인이 취소가 아닌 이유로 실패하면 오류 문구를 띄운다', (tester) async {
      when(() => authService.loginWithKakao())
          .thenAnswer((_) async => throw PlatformException(code: 'ERROR'));
      await openLogin(tester);

      await tapKakao(tester);

      expect(find.text('login_failed'.tr()), findsOneWidget);
    });
  });

  group('미인증 계정 로그인', () {
    testWidgets('인증 화면에서 인증이 끝나면 로그인까지 마무리한다', (tester) async {
      stubEmailLogin(() async =>
          throw const EmailNotVerifiedException(verificationEmailSent: false));
      when(() => authService.completeVerifiedLogin())
          .thenAnswer((_) async => AppUser(id: 42));
      final results = await openLogin(tester);

      await submitEmailLogin(tester);

      final verifyScreen =
          tester.widget<VerifyEmailScreen>(find.byType(VerifyEmailScreen));
      expect(verifyScreen.email, _email);
      expect(verifyScreen.verificationEmailSent, isFalse);
      expect(verifyScreen.deleteOnCancel, isFalse);

      await tester.tap(find.text('verify_email_done_btn'.tr()));
      await tester.pumpAndSettle();

      expect(currentUserId(tester), 42);
      expect(results, [true]);
      expect(find.byType(VerifyEmailScreen), findsNothing);
    });
  });
}
