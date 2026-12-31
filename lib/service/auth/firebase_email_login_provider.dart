import 'package:feple/common/exception/auth_exchange_exception.dart';
import 'package:feple/common/exception/email_not_verified_exception.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/foundation.dart';

import '../../model/user_model.dart' as app;
import 'auth_token_exchanger.dart';
import 'firebase_id_token.dart';

/// Firebase 이메일/비밀번호 인증 관련 로그인·회원가입·인증메일 흐름.
class FirebaseEmailLoginProvider {
  FirebaseEmailLoginProvider(this._tokenExchanger);

  final AuthTokenExchanger _tokenExchanger;

  /// 인증 확인의 Firebase 호출 한 번을 기다리는 상한. 인증 화면은 진행 중인 확인이
  /// 끝나야 닫히므로, 응답 없는 네트워크에서 사용자가 갇히지 않게 한다.
  static const _verificationCheckTimeout = Duration(seconds: 10);

  Future<app.AppUser> login(String email, String password) async {
    final credential = await FirebaseAuth.instance
        .signInWithEmailAndPassword(email: email, password: password);
    final user = credential.user;
    if (user == null) {
      throw AuthExchangeException('email sign-in returned no user');
    }

    // 미인증이면 signOut하지 않고 세션을 유지한다 — VerifyEmailScreen이 이 세션으로 인증 완료를 확인한다.
    if (!user.emailVerified) {
      throw EmailNotVerifiedException(
        verificationEmailSent: await _trySendVerificationEmail(user),
      );
    }

    // force: true — 이메일 인증 후 세션이 재사용될 때 캐시된 토큰의
    // email_verified 클레임이 false일 수 있으므로 항상 최신 토큰 요청
    final idToken = await requireFirebaseIdToken(user, forceRefresh: true);
    return _tokenExchanger.exchangeFirebaseToken(idToken);
  }

  /// 미인증 계정의 인증메일 재발송 — 실패해도 던지지 않고 성공 여부만 돌려준다.
  ///
  /// 발송 실패(예: `too-many-requests`)를 그대로 올리면 로그인 화면이 그 에러만
  /// 띄우고 끝나, 인증 완료 폴링과 "인증 완료, 계속하기" 버튼이 있는
  /// `VerifyEmailScreen`에 들어갈 수 없다 — 메일함의 링크로 인증을 마쳐도 앱에서
  /// 이어갈 경로가 사라진다. 그래서 흐름은 그대로 두고, 발송 실패 사실만
  /// [EmailNotVerifiedException]에 실어 화면이 재발송을 안내하게 한다.
  Future<bool> _trySendVerificationEmail(User user) async {
    try {
      await user.sendEmailVerification();
      return true;
    } catch (e) {
      debugPrint('[Auth] 미인증 계정 인증메일 발송 실패: $e');
      return false;
    }
  }

  Future<void> register(String email, String password, String nickname) async {
    final credential = await FirebaseAuth.instance
        .createUserWithEmailAndPassword(email: email, password: password);

    final firebaseUser = credential.user;
    if (firebaseUser == null) {
      throw AuthExchangeException('createUser returned no user');
    }
    try {
      // 닉네임을 Firebase displayName에 저장 (이메일 인증 후 첫 로그인 시 백엔드에서 사용)
      await firebaseUser.updateDisplayName(nickname);
    } catch (e) {
      await _rollbackFailedRegistration(firebaseUser, e);
      rethrow;
    }
    try {
      // signOut하지 않는다 — VerifyEmailScreen이 이 세션으로 인증 완료를 확인한다.
      await firebaseUser.sendEmailVerification();
    } catch (e) {
      // 계정은 지우지 않는다 — 네트워크 순단 등 일시적 실패로 계정을 지우면 같은 이메일로
      // 재시도할 때마다 같은 이유로 또 지워지는 루프에 빠질 수 있다. 다만 실패를 삼키면
      // 호출자(SignupScreen)가 성공으로 오인해 인증메일이 오지 않은 VerifyEmailScreen으로
      // 넘어가 60초 재전송 쿨다운에 갇히므로, 계정만 보존하고 실패는 그대로 알린다 —
      // 재시도 시 이미 존재하는 계정이라 실패하면 로그인 화면에서 재로그인하면
      // login()이 인증메일을 다시 보낸다.
      debugPrint('[Auth] 인증메일 발송 실패: $e');
      rethrow;
    }
  }

