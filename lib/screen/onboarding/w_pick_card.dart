import 'package:cached_network_image/cached_network_image.dart';
import 'package:feple/common/common.dart';
import 'package:feple/common/constant/app_dimensions.dart';
import 'package:feple/common/util/responsive_size.dart';
import 'package:feple/common/widget/w_skeleton_box.dart';
import 'package:feple/screen/onboarding/w_pick_added_badge.dart';
import 'package:flutter/material.dart';

/// 아티스트/페스티벌 선택 화면의 카드. [onTap]이 null이면 고를 수 없다.
class PickCard extends StatelessWidget {
  final String imageUrl;
  final String name;

  /// 사진의 가로÷세로 비율.
  final double imageAspectRatio;
  final int memCacheWidth;
  final IconData fallbackIcon;
  final bool selected;

  /// 이미 팔로우·찜한 항목인지. true면 [addedLabel]을 사진 위에 겹쳐 보여준다.
  final bool added;
  final String addedLabel;
  final VoidCallback? onTap;

  const PickCard({
    super.key,
    required this.imageUrl,
    required this.name,
    required this.imageAspectRatio,
    required this.memCacheWidth,
    required this.fallbackIcon,
    required this.selected,
    required this.added,
    required this.addedLabel,
    required this.onTap,
  });

  Widget _buildImage(BuildContext context, AbstractThemeColors colors) {
    return AspectRatio(
      aspectRatio: imageAspectRatio,
      child: Stack(
        children: [
          Positioned.fill(child: _buildPhoto(colors)),
          if (added)
            Positioned.fill(
              child: PickAddedBadge(label: addedLabel),
            ),
          if (selected)
            Positioned(top: 6, right: 6, child: _buildCheck(context, colors)),
        ],
      ),
    );
  }

  Widget _buildPhoto(AbstractThemeColors colors) {
    return AnimatedContainer(
      duration: AppDimens.animFast,
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(AppDimens.cardRadiusTiny),
        border: Border.all(
          color: selected ? colors.activate : Colors.transparent,
          width: 2.5,
        ),
      ),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(AppDimens.radiusMedium),
        child: CachedNetworkImage(
          imageUrl: imageUrl,
          fit: BoxFit.cover,
          memCacheWidth: memCacheWidth,
          placeholder: (_, _) =>
              const SkeletonBox(height: double.infinity),
          errorWidget: (_, _, _) => Container(
            color: colors.activate.withValues(alpha: 0.08),
            child: Icon(
              fallbackIcon,
              color: colors.activate,
              size: 36,
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildCheck(BuildContext context, AbstractThemeColors colors) {
    final size = ResponsiveSize(context).w(22);
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(color: colors.activate, shape: BoxShape.circle),
      child: Icon(
        Icons.check_rounded,
        color: Theme.of(context).colorScheme.onPrimary,
        size: size * (14 / 22),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.appColors;
    return GestureDetector(
      onTap: onTap,
      child: Column(
        children: [
          _buildImage(context, colors),
          const SizedBox(height: AppDimens.space6),
          Text(
            name,
            style: TextStyle(
              fontSize: AppDimens.fontSizeSm,
              fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
              color: selected ? colors.activate : colors.textTitle,
            ),
            textAlign: TextAlign.center,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
          ),
        ],
      ),
    );
  }
}
