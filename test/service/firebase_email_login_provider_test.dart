import 'dart:async';

import 'package:feple/common/exception/auth_exchange_exception.dart';
import 'package:feple/common/exception/email_not_verified_exception.dart';
import 'package:feple/model/user_model.dart' as app;
import 'package:feple/service/auth/auth_token_exchanger.dart';
import 'package:feple/service/auth/firebase_email_login_provider.dart';
import 'package:firebase_auth_platform_interface/firebase_auth_platform_interface.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';

import '../support/fake_firebase_auth.dart';

class MockAuthTokenExchanger extends Mock implements AuthTokenExchanger {}

/// 응답이 오지 않는 네트워크에서의 reload.
class _HangingReloadUser extends FakeUserPlatform {
  @override
  Future<void> reload() => Completer<void>().future;
}

void main() {
  late FakeFirebaseAuthPlatform fakeAuth;
  late MockAuthTokenExchanger mockExchanger;
  late FirebaseEmailLoginProvider provider;

  setUpAll(() async {
    TestWidgetsFlutterBinding.ensureInitialized();
    await setupFakeFirebaseCore();
    // FirebaseAuth.instance는 앱 이름별로 delegate를 캐싱하므로(_delegatePackingProperty
    // ??=), instance() 자체는 setUpAll에서 한 번만 설정하고 매 테스트에서는 같은 fake
    // 객체의 내부 상태만 초기화해야 캐싱을 우회할 수 있음.
    fakeAuth = FakeFirebaseAuthPlatform();
    FirebaseAuthPlatform.instance = fakeAuth;
  });

  setUp(() {
    fakeAuth.currentUser = null;
    fakeAuth.signOutCallCount = 0;
    fakeAuth.lastPasswordResetEmail = null;
    fakeAuth.onSignInWithEmailAndPassword = null;
    fakeAuth.onCreateUserWithEmailAndPassword = null;
    fakeAuth.onSignInWithCredential = null;
    mockExchanger = MockAuthTokenExchanger();
    provider = FirebaseEmailLoginProvider(mockExchanger);
  });

  group('FirebaseEmailLoginProvider.login', () {
    test('이메일 인증이 완료된 경우 토큰을 교환하고 AppUser를 반환한다', () async {
      final user = FakeUserPlatform(isEmailVerified: true);
      fakeAuth.onSignInWithEmailAndPassword = (email, password) async {
        return FakeUserCredentialPlatform(user);
      };
      when(() => mockExchanger.exchangeFirebaseToken(any()))
          .thenAnswer((_) async => app.AppUser(id: 1, nickname: 'tester'));

      final result = await provider.login('test@example.com', 'password');

      expect(result.id, 1);
      verify(() => mockExchanger.exchangeFirebaseToken('fake-id-token')).called(1);
    });

    test('이메일 인증이 안 된 경우 인증메일을 보내고 예외를 던진다', () async {
      final user = FakeUserPlatform(isEmailVerified: false);
      fakeAuth.onSignInWithEmailAndPassword = (email, password) async {
        return FakeUserCredentialPlatform(user);
      };

      await expectLater(
        provider.login('test@example.com', 'password'),
        throwsA(isA<EmailNotVerifiedException>().having(
          (e) => e.verificationEmailSent,
          'verificationEmailSent',
          isTrue,
        )),
      );
      expect(user.sendEmailVerificationCallCount, 1);
      verifyNever(() => mockExchanger.exchangeFirebaseToken(any()));
    });

    // 발송 실패를 그대로 올리면 로그인 화면이 그 에러만 띄우고 끝나 인증 화면에
    // 들어갈 수 없다 — 흐름은 유지하고 발송 실패 사실만 예외에 실어 보낸다.
    test('인증메일 발송이 실패해도 발송 여부만 알리고 같은 예외를 던진다', () async {
      final user = FakeUserPlatform(isEmailVerified: false)
        ..sendEmailVerificationThrows = true;
      fakeAuth.onSignInWithEmailAndPassword = (email, password) async {
        return FakeUserCredentialPlatform(user);
      };

      await expectLater(
        provider.login('test@example.com', 'password'),
        throwsA(isA<EmailNotVerifiedException>().having(
          (e) => e.verificationEmailSent,
          'verificationEmailSent',
          isFalse,
        )),
      );
      expect(user.sendEmailVerificationCallCount, 1);
      verifyNever(() => mockExchanger.exchangeFirebaseToken(any()));
    });
  });

  group('FirebaseEmailLoginProvider.register', () {
    test('성공하면 닉네임을 설정하고 인증메일을 보낸다', () async {
      final user = FakeUserPlatform();
      fakeAuth.onCreateUserWithEmailAndPassword = (email, password) async {
        return FakeUserCredentialPlatform(user);
      };

      await provider.register('test@example.com', 'password', '닉네임');

      expect(user.lastUpdatedProfile, {'displayName': '닉네임'});
      expect(user.sendEmailVerificationCallCount, 1);
      expect(fakeAuth.signOutCallCount, 0);
    });

    test('닉네임 설정 단계에서 실패하면 계정을 롤백(delete + signOut)하고 재전파한다', () async {
      final user = FakeUserPlatform()..updateProfileThrows = true;
      fakeAuth.onCreateUserWithEmailAndPassword = (email, password) async {
        return FakeUserCredentialPlatform(user);
      };

      await expectLater(
        provider.register('test@example.com', 'password', '닉네임'),
        throwsA(isA<Exception>()),
      );
      expect(fakeAuth.signOutCallCount, 1);
    });

    test('인증메일 발송 단계에서 실패하면 계정은 지우지 않고 예외만 재전파한다', () async {
      final user = FakeUserPlatform()..sendEmailVerificationThrows = true;
      fakeAuth.onCreateUserWithEmailAndPassword = (email, password) async {
        return FakeUserCredentialPlatform(user);
      };

      await expectLater(
        provider.register('test@example.com', 'password', '닉네임'),
        throwsA(isA<Exception>()),
      );
      expect(user.lastUpdatedProfile, {'displayName': '닉네임'});
      expect(fakeAuth.signOutCallCount, 0);
    });
  });

  group('FirebaseEmailLoginProvider.resendVerificationEmail', () {
    // 조용히 성공하면 인증 화면이 "보냈습니다"로 바뀌고 쿨다운까지 시작된다.
    test('로그인 상태가 아니면 예외를 던진다', () async {
      fakeAuth.currentUser = null;

      await expectLater(
        provider.resendVerificationEmail(),
        throwsA(isA<AuthExchangeException>()),
      );
    });

    test('로그인 상태면 인증메일을 재전송한다', () async {
      final user = FakeUserPlatform();
      fakeAuth.currentUser = user;

      await provider.resendVerificationEmail();

      expect(user.sendEmailVerificationCallCount, 1);
    });
  });

  group('FirebaseEmailLoginProvider.cancelUnverifiedSignup', () {
    test('계정을 삭제하고 로그아웃한다', () async {
      final user = FakeUserPlatform();
      fakeAuth.currentUser = user;

      await provider.cancelUnverifiedSignup();

      expect(fakeAuth.signOutCallCount, 1);
    });

    test('삭제가 실패해도 로그아웃은 진행한다', () async {
      final user = FakeUserPlatform(deleteThrows: true);
      fakeAuth.currentUser = user;

      await provider.cancelUnverifiedSignup();

      expect(fakeAuth.signOutCallCount, 1);
    });
  });

  group('FirebaseEmailLoginProvider.completeVerifiedLogin', () {
    test('로그인 상태가 아니면 null을 반환한다', () async {
      fakeAuth.currentUser = null;

      final result = await provider.completeVerifiedLogin();

      expect(result, isNull);
    });

    test('인증이 완료된 상태면 토큰을 교환하고 AppUser를 반환한다', () async {
      final user = FakeUserPlatform(isEmailVerified: true);
      fakeAuth.currentUser = user;
      when(() => mockExchanger.exchangeFirebaseToken(any()))
          .thenAnswer((_) async => app.AppUser(id: 2, nickname: 'tester2'));

      final result = await provider.completeVerifiedLogin();

      expect(result?.id, 2);
      expect(user.reloadCallCount, 1);
    });

    test('reload 후에도 미인증 상태면 null을 반환한다', () async {
      final user = FakeUserPlatform(isEmailVerified: false);
      fakeAuth.currentUser = user;

      final result = await provider.completeVerifiedLogin();

      expect(result, isNull);
    });

    testWidgets('reload 응답이 없으면 시간 초과로 끝내고 토큰을 교환하지 않는다', (tester) async {
      fakeAuth.currentUser = _HangingReloadUser();

      Object? error;
      unawaited(provider
          .completeVerifiedLogin()
          .then<void>((_) {}, onError: (Object e) => error = e));
      await tester.pump(const Duration(seconds: 10));
      await tester.pump();

      expect(error, isA<TimeoutException>());
      verifyNever(() => mockExchanger.exchangeFirebaseToken(any()));
    });
  });

  group('FirebaseEmailLoginProvider.sendPasswordReset', () {
    test('비밀번호 재설정 이메일을 요청한다', () async {
      await provider.sendPasswordReset('reset@example.com');

      expect(fakeAuth.lastPasswordResetEmail, 'reset@example.com');
    });
  });
}
