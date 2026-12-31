import 'dart:async';

import 'package:feple/common/safe_change_notifier.dart';
import 'package:feple/injection.dart';
import 'package:feple/model/auth_flow_result.dart';
import 'package:feple/service/auth_service.dart';
import 'package:flutter/foundation.dart';

/// 인증 화면에서 한 번에 하나만 진행되는 사용자 동작.
enum VerifyEmailAction {
  verifying,
  resending,
  goingBack(leavesScreen: true),
  canceling(leavesScreen: true),
  changingEmail(leavesScreen: true);

  const VerifyEmailAction({this.leavesScreen = false});

  /// 끝나면 화면이 닫히는 동작 — 진행 중에는 자동 확인을 새로 시작하지 않는다.
  final bool leavesScreen;
}

/// 인증 확인이 로그인으로 이어지지 못한 이유.
class _CheckFailure {
  const _CheckFailure(this.messageKey, {this.isFinal = false});

  final String messageKey;

  /// 다시 확인해도 결과가 같은 거부(정지·나이 제한) — 자동 확인을 멈춘다.
  final bool isFinal;
}

/// 이메일 인증 화면의 상태 — 인증 완료 확인(자동·수동), 재발송 쿨다운, 화면 이탈.
///
/// 셋을 나누지 않는 이유: 화면을 떠날 때는 자동 확인을 멈추고 진행 중인 확인을
/// 기다려야 해서([_leave]) 서로의 상태를 알아야 한다.
class VerifyEmailNotifier extends SafeChangeNotifier {
  VerifyEmailNotifier({
    required this.deleteOnCancel,
    required bool verificationEmailSent,
    required this.onFinished,
    required this.isBackGestureInProgress,
  }) : _emailSent = verificationEmailSent;

  static const _resendCooldownSecs = 60;
  // 인증 완료 폴링 간격(초) — 점점 늘려 마지막은 30초. 상한 이후로는 마지막 값 유지.
  static const _pollBackoffSecs = [3, 5, 8, 12, 20, 30];
  // 이 시간이 지나면 폴링을 멈춘다 — 사용자는 하단 "인증 완료 확인" 버튼으로 확인.
  static const _maxPollDuration = Duration(minutes: 5);

  /// true면 떠날 때 Firebase 계정을 지우고, false면 로그아웃만 한다.
  final bool deleteOnCancel;

  /// 화면을 닫을 때가 되면 한 번 부른다. 가입 폼으로 돌아가는 이탈은 null.
  final void Function(AuthFlowResult? result) onFinished;

  /// 사용자가 화면을 밀어서 뒤로가는 중인지.
  final bool Function() isBackGestureInProgress;

  final _authService = sl<AuthService>();

  Timer? _resendTimer;
  Timer? _pollTimer;
  int _pollAttempt = 0;
  DateTime? _pollStartedAt;
  bool _completed = false;
  bool _loginRefused = false;

  /// 화면의 라우트가 닫히기 시작했는지 — 닫히는 애니메이션 동안에는 아직 dispose 전이다.
  bool _screenClosed = false;

  // 폴링과 수동 "인증 완료 확인" 탭이 동시에 completeVerifiedLogin()을 호출하면
  // /auth/firebase 토큰 교환이 두 번 일어남 — 백엔드는 유저당 리프레시 토큰을
  // 1개만 유지하므로 두 응답 중 나중에 TokenStore에 저장되는 쪽이 서버가 이미
  // 무효화한 토큰일 수 있어 로그인 직후 세션이 깨질 수 있음. 이미 진행 중인 확인이
  // 있으면 새로 호출하지 않고 이 Future의 결과를 공유한다([_check]).
  Future<_CheckFailure?>? _inFlightCheck;

  /// 진행 중인 사용자 동작(없으면 null). 동작마다 bool을 두면 "다른 동작 진행 중"
  /// 조건을 버튼마다 나열해야 해서 하나가 빠지기 쉽다(로그인 화면 `_LoginMethod`와 같은 이유).
  VerifyEmailAction? _action;
  VerifyEmailAction? get action => _action;

  int _cooldown = 0;

  /// 재발송할 수 있을 때까지 남은 초.
  int get cooldown => _cooldown;

