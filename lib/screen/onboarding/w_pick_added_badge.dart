import 'package:feple/common/common.dart';
import 'package:feple/common/constant/app_dimensions.dart';
import 'package:flutter/material.dart';

/// 선택 카드 사진 위에 겹쳐 "이미 팔로우·찜한 항목"임을 알리는 막과 라벨.
class PickAddedBadge extends StatelessWidget {
  final String label;

  const PickAddedBadge({super.key, required this.label});

  @override
  Widget build(BuildContext context) {
    final colors = context.appColors;
    return Container(
      alignment: Alignment.center,
      padding: const EdgeInsets.all(AppDimens.space6),
      decoration: BoxDecoration(
        color: colors.backgroundMain.withValues(alpha: 0.6),
        borderRadius: BorderRadius.circular(AppDimens.cardRadiusTiny),
      ),
      child: Text(
        label,
        textAlign: TextAlign.center,
        style: TextStyle(
          fontSize: AppDimens.fontSizeSm,
          fontWeight: FontWeight.w700,
          color: colors.textTitle,
        ),
      ),
    );
  }
}
