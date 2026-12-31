import 'package:feple/common/common.dart';
import 'package:feple/common/util/app_route.dart';
import 'package:feple/common/util/confirm_dialog.dart';
import 'package:feple/common/util/responsive_size.dart';
import 'package:feple/common/widget/w_auth_header_text.dart';
import 'package:feple/common/widget/w_icon_circle.dart';
import 'package:feple/common/widget/w_loading_button.dart';
import 'package:feple/login/verify_email_notifier.dart';
import 'package:feple/login/w_auth_back_app_bar.dart';
import 'package:feple/login/w_centered_error_text.dart';
import 'package:feple/model/auth_flow_result.dart';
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

class _VerifyEmailScreenState extends State<VerifyEmailScreen> {
  late final VerifyEmailNotifier _notifier;

  @override
  void initState() {
    super.initState();
    _notifier = VerifyEmailNotifier(
      deleteOnCancel: widget.deleteOnCancel,
      verificationEmailSent: widget.verificationEmailSent,
      onFinished: _returnResult,
      isBackGestureInProgress: () =>
          Navigator.of(context).userGestureInProgress,
    )..start();
  }

  @override
  void dispose() {
    _notifier.dispose();
    super.dispose();
  }

  /// 결과를 push한 쪽에 넘기고 이 화면만 닫는다. setUser·스택 정리를 여기서
  /// 직접 하지 않는 이유는 [AuthFlowResult] 주석 참고.
  ///
  /// 폴링이 인증 완료를 감지하거나 계정 정리가 끝나는 시점에 취소 확인 다이얼로그나
  /// 딥링크·FCM 화면이 위에 떠 있을 수 있어, 최상단이 아니라 **이 화면**을 닫아야 한다.
  void _returnResult(AuthFlowResult? result) =>
      popRouteWithResult<AuthFlowResult?>(context, result);

  Future<void> _onResendTapped() async {
    // 같은 프레임의 두 번째 탭 — 보내지 않았는데 성공 안내가 뜨지 않게 한다.
    if (!_notifier.canResend) return;
    try {
      await _notifier.resend();
      if (mounted) context.showSuccessSnackbar('verification_email_resent'.tr());
    } catch (e) {
      debugPrint('[VerifyEmail] 재발송 실패: $e');
      if (mounted) context.showErrorSnackbar('unknown_error'.tr());
    }
  }

  Future<void> _onCancelTapped() async {
    final confirmed = await showConfirmDialog(
      context,
      title: 'verify_email_cancel_title'.tr(),
      content: 'verify_email_cancel_content'.tr(),
      confirmLabel: 'verify_email_cancel_confirm'.tr(),
    );
    if (confirmed && mounted) await _notifier.cancel();
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
        listenable: _notifier,
        builder: (context, _) => _buildScreen(context),
      );

  Widget _buildScreen(BuildContext context) {
    final colors = context.appColors;
    // 세로 간격은 화면 높이에 비례(기준 iPhone 14, 844pt) — 고정값으로 한 기기에만
    // 맞추지 않도록.
    final rs = ResponsiveSize(context);
    // 진행 중인 확인이 있을 때만 시스템 뒤로가기를 notifier로 돌린다 — 항상 막으면
    // iOS의 밀어서 뒤로가기가 꺼지고, 계정 정리가 늦어질 때 빠져나갈 길이 없다.
    return PopScope(
      canPop: !_notifier.isChecking,
      onPopInvokedWithResult: (didPop, _) {
        if (didPop) {
          _notifier.markScreenClosed();
        } else {
          _notifier.goBack();
        }
      },
      child: Scaffold(
        backgroundColor: colors.backgroundMain,
        appBar: AuthBackAppBar(onBack: _notifier.isLeaving ? null : _notifier.goBack),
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
                  if (_notifier.errorKey case final errorKey?)
                    CenteredErrorText(
                      message: errorKey.tr(),
                      padding: const EdgeInsets.only(bottom: AppDimens.space16),
                    ),
                  LoadingButton(
                    label: 'verify_email_done_btn'.tr(),
                    onPressed: _notifier.isBusy ? null : _notifier.verify,
                    isLoading: _notifier.isWaitingForCheck,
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
        // 그때 할 일은 errorKey의 재발송 안내가 담당한다.
        if (_notifier.emailSent) ...[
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
    final translated = (_notifier.emailSent ? 'verify_email_sent_to' : 'verify_email_send_failed_to')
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
    final canResend = _notifier.canResend;
    final cooldown = _notifier.cooldown;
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
        cooldown > 0
            ? 'verify_email_resend_wait'.tr(args: [cooldown.toString()])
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
            onPressed: _notifier.isBusy ? null : _notifier.changeEmail,
            isLoading: _notifier.action == VerifyEmailAction.changingEmail,
            colors: colors,
          ),
        ],
      ),
    );
  }

  Widget _buildCancelButton(AbstractThemeColors colors) {
    return _buildTextLoadingButton(
      label: 'verify_email_cancel'.tr(),
      onPressed: _notifier.isBusy ? null : _onCancelTapped,
      isLoading: _notifier.action == VerifyEmailAction.canceling,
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