  Future<void> _rollbackFailedRegistration(User firebaseUser, Object error) async {
    debugPrint('[Auth] 회원가입 실패, 계정 롤백: $error');
    try {
      await firebaseUser.delete();
    } catch (deleteError) {
      debugPrint('[Auth] 계정 롤백 실패: $deleteError');
    }
    await FirebaseAuth.instance.signOut();
  }

  /// 현재 Firebase 세션이 [email]의 **미인증** 계정인지.
  ///
  /// [register]는 signOut하지 않으므로, 인증 화면에서 뒤로 나와도 세션이 그대로
  /// 남는다. 같은 이메일로 다시 가입을 시도해 `email-already-in-use`가 났을 때
  /// "내가 방금 만든 미인증 계정"인지 판별하는 데 쓴다.
  bool isUnverifiedSessionFor(String email) {
    final user = FirebaseAuth.instance.currentUser;
    if (user == null || user.emailVerified) return false;
    final sessionEmail = user.email;
    if (sessionEmail == null) return false;
    return sessionEmail.toLowerCase() == email.trim().toLowerCase();
  }

  /// 이미 존재하는 내 미인증 계정으로 가입을 재시도한 경우의 복구.
  ///
  /// 이 경로에서는 [register]가 계정 생성 단계에서 `email-already-in-use`로 실패해
  /// **인증메일이 아직 나가지 않았고** displayName도 갱신되지 않았다. 닉네임을 바꿔
  /// 재시도했을 수 있으므로 displayName을 먼저 갱신한다 — 백엔드는 인증 후 첫 토큰
  /// 교환 때 이 값으로 User 행을 만든다.
  ///
  /// 인증메일 발송 실패는 [register]와 동일하게 그대로 전파한다. 삼키면 호출자가
  /// "메일을 보냈습니다"와 60초 재전송 쿨다운을 띄우는 화면으로 넘어가 버린다.
  Future<void> resumeUnverifiedSignup(String nickname) async {
    final user = FirebaseAuth.instance.currentUser;
    if (user == null) throw AuthExchangeException('no unverified session to resume');
    try {
      await user.updateDisplayName(nickname);
    } catch (e) {
      // 닉네임 갱신 실패는 인증 자체를 막지 않는다 — 기존 displayName으로 진행.
      debugPrint('[Auth] 재시도 중 닉네임 갱신 실패: $e');
    }
    await user.sendEmailVerification();
  }

  /// 세션이 없으면 던진다 — 조용히 성공으로 반환하면 호출 화면이 "보냈습니다"로
  /// 문구를 바꾸고 재전송 쿨다운까지 시작해, 실제로는 아무 메일도 나가지 않은 것을
  /// 사용자가 알 수 없다.
  Future<void> resendVerificationEmail() async {
    final user = FirebaseAuth.instance.currentUser;
    if (user == null) {
      throw AuthExchangeException('no session to resend verification email');
    }
    await user.sendEmailVerification();
  }

  Future<void> cancelUnverifiedSignup() async {
    try {
      await FirebaseAuth.instance.currentUser?.delete();
    } catch (e) {
      debugPrint('[Auth] 미인증 계정 삭제 실패: $e');
    }
    await FirebaseAuth.instance.signOut();
  }

  /// 이메일 인증이 끝났으면 로그인하고, 아직이면 null을 돌려준다.
  Future<app.AppUser?> completeVerifiedLogin() async {
    final user = FirebaseAuth.instance.currentUser;
    if (user == null) return null;
    await user.reload().timeout(_verificationCheckTimeout);
    final refreshed = FirebaseAuth.instance.currentUser;
    if (refreshed?.emailVerified != true) return null;
    // force: true로 최신 email_verified 클레임이 담긴 토큰 요청
    final idToken = await requireFirebaseIdToken(refreshed, forceRefresh: true)
        .timeout(_verificationCheckTimeout);
    return _tokenExchanger.exchangeFirebaseToken(idToken);
  }

  Future<void> sendPasswordReset(String email) async {
    await FirebaseAuth.instance.sendPasswordResetEmail(email: email);
  }
}
