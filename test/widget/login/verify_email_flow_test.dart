import 'dart:async';

import 'package:easy_localization/easy_localization.dart';
import 'package:feple/login/s_verify_email.dart';
import 'package:feple/model/auth_flow_result.dart';
import 'package:feple/model/user_model.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';

import 'login_test_harness.dart';

/// 첫 자동 확인이 도는 시점(`_pollBackoffSecs`의 첫 값).
const _firstPoll = Duration(seconds: 3);

/// 인증 화면의 자동·수동 확인, 재발송, 취소가 돌려주는 결과.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late MockAuthService authService;

  setUp(() {
    setUpSecureStorageMock();
    authService = MockAuthService();
    when(() => authService.completeVerifiedLogin())
        .thenAnswer((_) async => null);
    when(() => authService.resendVerificationEmail()).thenAnswer((_) async {});
    when(() => authService.cancelUnverifiedSignup()).thenAnswer((_) async {});
    when(() => authService.signOut()).thenAnswer((_) async {});
  });
  tearDown(tearDownSecureStorageMock);

  Future<List<AuthFlowResult?>> openVerifyEmail(
    WidgetTester tester, {
    bool deleteOnCancel = false,
    bool verificationEmailSent = true,
  }) =>
      pumpPushedScreen<AuthFlowResult>(
        tester,
        (context) => Navigator.push<AuthFlowResult>(
          context,
          MaterialPageRoute(
            builder: (_) => VerifyEmailScreen(
              email: 'user@example.com',
              deleteOnCancel: deleteOnCancel,
              verificationEmailSent: verificationEmailSent,
            ),
          ),
        ),
        authService: authService,
      );

  Future<void> tapText(WidgetTester tester, String key) async {
    await tester.tap(find.text(key.tr()));
    await tester.pumpAndSettle();
  }

  group('인증 확인', () {
    testWidgets('자동 확인으로 인증이 끝나면 사용자를 넘기고 닫는다', (tester) async {
      when(() => authService.completeVerifiedLogin())
          .thenAnswer((_) async => AppUser(id: 42));
      final results = await openVerifyEmail(tester);

      await tester.pump(_firstPoll);
      await tester.pumpAndSettle();

      expect(results.single?.user?.id, 42);
      expect(find.byType(VerifyEmailScreen), findsNothing);
    });

    testWidgets('취소 확인 창이 떠 있어도 인증이 끝나면 함께 닫힌다', (tester) async {
      final results = await openVerifyEmail(tester);
      await tapText(tester, 'verify_email_cancel');
      expect(find.text('verify_email_cancel_title'.tr()), findsOneWidget);
      when(() => authService.completeVerifiedLogin())
          .thenAnswer((_) async => AppUser(id: 42));

      await tester.pump(_firstPoll);
      await tester.pumpAndSettle();

      expect(results.single?.user?.id, 42);
      expect(find.text('verify_email_cancel_title'.tr()), findsNothing);
      expect(find.byType(VerifyEmailScreen), findsNothing);
    });

    testWidgets('자동 확인 중에 버튼을 누르면 새로 요청하지 않고 그 결과를 쓴다', (tester) async {
      final response = Completer<AppUser?>();
      when(() => authService.completeVerifiedLogin())
          .thenAnswer((_) => response.future);
      final results = await openVerifyEmail(tester);
      await tester.pump(_firstPoll);

      await tester.tap(find.text('verify_email_done_btn'.tr()));
      await tester.pump();

      verify(() => authService.completeVerifiedLogin()).called(1);

      response.complete(null);
      await tester.pumpAndSettle();
      expect(find.text('verify_email_not_yet'.tr()), findsOneWidget);
      expect(results, isEmpty);

      await disposeScreen(tester);
    });
  });

  group('재발송', () {
    testWidgets('발송 실패로 들어왔으면 바로 재발송할 수 있고, 성공하면 실패 안내가 사라진다', (tester) async {
      await openVerifyEmail(tester, verificationEmailSent: false);

      await tapText(tester, 'verify_email_resend');

      verify(() => authService.resendVerificationEmail()).called(1);
      expect(find.text('verify_email_send_failed_hint'.tr()), findsNothing);
      expect(find.text('verify_email_instruction'.tr()), findsOneWidget);
      final button = tester.widget<OutlinedButton>(find.byType(OutlinedButton));
      expect(button.onPressed, isNull);

      await disposeScreen(tester);
    });
  });

  group('취소', () {
    testWidgets('새 계정이면 계정을 지우고 중단 결과로 닫는다', (tester) async {
      final results = await openVerifyEmail(tester, deleteOnCancel: true);

      await tapText(tester, 'verify_email_cancel');
      await tapText(tester, 'verify_email_cancel_confirm');

      verify(() => authService.cancelUnverifiedSignup()).called(1);
      verifyNever(() => authService.signOut());
      expect(results.single, isNotNull);
      expect(results.single?.user, isNull);
    });

    testWidgets('기존 계정이면 지우지 않고 로그아웃만 한다', (tester) async {
      final results = await openVerifyEmail(tester);

      await tapText(tester, 'verify_email_cancel');
      await tapText(tester, 'verify_email_cancel_confirm');

      verify(() => authService.signOut()).called(1);
      verifyNever(() => authService.cancelUnverifiedSignup());
      expect(results.single, isNotNull);
    });

    testWidgets('이메일을 변경하면 계정을 지우고 결과 없이 닫아 가입 폼으로 돌려보낸다', (tester) async {
      final results = await openVerifyEmail(tester, deleteOnCancel: true);

      await tapText(tester, 'verify_email_change_email');

      verify(() => authService.cancelUnverifiedSignup()).called(1);
      expect(results, [null]);
    });
  });
}
