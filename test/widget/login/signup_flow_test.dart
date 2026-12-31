import 'package:easy_localization/easy_localization.dart';
import 'package:feple/login/s_signup.dart';
import 'package:feple/login/s_verify_email.dart';
import 'package:feple/model/auth_flow_result.dart';
import 'package:feple/model/nickname_check_result.dart';
import 'package:feple/model/user_model.dart';
import 'package:firebase_auth/firebase_auth.dart' show FirebaseAuthException;
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';

import 'login_test_harness.dart';

const _email = 'user@example.com';
const _password = 'Abcdef1!';
const _nickname = '테스터';

/// 가입 버튼을 누른 뒤의 흐름 — 인증 화면 연결과 결과 전달.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late MockAuthService authService;
  late MockUserService userService;

  setUp(() {
    setUpSecureStorageMock();
    authService = MockAuthService();
    userService = MockUserService();
    when(() => userService.checkNicknameAvailability(any(),
            excludeUserId: any(named: 'excludeUserId')))
        .thenAnswer(
            (_) async => const NicknameCheckResult(available: true, code: 'OK'));
    when(() => authService.registerWithEmail(any(), any(), any()))
        .thenAnswer((_) async {});
    when(() => authService.resumeUnverifiedSignup(any()))
        .thenAnswer((_) async {});
    when(() => authService.completeVerifiedLogin())
        .thenAnswer((_) async => null);
  });
  tearDown(tearDownSecureStorageMock);

  void stubEmailAlreadyInUse({required bool isMyUnverifiedSession}) {
    when(() => authService.registerWithEmail(any(), any(), any())).thenAnswer(
        (_) async => throw FirebaseAuthException(code: 'email-already-in-use'));
    when(() => authService.isUnverifiedSessionFor(_email))
        .thenReturn(isMyUnverifiedSession);
    when(() => authService.firebaseErrorKey('email-already-in-use'))
        .thenReturn('auth_err_email_in_use');
  }

  Future<List<AuthFlowResult?>> submitSignup(WidgetTester tester) async {
    final results = await pumpPushedScreen<AuthFlowResult>(
      tester,
      (context) => Navigator.push<AuthFlowResult>(
        context,
        MaterialPageRoute(builder: (_) => const SignupScreen()),
      ),
      authService: authService,
      userService: userService,
    );
    await tester.enterText(find.byType(TextField).first, _email);
    await tester.enterText(find.byType(TextField).at(1), _nickname);
    await tester.tap(find.text('check_duplication'.tr()));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField).last, _password);
    await tester.pumpAndSettle();
    await tester.tap(find.text('register'.tr()));
    await tester.pumpAndSettle();
    return results;
  }

  VerifyEmailScreen verifyScreen(WidgetTester tester) =>
      tester.widget<VerifyEmailScreen>(find.byType(VerifyEmailScreen));

  group('새 계정 가입', () {
    testWidgets('가입하면 취소 시 계정을 지우는 인증 화면으로 간다', (tester) async {
      await submitSignup(tester);

      verify(() => authService.registerWithEmail(_email, _password, _nickname))
          .called(1);
      expect(verifyScreen(tester).email, _email);
      expect(verifyScreen(tester).deleteOnCancel, isTrue);
      expect(verifyScreen(tester).verificationEmailSent, isTrue);

      await disposeScreen(tester);
    });

    testWidgets('인증이 끝나면 가입 화면까지 닫고 사용자를 넘긴다', (tester) async {
      when(() => authService.completeVerifiedLogin())
          .thenAnswer((_) async => AppUser(id: 42));
      final results = await submitSignup(tester);

      await tester.tap(find.text('verify_email_done_btn'.tr()));
      await tester.pumpAndSettle();

      expect(results.single?.user?.id, 42);
      expect(find.byType(SignupScreen), findsNothing);
    });

    testWidgets('인증 화면에서 뒤로 오면 입력한 가입 폼이 남아 있다', (tester) async {
      final results = await submitSignup(tester);

      await tester.tap(find.descendant(
        of: find.byType(VerifyEmailScreen),
        matching: find.byType(IconButton),
      ));
      await tester.pumpAndSettle();

      expect(find.byType(VerifyEmailScreen), findsNothing);
      expect(find.byType(SignupScreen), findsOneWidget);
      expect(find.text(_email), findsOneWidget);
      expect(results, isEmpty);
    });
  });

  group('이미 가입된 이메일', () {
    testWidgets('내 미인증 계정이면 인증메일을 다시 보내고 인증 화면으로 간다', (tester) async {
      stubEmailAlreadyInUse(isMyUnverifiedSession: true);

      await submitSignup(tester);

      verify(() => authService.resumeUnverifiedSignup(_nickname)).called(1);
      expect(verifyScreen(tester).deleteOnCancel, isFalse);
      expect(verifyScreen(tester).verificationEmailSent, isTrue);

      await disposeScreen(tester);
    });

    testWidgets('재발송이 실패해도 인증 화면으로 가서 실패를 알린다', (tester) async {
      stubEmailAlreadyInUse(isMyUnverifiedSession: true);
      when(() => authService.resumeUnverifiedSignup(any())).thenAnswer(
          (_) async => throw FirebaseAuthException(code: 'too-many-requests'));

      await submitSignup(tester);

      expect(verifyScreen(tester).verificationEmailSent, isFalse);

      await disposeScreen(tester);
    });

    testWidgets('내 미인증 계정이 아니면 이메일 오류를 보여준다', (tester) async {
      stubEmailAlreadyInUse(isMyUnverifiedSession: false);

      await submitSignup(tester);

      expect(find.text('auth_err_email_in_use'.tr()), findsOneWidget);
      expect(find.byType(VerifyEmailScreen), findsNothing);
      verifyNever(() => authService.resumeUnverifiedSignup(any()));
    });
  });
}
