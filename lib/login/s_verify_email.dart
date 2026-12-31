import 'package:feple/common/common.dart';
import 'package:feple/common/util/app_route.dart';
import 'package:feple/common/util/confirm_dialog.dart';
import 'package:feple/common/util/responsive_size.dart';
import 'package:feple/common/widget/w_auth_header_text.dart';
import 'package:feple/common/widget/w_icon_circle.dart';
import 'package:feple/common/widget/w_loading_button.dart';
import 'package:feple/injection.dart';
import 'package:feple/login/w_auth_back_app_bar.dart';
import 'package:feple/login/w_centered_error_text.dart';
import 'package:feple/model/auth_flow_result.dart';
import 'package:feple/service/auth_service.dart';
import 'package:feple/common/constant/app_dimensions.dart';
import 'package:flutter/material.dart';

class VerifyEmailScreen extends StatefulWidget {
  final String email;

  /// true: 신규 가입 계정 — 취소 시 Firebase 계정 삭제
  /// false: 기존 미인증 계정 — 취소 시 signOut만
  final bool deleteOnCancel;

  /// 이 화면에 오기 전에 인증 메일이 실제로 발송됐는지. false면 "보냈습니다"
  /// 대신 발송 실패를 알리고 재발송을 안내한다 — 발송에 실패해도 이 화면까지는
  /// 와야 쿨다운 뒤 재발송·인증 완료 확인을 할 수 있다.
  final bool verificationEmailSent;

  const VerifyEmailScreen({
    super.key,
    required this.email,
    this.deleteOnCancel = false,
    this.verificationEmailSent = true,
  });

  @override
  State<VerifyEmailScreen> createState() => _VerifyEmailScreenState();
}

enum _VerifyAction {
  verifying,
  resending,
  goingBack(leavesScreen: true),
  canceling(leavesScreen: true),
  changingEmail(leavesScreen: true);

  const _VerifyAction({this.leavesScreen = false});

  /// 끝나면 이 화면이 닫히는 동작 — 진행 중에는 자동 확인을 새로 시작하지 않는다.
  final bool leavesScreen;
}

/// 인증 확인이 로그인으로 이어지지 못한 이유.
class _CheckFailure {
  const _CheckFailure(this.messageKey, {this.isFinal = false});

  final String messageKey;

  /// 다시 확인해도 결과가 같은 거부(정지·나이 제한) — 자동 확인을 멈춘다.
  final bool isFinal;
}

class _VerifyEmailScreenState extends State<VerifyEmailScreen> {
  static const _resendCooldownSecs = 60;
  // 인증 완료 폴링 간격(초) — 점점 늘려 마지막은 30초. 상한 이후로는 마지막 값 유지.
  static const _pollBackoffSecs = [3, 5, 8, 12, 20, 30];
  // 이 시간이 지나면 폴링을 멈춘다 — 사용자는 하단 "인증 완료 확인" 버튼으로 확인.
  static const _maxPollDuration = Duration(minutes: 5);

  Timer? _resendTimer;
  Timer? _pollTimer;
  int _pollAttempt = 0;
  DateTime? _pollStartedAt;
  bool _completed = false;
  bool _loginRefused = false;
  /// 이 화면의 라우트가 닫히기 시작했는지 — 닫히는 애니메이션 동안에는 아직 mounted다.
  bool _popped = false;
  int _cooldown = 0;
  /// 진행 중인 사용자 동작(없으면 null). 동작마다 bool을 두면 "다른 동작 진행 중"
  /// 조건을 버튼마다 나열해야 해서 하나가 빠지기 쉽다(로그인 화면 `_LoginMethod`와 같은 이유).
  _VerifyAction? _action;
  /// 재발송이 성공하면 뒤집힌다 — 그때부터는 "보냈습니다" 문구가 맞다.
  late bool _emailSent;
  // 폴링과 수동 "인증 완료 확인" 탭이 동시에 completeVerifiedLogin()을 호출하면
  // /auth/firebase 토큰 교환이 두 번 일어남 — 백엔드는 유저당 리프레시 토큰을
  // 1개만 유지하므로 두 응답 중 나중에 TokenStore에 저장되는 쪽이 서버가 이미
  // 무효화한 토큰일 수 있어 로그인 직후 세션이 깨질 수 있음. 이미 진행 중인 확인이
  // 있으면 새로 호출하지 않고 이 Future의 결과를 공유한다([_check]).
  Future<_CheckFailure?>? _inFlightCheck;
  String? _errorMessage;

