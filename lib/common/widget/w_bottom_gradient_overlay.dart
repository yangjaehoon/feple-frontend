import 'package:flutter/material.dart';

/// 카드 사진 하단에 어두운 그라디언트를 깔고 그 위에 [child](이름)를 얹는다.
/// Stack의 자식으로 쓴다.
///
/// BackdropFilter(blur)는 쓰지 않는다 — 스크롤 중 매 프레임 GPU offscreen 합성을 유발한다.
class BottomGradientOverlay extends StatelessWidget {
  final EdgeInsetsGeometry padding;
  final Widget child;

  const BottomGradientOverlay({
    super.key,
    required this.padding,
    required this.child,
  });

  @override
  Widget build(BuildContext context) {
    return Positioned(
      bottom: 0,
      left: 0,
      right: 0,
      child: Container(
        padding: padding,
        decoration: BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.bottomCenter,
            end: Alignment.topCenter,
            colors: [
              Colors.black.withValues(alpha: 0.82),
              Colors.black.withValues(alpha: 0.0),
            ],
          ),
        ),
        child: child,
      ),
    );
  }
}
