import 'dart:async';

import 'package:easy_localization/easy_localization.dart';
import 'package:feple/common/widget/w_app_text_field.dart';
import 'package:feple/login/s_forgot_password.dart';
import 'package:firebase_auth_platform_interface/firebase_auth_platform_interface.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../support/fake_firebase_auth.dart';
import 'login_test_harness.dart';

/// 메일 발송 응답을 테스트가 원하는 시점까지 붙잡아 두는 fake.
class _PendingResetAuthPlatform extends FakeFirebaseAuthPlatform {
  /// testWidgets 본문 안에서 만들어 넣어야 한다 — setUpAll에서 만들면 fake async
  /// 영역 밖의 Future라 `pump`로 완료가 전달되지 않는다.
  late Completer<void> response;
  int sendCount = 0;

  @override
  Future<void> sendPasswordResetEmail(
    String email, [
    ActionCodeSettings? actionCodeSettings,
  ]) {
    sendCount++;
    return response.future;
  }
}

// Firebase를 초기화해야 해서 s_forgot_password_test.dart와 나눈다 — 그쪽에는
// Firebase 미초기화 상태를 전제로 한 테스트가 있다.
void main() {
  late _PendingResetAuthPlatform fakeAuth;

  setUpAll(() async {
    TestWidgetsFlutterBinding.ensureInitialized();
    await setupFakeFirebaseCore();
    fakeAuth = _PendingResetAuthPlatform();
    FirebaseAuthPlatform.instance = fakeAuth;
  });

  setUp(setUpSecureStorageMock);
  tearDown(tearDownSecureStorageMock);

  testWidgets('전송 중 키보드 완료를 다시 눌러도 메일은 한 번만 보낸다', (tester) async {
    fakeAuth.response = Completer<void>();
    await pumpLoginScreen(
      tester,
      const ForgotPasswordScreen(initialEmail: 'user@example.com'),
    );
    final submit =
        tester.widget<AppTextField>(find.byType(AppTextField)).onSubmitted!;

    submit('');
    await tester.pump();
    submit('');
    await tester.pump();

    expect(fakeAuth.sendCount, 1);

    fakeAuth.response.complete();
    await tester.pumpAndSettle();
    expect(find.text('password_reset_sent_title'.tr()), findsOneWidget);
  });
}
