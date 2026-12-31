import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

/// 소셜 로그인 원형 아이콘 버튼. [otherLoading]은 다른 수단의 로그인이 진행
/// 중이라는 뜻으로, 이 버튼을 흐리게 표시하고 탭을 막는다.
class SocialLoginButton extends StatelessWidget {
  const SocialLoginButton({
    super.key,
    required this.label,
    required this.isLoading,
    required this.otherLoading,
    required this.backgroundColor,
    required this.indicatorColor,
    required this.onPressed,
    required this.child,
    this.borderColor,
  });

  final String label;
  final bool isLoading;
  final bool otherLoading;
  final Color backgroundColor;
  final Color? borderColor;
  final Color indicatorColor;
  final VoidCallback onPressed;
  final Widget child;

  static const _size = 50.0;

  bool get _disabled => isLoading || otherLoading;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      label: label,
      button: true,
      child: IgnorePointer(
        ignoring: _disabled,
        child: Opacity(
          opacity: otherLoading ? 0.5 : 1.0,
          child: Material(
            color: backgroundColor,
            shape: CircleBorder(
              side: borderColor != null ? BorderSide(color: borderColor!) : BorderSide.none,
            ),
            child: InkWell(
              customBorder: const CircleBorder(),
              onTap: () {
                HapticFeedback.lightImpact();
                onPressed();
              },
              child: SizedBox(
                width: _size,
                height: _size,
                child: Center(
                  child: isLoading
                      ? SizedBox(
                          width: 20,
                          height: 20,
                          child: CircularProgressIndicator(
                            strokeWidth: 2,
                            color: indicatorColor,
                          ),
                        )
                      : child,
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
