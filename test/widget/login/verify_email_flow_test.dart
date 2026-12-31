import 'dart:async';

import 'package:easy_localization/easy_localization.dart';
import 'package:feple/login/s_verify_email.dart';
import 'package:feple/model/auth_flow_result.dart';
import 'package:feple/model/user_model.dart';
import 'package:feple/service/auth_service.dart';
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

  group('확인 실패 안내', () {
    void stubCheckFailure(Object error) =>
        when(() => authService.completeVerifiedLogin())
            .thenAnswer((_) async => throw error);

    testWidgets('버튼으로 확인하다 실패하면 미인증과 구분해 안내한다', (tester) async {
      stubCheckFailure(Exception('network'));
      await openVerifyEmail(tester);

      await tapText(tester, 'verify_email_done_btn');

      expect(find.text('verify_email_check_failed'.tr()), findsOneWidget);
      expect(find.text('verify_email_not_yet'.tr()), findsNothing);

      await disposeScreen(tester);
    });

    testWidgets('자동 확인의 일시적인 실패는 알리지 않고 다시 확인한다', (tester) async {
      stubCheckFailure(Exception('network'));
      await openVerifyEmail(tester);

      await tester.pump(_firstPoll);
      await tester.pumpAndSettle();
      expect(find.text('verify_email_check_failed'.tr()), findsNothing);
      await tester.pump(const Duration(seconds: 10));

      verify(() => authService.completeVerifiedLogin()).called(2);

      await disposeScreen(tester);
    });

    testWidgets('정지된 계정이면 자동 확인에서도 안내하고 확인을 멈춘다', (tester) async {
      stubCheckFailure(UserBannedException());
      await openVerifyEmail(tester);

      await tester.pump(_firstPoll);
      await tester.pumpAndSettle();
      expect(find.text('account_banned_message'.tr()), findsOneWidget);
      await tester.pump(const Duration(minutes: 1));

      verify(() => authService.completeVerifiedLogin()).called(1);

      await disposeScreen(tester);
    });

    testWidgets('나이 제한이면 나이 제한 문구로 안내한다', (tester) async {
      stubCheckFailure(AgeRestrictedException());
      await openVerifyEmail(tester);

      await tapText(tester, 'verify_email_done_btn');

      expect(find.text('age_gate_restricted_message'.tr()), findsOneWidget);

      await disposeScreen(tester);
    });
  });

  group('확인 중에 화면을 떠날 때', () {
    /// 자동 확인이 응답을 기다리는 상태로 화면을 연다.
    Future<(List<AuthFlowResult?>, Completer<AppUser?>)> openWhileChecking(
      WidgetTester tester,
    ) async {
      final response = Completer<AppUser?>();
      when(() => authService.completeVerifiedLogin())
          .thenAnswer((_) => response.future);
      final results = await openVerifyEmail(tester, deleteOnCancel: true);
      await tester.pump(_firstPoll);
      verify(() => authService.completeVerifiedLogin()).called(1);
      return (results, response);
    }

    Future<void> tapBack(WidgetTester tester) async {
      await tester.tap(find.descendant(
        of: find.byType(VerifyEmailScreen),
        matching: find.byType(IconButton),
      ));
      await tester.pump();
    }

    RoutePopDisposition popDisposition(WidgetTester tester) =>
        ModalRoute.of(tester.element(find.byType(VerifyEmailScreen)))!
            .popDisposition;

    testWidgets('확인 중일 때만 밀어서 뒤로가기를 막는다', (tester) async {
      final (_, response) = await openWhileChecking(tester);
      await tester.pump();
      expect(popDisposition(tester), RoutePopDisposition.doNotPop);

      response.complete(null);
      await tester.pumpAndSettle();
      expect(popDisposition(tester), RoutePopDisposition.pop);

      await disposeScreen(tester);
    });

    testWidgets('버튼으로 확인하는 중에도 뒤로가기를 받아 두었다가 닫는다', (tester) async {
      final response = Completer<AppUser?>();
      when(() => authService.completeVerifiedLogin())
          .thenAnswer((_) => response.future);
      final results = await openVerifyEmail(tester);
      await tester.tap(find.text('verify_email_done_btn'.tr()));
      await tester.pump();

      await tapBack(tester);
      expect(results, isEmpty);

      response.complete(null);
      await tester.pumpAndSettle();
      expect(results, [null]);
    });

    testWidgets('재발송 응답이 늦어도 기다리지 않고 뒤로간다', (tester) async {
      final resend = Completer<void>();
      when(() => authService.resendVerificationEmail())
          .thenAnswer((_) => resend.future);
      final results =
          await openVerifyEmail(tester, verificationEmailSent: false);
      await tester.tap(find.text('verify_email_resend'.tr()));
      await tester.pump();

      await tapBack(tester);
      await tester.pumpAndSettle();

      expect(results, [null]);
    });

    testWidgets('뒤로가도 확인이 로그인으로 끝나면 사용자를 넘긴다', (tester) async {
      final (results, response) = await openWhileChecking(tester);

      await tapBack(tester);
      expect(results, isEmpty);

      response.complete(AppUser(id: 42));
      await tester.pumpAndSettle();
      expect(results.single?.user?.id, 42);
    });

    testWidgets('뒤로간 뒤 미인증으로 끝나면 결과 없이 닫는다', (tester) async {
      final (results, response) = await openWhileChecking(tester);

      await tapBack(tester);
      response.complete(null);
      await tester.pumpAndSettle();

      expect(results, [null]);
      verifyNever(() => authService.cancelUnverifiedSignup());
    });

    testWidgets('시스템 뒤로가기도 진행 중인 확인을 기다린다', (tester) async {
      final (results, response) = await openWhileChecking(tester);

      await tester.binding.handlePopRoute();
      await tester.pump();
      expect(results, isEmpty);

      response.complete(AppUser(id: 42));
      await tester.pumpAndSettle();
      expect(results.single?.user?.id, 42);
    });

    testWidgets('이메일 변경은 확인이 끝난 뒤에 계정을 지운다', (tester) async {
      final (results, response) = await openWhileChecking(tester);

      await tester.tap(find.text('verify_email_change_email'.tr()));
      await tester.pump();
      verifyNever(() => authService.cancelUnverifiedSignup());

      response.complete(null);
      await tester.pumpAndSettle();
      verify(() => authService.cancelUnverifiedSignup()).called(1);
      expect(results, [null]);
    });

    testWidgets('기다리는 사이 인증이 끝나면 계정을 지우지 않고 로그인한다', (tester) async {
      final (results, response) = await openWhileChecking(tester);

      await tester.tap(find.text('verify_email_change_email'.tr()));
      await tester.pump();
      response.complete(AppUser(id: 42));
      await tester.pumpAndSettle();

      verifyNever(() => authService.cancelUnverifiedSignup());
      expect(results.single?.user?.id, 42);
    });

    testWidgets('계정 정리가 늦어지면 시스템 뒤로가기로 나갈 수 있고 두 번 닫지 않는다', (tester) async {
      final deletion = Completer<void>();
      when(() => authService.cancelUnverifiedSignup())
          .thenAnswer((_) => deletion.future);
      final results = await openVerifyEmail(tester, deleteOnCancel: true);
      await tester.tap(find.text('verify_email_change_email'.tr()));
      await tester.pump();

      await tester.binding.handlePopRoute();
      await tester.pump();
      deletion.complete();
      await tester.pumpAndSettle();

      expect(results, [null]);
      expect(find.text('open'), findsOneWidget);
    });

    testWidgets('계정을 지우는 동안에는 자동 확인을 하지 않는다', (tester) async {
      final deletion = Completer<void>();
      when(() => authService.cancelUnverifiedSignup())
          .thenAnswer((_) => deletion.future);
      final results = await openVerifyEmail(tester, deleteOnCancel: true);

      await tester.tap(find.text('verify_email_change_email'.tr()));
      await tester.pump();
      await tester.pump(const Duration(minutes: 1));
      verifyNever(() => authService.completeVerifiedLogin());

      deletion.complete();
      await tester.pumpAndSettle();
      expect(results, [null]);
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