  bool get _busy => _action != null;

  /// 이미 화면을 떠나는 중인지. 재발송·수동 확인 중에는 뒤로가기를 받아 떠날 수 있다.
  bool get _isLeaving => _action?.leavesScreen ?? false;

  void _setAction(_VerifyAction? action) => setState(() => _action = action);

  /// [action]을 끝낸다. 그 사이 뒤로가기가 이어받았으면 그대로 둔다.
  void _finishAction(_VerifyAction action) {
    if (_action == action) _setAction(null);
  }

  @override
  void initState() {
    super.initState();
    _emailSent = widget.verificationEmailSent;
    if (_emailSent) {
      _startResendCooldown();
    } else {
      // 나간 메일이 없으니 쿨다운으로 잠그지 않는다 — 안내가 가리키는 재발송
      // 버튼이 60초간 비활성이면 복구할 방법이 없다.
      _errorMessage = 'verify_email_send_failed_hint'.tr();
    }
    _startPolling();
  }

  @override
  void dispose() {
    _resendTimer?.cancel();
    _pollTimer?.cancel();
    super.dispose();
  }

  void _startResendCooldown() {
    setState(() => _cooldown = _resendCooldownSecs);
    _resendTimer?.cancel();
    _resendTimer = Timer.periodic(const Duration(seconds: 1), (t) {
      if (!mounted) { t.cancel(); return; }
      setState(() {
        _cooldown--;
        if (_cooldown <= 0) t.cancel();
      });
    });
  }

  void _startPolling() {
    _pollAttempt = 0;
    _pollStartedAt = DateTime.now();
    _scheduleNextPoll();
  }

  void _scheduleNextPoll() {
    _pollTimer?.cancel();
    if (!mounted || _completed || _loginRefused) return;
    if (_popped || _isLeaving) return;
    if (DateTime.now().difference(_pollStartedAt!) >= _maxPollDuration) return;
    final secs = _pollBackoffSecs[
        _pollAttempt.clamp(0, _pollBackoffSecs.length - 1)];
    _pollTimer = Timer(Duration(seconds: secs), () async {
      // 밀어서 뒤로가는 중에 확인을 시작하면 응답이 오기 전에 화면이 닫힐 수 있다.
      if (Navigator.of(context).userGestureInProgress) return _scheduleNextPoll();
      _pollAttempt++;
      final failure = await _check();
      if (!mounted) return;
      // 아직 미인증이거나 일시적인 실패면 조용히 다음 확인을 기다린다.
      if (failure != null && failure.isFinal) _showFailure(failure);
      _scheduleNextPoll();
    });
  }

  /// 인증을 확인하고, 끝났으면 로그인한 사용자를 넘기며 화면을 닫는다(null 반환).
  /// 이미 진행 중인 확인이 있으면 그 결과를 함께 기다린다. 예외를 던지지 않는다.
  Future<_CheckFailure?> _check() {
    final inFlight = _inFlightCheck;
    if (inFlight != null) return inFlight;
    final check = _completeVerification().whenComplete(() {
      _inFlightCheck = null;
      if (mounted) setState(() {});
    });
    // 확인하는 동안 화면이 바로 닫히지 않도록([PopScope.canPop]) 다시 그린다.
    setState(() { _inFlightCheck = check; });
    return check;
  }