  /// 재발송이 성공하면 뒤집힌다 — 그때부터는 "보냈습니다" 문구가 맞다.
  bool _emailSent;
  bool get emailSent => _emailSent;

  String? _errorKey;

  /// 화면에 띄울 안내 문구의 i18n 키.
  String? get errorKey => _errorKey;

  bool get isBusy => _action != null;

  /// 이미 화면을 떠나는 중인지. 재발송·수동 확인 중에는 뒤로가기를 받아 떠날 수 있다.
  bool get isLeaving => _action?.leavesScreen ?? false;

  bool get isChecking => _inFlightCheck != null;

  /// 사용자가 확인 결과를 기다리는 중 — 직접 눌렀거나, 뒤로가기가 진행 중인 확인을
  /// 기다리는 경우.
  bool get isWaitingForCheck =>
      _action == VerifyEmailAction.verifying ||
      (_action == VerifyEmailAction.goingBack && isChecking);

  bool get canResend => _cooldown <= 0 && !isBusy;

  /// 화면이 열릴 때 한 번 부른다 — 쿨다운과 자동 확인을 시작한다.
  void start() {
    if (_emailSent) {
      _startResendCooldown();
    } else {
      // 나간 메일이 없으니 쿨다운으로 잠그지 않는다 — 안내가 가리키는 재발송
      // 버튼이 60초간 비활성이면 복구할 방법이 없다.
      _errorKey = 'verify_email_send_failed_hint';
    }
    _pollStartedAt = DateTime.now();
    _scheduleNextPoll();
  }

  @override
  void dispose() {
    _resendTimer?.cancel();
    _pollTimer?.cancel();
    super.dispose();
  }

  /// 화면의 라우트가 닫히기 시작했을 때 부른다.
  void markScreenClosed() {
    _screenClosed = true;
    _pollTimer?.cancel();
  }

  Future<void> verify() async {
    if (isBusy) return;
    _action = VerifyEmailAction.verifying;
    _errorKey = null;
    safeNotify();
    final failure = await _check();
    if (failure != null) _showFailure(failure);
    _finishAction(VerifyEmailAction.verifying);
  }

  /// 인증메일을 다시 보낸다. 실패하면 예외를 그대로 올린다.
  Future<void> resend() async {
    if (!canResend) return;
    _setAction(VerifyEmailAction.resending);
    try {
      await _authService.resendVerificationEmail();
      if (isDisposed) return;
      _emailSent = true;
      _errorKey = null;
      _startResendCooldown();
    } finally {
      _finishAction(VerifyEmailAction.resending);
    }
  }

  /// 계정을 지우지 않고 이전 화면으로 돌아가는 안전한 경로 — [cancel]·[changeEmail]은
  /// 계정을 삭제하는 반면, 이쪽은 나중에 다시 인증을 완료할 수 있도록 그대로 둔다.
  Future<void> goBack() => _leave(VerifyEmailAction.goingBack);

  /// 계정을 지웠거나 로그아웃했으니 인증 흐름은 여기서 끝 — 가입 폼으로 돌아갈
  /// 이유가 없으므로, 중간 화면까지 함께 닫히도록 결과를 넘긴다.
  Future<void> cancel() => _leave(
        VerifyEmailAction.canceling,
        cleanUp: _deleteAccountOrSignOut,
        result: const AuthFlowResult.aborted(),
      );

  /// 이메일 오타 시: 계정을 정리하고 결과 없이(null) 닫아 가입 폼이 그대로 남게 한다.
  Future<void> changeEmail() => _leave(
        VerifyEmailAction.changingEmail,
        cleanUp: _deleteAccountOrSignOut,
      );

  void _setAction(VerifyEmailAction? action) {
    _action = action;
    safeNotify();
  }

  /// [action]을 끝낸다. 그 사이 뒤로가기가 이어받았으면 그대로 둔다.
  void _finishAction(VerifyEmailAction action) {
    if (_action == action) _setAction(null);
  }

  void _startResendCooldown() {
    _cooldown = _resendCooldownSecs;
    _resendTimer?.cancel();
    _resendTimer = Timer.periodic(const Duration(seconds: 1), (timer) {
      _cooldown--;
      if (_cooldown <= 0) timer.cancel();
      safeNotify();
    });
    safeNotify();
  }

