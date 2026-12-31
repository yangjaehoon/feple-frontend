import 'package:feple/injection.dart';
import 'package:feple/login/verify_email_notifier.dart';
import 'package:feple/model/auth_flow_result.dart';
import 'package:feple/service/auth_service.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';

class MockAuthService extends Mock implements AuthService {}

/// 화면을 거치는 흐름은 test/widget/login/verify_email_flow_test.dart가 확인한다.
/// 여기서는 화면으로 확인하기 어려운 타이밍과 실패 복구만 본다.
///
/// 타이머를 `tester.pump`로 앞당기려고 testWidgets를 쓴다.
void main() {
  late MockAuthService authService;
  late List<AuthFlowResult?> results;
  late bool backGestureInProgress;

  setUp(() {
    authService = MockAuthService();
    results = [];
    backGestureInProgress = false;
    when(() => authService.completeVerifiedLogin())
        .thenAnswer((_) async => null);
    sl.registerSingleton<AuthService>(authService);
  });
  tearDown(() => sl.unregister<AuthService>());

  VerifyEmailNotifier startNotifier() => VerifyEmailNotifier(
        deleteOnCancel: true,
        verificationEmailSent: true,
        onFinished: results.add,
        isBackGestureInProgress: () => backGestureInProgress,
      )..start();

  testWidgets('자동 확인 간격은 3·5·8초로 늘어난다', (tester) async {
    final notifier = startNotifier();

    for (final secs in [3, 5, 8]) {
      await tester.pump(Duration(seconds: secs - 1));
      verifyNever(() => authService.completeVerifiedLogin());
      await tester.pump(const Duration(seconds: 1));
      verify(() => authService.completeVerifiedLogin()).called(1);
    }

    notifier.dispose();
  });

  testWidgets('밀어서 뒤로가는 중에는 확인하지 않고 다음 차례로 미룬다', (tester) async {
    final notifier = startNotifier();
    backGestureInProgress = true;

    await tester.pump(const Duration(seconds: 3));
    verifyNever(() => authService.completeVerifiedLogin());

    backGestureInProgress = false;
    await tester.pump(const Duration(seconds: 3));
    verify(() => authService.completeVerifiedLogin()).called(1);

    notifier.dispose();
  });

  testWidgets('계정 정리가 실패하면 화면을 닫지 않고 자동 확인을 이어간다', (tester) async {
    when(() => authService.cancelUnverifiedSignup())
        .thenAnswer((_) async => throw Exception('delete failed'));
    final notifier = startNotifier();

    await notifier.changeEmail();

    expect(results, isEmpty);
    expect(notifier.isBusy, isFalse);
    await tester.pump(const Duration(seconds: 3));
    verify(() => authService.completeVerifiedLogin()).called(1);

    notifier.dispose();
  });

  testWidgets('재발송이 실패하면 예외를 올리고 다시 보낼 수 있게 한다', (tester) async {
    when(() => authService.resendVerificationEmail())
        .thenAnswer((_) async => throw Exception('too many requests'));
    final notifier = startNotifier();
    expect(notifier.canResend, isFalse);
    await tester.pump(const Duration(seconds: 60));
    expect(notifier.canResend, isTrue);

    await expectLater(notifier.resend(), throwsException);

    expect(notifier.canResend, isTrue);
    notifier.dispose();
  });
}
