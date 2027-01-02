import 'package:feple/common/common.dart';
import 'package:feple/common/constant/app_dimensions.dart';
import 'package:flutter/material.dart';

/// 목록을 맨 위로 올리는 작은 버튼. 언제 보여줄지는 화면이
/// [AppDimens.scrollToTopThreshold]로 판단한다.
class ScrollToTopButton extends StatelessWidget {
  final ScrollController controller;

  /// 탭 화면들이 동시에 살아 있으므로 화면마다 달라야 한다.
  final String heroTag;

  const ScrollToTopButton({
    super.key,
    required this.controller,
    required this.heroTag,
  });

  @override
  Widget build(BuildContext context) {
    final colors = context.appColors;
    return FloatingActionButton.small(
      heroTag: heroTag,
      onPressed: () => controller.animateTo(
        0,
        duration: AppDimens.animNormal,
        curve: Curves.easeOut,
      ),
      backgroundColor: colors.surface,
      foregroundColor: colors.textTitle,
      elevation: 6,
      child: const Icon(Icons.arrow_upward_rounded, size: 20),
    );
  }
}