  void _scheduleNextPoll() {
    _pollTimer?.cancel();
    if (isDisposed || _screenClosed || isLeaving) return;
    if (_completed || _loginRefused) return;
    if (DateTime.now().difference(_pollStartedAt!) >= _maxPollDuration) return;
    final secs = _pollBackoffSecs[
        _pollAttempt.clamp(0, _pollBackoffSecs.length - 1)];
    _pollTimer = Timer(Duration(seconds: secs), _poll);
  }

  Future<void> _poll() async {
    // 밀어서 뒤로가는 중에 확인을 시작하면 응답이 오기 전에 화면이 닫힐 수 있다.
    if (isBackGestureInProgress()) return _scheduleNextPoll();
    _pollAttempt++;
    final failure = await _check();
    // 아직 미인증이거나 일시적인 실패면 조용히 다음 확인을 기다린다.
    if (failure != null && failure.isFinal) _showFailure(failure);
    _scheduleNextPoll();
  }

  /// 인증을 확인하고, 끝났으면 로그인한 사용자를 넘기며 화면을 닫는다(null 반환).
  /// 이미 진행 중인 확인이 있으면 그 결과를 함께 기다린다. 예외를 던지지 않는다.
  Future<_CheckFailure?> _check() {
    final inFlight = _inFlightCheck;
    if (inFlight != null) return inFlight;
    final check = _completeVerification().whenComplete(() {
      _inFlightCheck = null;
      safeNotify();
    });
    _inFlightCheck = check;
    // 확인하는 동안 화면이 바로 닫히지 않도록([isChecking]) 알린다.
    safeNotify();
    return check;
  }

  Future<_CheckFailure?> _completeVerification() async {
    try {
      final user = await _authService.completeVerifiedLogin();
      if (user == null) return const _CheckFailure('verify_email_not_yet');
      _completed = true;
      _pollTimer?.cancel();
      _finish(AuthFlowResult.verified(user));
      return null;
    } on UserBannedException {
      return const _CheckFailure('account_banned_message', isFinal: true);
    } on AgeRestrictedException {
      return const _CheckFailure('age_gate_restricted_message', isFinal: true);
    } catch (e) {
      debugPrint('[VerifyEmail] completeVerifiedLogin 실패: $e');
      return const _CheckFailure('verify_email_check_failed');
    }
  }

  void _showFailure(_CheckFailure failure) {
    if (failure.isFinal) _loginRefused = true;
    _errorKey = failure.messageKey;
    safeNotify();
  }

  /// 화면을 떠나는 공통 흐름: 자동 확인을 멈추고, 진행 중인 확인이 있으면 끝나길
  /// 기다린 뒤 [cleanUp]을 하고 [result]로 닫는다.
  ///
  /// 기다리지 않으면 토큰 교환이 화면이 닫힌 뒤 끝나 JWT만 저장되고 앱은 게스트로
  /// 남거나, 방금 지운 계정으로 로그인된다. 기다리는 사이 인증이 끝났으면 로그인이
  /// 우선이다 — 화면은 [_completeVerification]이 이미 닫았다.
  Future<void> _leave(
    VerifyEmailAction action, {
    Future<void> Function()? cleanUp,
    AuthFlowResult? result,
  }) async {
    if (isLeaving) return;
    _setAction(action);
    _pollTimer?.cancel();
    await _inFlightCheck;
    if (isDisposed || _completed) return;
    try {
      await cleanUp?.call();
      _finish(result);
    } catch (e) {
      debugPrint('[VerifyEmail] ${action.name} 처리 실패: $e');
      _setAction(null);
      _scheduleNextPoll();
    }
  }

  Future<void> _deleteAccountOrSignOut() => deleteOnCancel
      ? _authService.cancelUnverifiedSignup()
      : _authService.signOut();

  /// 사용자가 먼저 뒤로가 이미 닫힌 화면이면 다시 닫지 않는다.
  void _finish(AuthFlowResult? result) {
    if (isDisposed || _screenClosed) return;
    onFinished(result);
  }
}
