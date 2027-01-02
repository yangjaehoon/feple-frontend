import 'package:feple/common/common.dart';
import 'package:feple/common/constant/app_dimensions.dart';
import 'package:feple/common/widget/w_loading_button.dart';
import 'package:feple/screen/onboarding/w_onboarding_progress_dots.dart';
import 'package:flutter/material.dart';

/// 아티스트/페스티벌 선택 화면의 공용 틀 — 위쪽 제목, 가운데 목록([child]), 아래쪽
/// 선택 개수와 완료 버튼.
class PickScaffold extends StatelessWidget {
  final String title;
  final String subtitle;

  /// 온보딩 단계 표시에서 자신의 위치. null이면 표시하지 않는다.
  final int? progressDotIndex;
  final int selectedCount;

  /// 하나 이상 골랐을 때 버튼 위에 보여줄 문구.
  final String selectedLabel;
  final bool isSubmitting;
  final VoidCallback onSubmit;
  final Widget child;

  const PickScaffold({
    super.key,
    required this.title,
    required this.subtitle,
    required this.progressDotIndex,
    required this.selectedCount,
    required this.selectedLabel,
    required this.isSubmitting,
    required this.onSubmit,
    required this.child,
  });

  @override
  Widget build(BuildContext context) {
    final colors = context.appColors;
    return Scaffold(
      backgroundColor: colors.backgroundMain,
      body: SafeArea(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            _buildHeader(colors),
            Expanded(child: child),
            _buildBottomBar(colors),
          ],
        ),
      ),
    );
  }

  Widget _buildHeader(AbstractThemeColors colors) {
    final dotIndex = progressDotIndex;
    return Padding(
      padding: const EdgeInsets.fromLTRB(24, 24, 24, 0),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (dotIndex != null) ...[
            buildOnboardingProgressDots(colors, activeIndex: dotIndex),
            const SizedBox(height: AppDimens.space24),
          ],
          Text(
            title,
            style: TextStyle(
              fontSize: AppDimens.fontSizeDisplay,
              fontWeight: FontWeight.w800,
              color: colors.textTitle,
              height: 1.3,
            ),
          ),
          const SizedBox(height: AppDimens.space8),
          Text(
            subtitle,
            style: TextStyle(
              fontSize: AppDimens.fontSizeMd,
              color: colors.textSecondary,
              height: 1.5,
            ),
          ),
          const SizedBox(height: AppDimens.space20),
        ],
      ),
    );
  }

  Widget _buildBottomBar(AbstractThemeColors colors) {
    return Container(
      padding: const EdgeInsets.fromLTRB(24, 12, 24, 36),
      decoration: BoxDecoration(
        color: colors.backgroundMain,
        border: Border(top: BorderSide(color: colors.listDivider)),
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (selectedCount > 0) ...[
            _buildSelectedLabel(colors),
            const SizedBox(height: AppDimens.space12),
          ],
          LoadingButton(
            label: selectedCount == 0
                ? 'onboarding_pick_skip'.tr()
                : 'onboarding_start'.tr(),
            onPressed: onSubmit,
            isLoading: isSubmitting,
            backgroundColor: colors.activate,
            borderRadius: AppDimens.shapeButton,
          ),
        ],
      ),
    );
  }

  Widget _buildSelectedLabel(AbstractThemeColors colors) {
    return AnimatedContainer(
      duration: AppDimens.animFast,
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
      decoration: BoxDecoration(
        color: colors.activate.withValues(alpha: 0.1),
        borderRadius: BorderRadius.circular(AppDimens.cardRadius),
      ),
      child: Text(
        selectedLabel,
        style: TextStyle(
          fontSize: AppDimens.fontSizeSm,
          fontWeight: FontWeight.w600,
          color: colors.activate,
        ),
      ),
    );
  }
}