  Future<_CheckFailure?> _completeVerification() async {
    try {
      final user = await sl<AuthService>().completeVerifiedLogin();
      if (user == null) return const _CheckFailure('verify_email_not_yet');
      _completed = true;
      _pollTimer?.cancel();
      if (mounted && !_popped) _returnResult(AuthFlowResult.verified(user));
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

  void _showFailure(_CheckFailure failure) => setState(() {
        if (failure.isFinal) _loginRefused = true;
        _errorMessage = failure.messageKey.tr();
      });

  Future<void> _onVerifyTapped() async {
    if (_busy) return;
    setState(() { _action = _VerifyAction.verifying; _errorMessage = null; });
    final failure = await _check();
    if (!mounted) return;
    if (failure != null) _showFailure(failure);
    _finishAction(_VerifyAction.verifying);
  }

  /// 결과를 push한 쪽에 넘기고 이 화면만 닫는다. setUser·스택 정리를 여기서
  /// 직접 하지 않는 이유는 [AuthFlowResult] 주석 참고.
  ///
  /// 폴링이 백그라운드에서 인증 완료를 감지하는 시점에 취소 확인 다이얼로그가
  /// 떠 있을 수 있어, 최상단이 아니라 **이 화면**을 닫아야 한다.
  void _returnResult(AuthFlowResult result) =>
      popRouteWithResult(context, result);

  Future<void> _onResendTapped() async {
    _setAction(_VerifyAction.resending);
    try {
      await sl<AuthService>().resendVerificationEmail();
      if (!mounted) return;
      _startResendCooldown();
      setState(() { _emailSent = true; _errorMessage = null; });
      context.showSuccessSnackbar('verification_email_resent'.tr());
    } catch (e) {
      debugPrint('[VerifyEmail] 재발송 실패: $e');
      if (mounted) context.showErrorSnackbar('unknown_error'.tr());
    } finally {
      if (mounted) _finishAction(_VerifyAction.resending);
    }
  }

  // deleteOnCancel(신규 가입 계정)이면 Firebase 계정 삭제, 아니면 signOut만
  Future<void> _deleteAccountOrSignOut() async {
    if (widget.deleteOnCancel) {
      await sl<AuthService>().cancelUnverifiedSignup();
    } else {
      await sl<AuthService>().signOut();
    }
  }

  /// 이 화면을 떠나는 공통 흐름: 자동 확인을 멈추고, 진행 중인 확인이 있으면 끝나길
  /// 기다린 뒤 [cleanUp]을 하고 [result]로 닫는다.
  ///
  /// 기다리지 않으면 토큰 교환이 화면이 닫힌 뒤 끝나 JWT만 저장되고 앱은 게스트로
  /// 남거나, 방금 지운 계정으로 로그인된다. 기다리는 사이 인증이 끝났으면 로그인이
  /// 우선이다 — 화면은 [_completeVerification]이 이미 닫았다.
  Future<void> _leave(
    _VerifyAction action, {
    Future<void> Function()? cleanUp,
    AuthFlowResult? result,
  }) async {
    if (_isLeaving) return;
    _setAction(action);
    _pollTimer?.cancel();
    await _inFlightCheck;
    if (!mounted || _completed) return;
    try {
      await cleanUp?.call();
      // 정리를 기다리는 사이 딥링크·FCM 화면이 위에 올라올 수 있다 — 최상단이 아니라
      // 이 화면을 닫는다([_returnResult]와 같은 이유).
      // 정리 중에 사용자가 먼저 뒤로갔으면 다시 닫지 않는다.
      if (mounted && !_popped) popRouteWithResult<AuthFlowResult?>(context, result);
    } catch (e) {
      debugPrint('[VerifyEmail] ${action.name} 처리 실패: $e');
      if (!mounted) return;
      _setAction(null);
      _scheduleNextPoll();
    }
  }

  /// 계정을 지우지 않고 이전 화면으로 돌아가는 안전한 경로 — "취소"/"이메일 변경"은
  /// 계정을 삭제하는 반면, 이쪽은 나중에 다시 인증을 완료할 수 있도록 그대로 둔다.
  Future<void> _onBack() => _leave(_VerifyAction.goingBack);

  Future<void> _onCancelTapped() async {
    final confirmed = await showConfirmDialog(
      context,
      title: 'verify_email_cancel_title'.tr(),
      content: 'verify_email_cancel_content'.tr(),
      confirmLabel: 'verify_email_cancel_confirm'.tr(),
    );
    if (!confirmed || !mounted) return;
    // 계정을 지웠거나 로그아웃했으니 인증 흐름은 여기서 끝 — 가입 폼으로
    // 돌아갈 이유가 없으므로, 중간 화면까지 함께 닫히도록 결과를 넘긴다.
    await _leave(
      _VerifyAction.canceling,
      cleanUp: _deleteAccountOrSignOut,
      result: const AuthFlowResult.aborted(),
    );
  }

  // 이메일 오타 시: 계정 삭제 후 회원가입 화면으로 복귀 (확인 없이 바로 진행).
  // 결과 없이(null) 닫아 가입 폼이 그대로 남게 한다.
  Future<void> _onChangeEmailTapped() =>
      _leave(_VerifyAction.changingEmail, cleanUp: _deleteAccountOrSignOut);

  /// 사용자가 확인 결과를 기다리는 중 — 직접 눌렀거나, 뒤로가기가 진행 중인 확인을
  /// 기다리는 경우.
  bool get _isWaitingForCheck =>
      _action == _VerifyAction.verifying ||
      (_action == _VerifyAction.goingBack && _inFlightCheck != null);

  @override
  Widget build(BuildContext context) {
    final colors = context.appColors;
    // 세로 간격은 화면 높이에 비례(기준 iPhone 14, 844pt) — 고정값으로 한 기기에만
    // 맞추지 않도록.
    final rs = ResponsiveSize(context);
    // 진행 중인 확인이 있을 때만 시스템 뒤로가기를 [_leave]로 돌린다 — 항상 막으면
    // iOS의 밀어서 뒤로가기가 꺼지고, 계정 정리가 늦어질 때 빠져나갈 길이 없다.
    return PopScope(
      canPop: _inFlightCheck == null,
      onPopInvokedWithResult: (didPop, _) {
        if (didPop) {
          _popped = true;
          _pollTimer?.cancel();
        } else {
          _onBack();
        }
      },
      child: Scaffold(
        backgroundColor: colors.backgroundMain,
        appBar: AuthBackAppBar(onBack: _isLeaving ? null : _onBack),
        body: SafeArea(
          child: Center(
            child: SingleChildScrollView(
              padding: EdgeInsets.symmetric(horizontal: 28, vertical: rs.h(20)),
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  const IconCircle(icon: Icons.mark_email_unread_rounded),
                  SizedBox(height: rs.h(20)),
                  _buildTextSection(colors),
                  SizedBox(height: rs.h(28)),
                  if (_errorMessage != null)
                    CenteredErrorText(
                      message: _errorMessage!,
                      padding: const EdgeInsets.only(bottom: AppDimens.space16),
                    ),
                  LoadingButton(
                    label: 'verify_email_done_btn'.tr(),
                    onPressed: _busy ? null : _onVerifyTapped,
                    isLoading: _isWaitingForCheck,
                    backgroundColor: colors.activate,
                  ),
                  SizedBox(height: rs.h(10)),
                  _buildResendButton(colors),
                  SizedBox(height: rs.h(20)),
                  if (widget.deleteOnCancel) _buildChangeEmailRow(colors),
                  _buildCancelButton(colors),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildTextSection(AbstractThemeColors colors) {
    final rs = ResponsiveSize(context);
    return Column(
      children: [
        AuthTitleText('verify_email_title'.tr(), textAlign: TextAlign.center),
        SizedBox(height: rs.h(10)),
        _buildEmailHighlighted(colors),
        // 발송 실패 상태에서는 "메일의 링크를 클릭하라"는 안내가 거짓이 된다 —
        // 그때 할 일은 _errorMessage의 재발송 안내가 담당한다.
        if (_emailSent) ...[
          SizedBox(height: rs.h(6)),
          Text(
            'verify_email_instruction'.tr(),
            style: TextStyle(
              fontSize: AppDimens.fontSizeSm,
              color: colors.textSecondary,
              height: 1.6,
            ),
            textAlign: TextAlign.center,
          ),
        ],
      ],
    );
  }

  // 이메일 주소를 bold + textTitle 색상으로 강조
  Widget _buildEmailHighlighted(AbstractThemeColors colors) {
    final translated = (_emailSent ? 'verify_email_sent_to' : 'verify_email_send_failed_to')
        .tr(args: [widget.email]);
    final emailIdx = translated.indexOf(widget.email);
    final baseStyle = TextStyle(
      fontSize: AppDimens.fontSizeMd,
      color: colors.textSecondary,
      fontWeight: FontWeight.w500,
      height: 1.6,
    );

    if (emailIdx == -1) {
      return Text(translated, style: baseStyle, textAlign: TextAlign.center);
    }

    return RichText(
      textAlign: TextAlign.center,
      text: TextSpan(
        style: baseStyle,
        children: [
          TextSpan(text: translated.substring(0, emailIdx)),
          TextSpan(
            text: widget.email,
            style: TextStyle(fontWeight: FontWeight.w700, color: colors.textTitle),
          ),
          TextSpan(text: translated.substring(emailIdx + widget.email.length)),
        ],
      ),
    );
  }

  Widget _buildResendButton(AbstractThemeColors colors) {
    final canResend = _cooldown <= 0 && !_busy;
    return OutlinedButton(
      onPressed: canResend ? _onResendTapped : null,
      style: OutlinedButton.styleFrom(
        foregroundColor: colors.activate,
        disabledForegroundColor: colors.textSecondary.withValues(alpha: 0.5),
        side: BorderSide(
          color: canResend
              ? colors.activate
              : colors.textSecondary.withValues(alpha: 0.3),
        ),
        minimumSize: const Size(double.infinity, 52),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(AppDimens.cardRadiusTiny)),
      ),
      child: Text(
        _cooldown > 0
            ? 'verify_email_resend_wait'.tr(args: [_cooldown.toString()])
            : 'verify_email_resend'.tr(),
        style: const TextStyle(fontWeight: FontWeight.w600, fontSize: AppDimens.fontSizeLg),
      ),
    );
  }

  Widget _buildChangeEmailRow(AbstractThemeColors colors) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 4),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Text(
            'verify_email_wrong_email'.tr(),
            style: TextStyle(color: colors.textSecondary, fontSize: AppDimens.fontSizeMd),
          ),
          _buildTextLoadingButton(
            label: 'verify_email_change_email'.tr(),
            onPressed: _busy ? null : _onChangeEmailTapped,
            isLoading: _action == _VerifyAction.changingEmail,
            colors: colors,
          ),
        ],
      ),
    );
  }

  Widget _buildCancelButton(AbstractThemeColors colors) {
    return _buildTextLoadingButton(
      label: 'verify_email_cancel'.tr(),
      onPressed: _busy ? null : _onCancelTapped,
      isLoading: _action == _VerifyAction.canceling,
      colors: colors,
    );
  }

  Widget _buildTextLoadingButton({
    required String label,
    required VoidCallback? onPressed,
    required bool isLoading,
    required AbstractThemeColors colors,
  }) {
    return TextButton(
      onPressed: onPressed,
      style: TextButton.styleFrom(
        foregroundColor: colors.textSecondary,
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
        tapTargetSize: MaterialTapTargetSize.padded,
      ),
      child: isLoading
          ? SizedBox(
              width: 16,
              height: 16,
              child: CircularProgressIndicator(strokeWidth: 2, color: colors.textSecondary),
            )
          : Text(label, style: TextStyle(fontSize: AppDimens.fontSizeMd)),
    );
  }
}
