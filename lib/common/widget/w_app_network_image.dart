import 'package:cached_network_image/cached_network_image.dart';
import 'package:feple/common/common.dart';
import 'package:feple/common/constant/app_dimensions.dart';
import 'package:feple/common/util/image_cache_key.dart';
import 'package:feple/common/widget/w_skeleton_box.dart';
import 'package:flutter/material.dart';

/// CachedNetworkImage 공통 래퍼.
/// placeholder → SkeletonBox, errorWidget → 아이콘 일관 적용
class AppNetworkImage extends StatelessWidget {
  final String? imageUrl;
  final BoxFit fit;
  final double? width;
  final double? height;
  final BorderRadius? borderRadius;
  final IconData errorIcon;
  final double errorIconSize;
  final String? semanticsLabel;
  final bool excludeFromSemantics;

  const AppNetworkImage({
    super.key,
    required this.imageUrl,
    this.fit = BoxFit.cover,
    this.width,
    this.height,
    this.borderRadius,
    this.errorIcon = Icons.broken_image_rounded,
    this.errorIconSize = 28,
    this.semanticsLabel,
    this.excludeFromSemantics = false,
  });

  @override
  Widget build(BuildContext context) {
    final url = imageUrl;

    Widget child;
    if (url == null || url.isEmpty) {
      child = _buildError(context);
    } else {
      child = CachedNetworkImage(
        imageUrl: url,
        cacheKey: signedImageCacheKey(url),
        fit: fit,
        width: width,
        height: height,
        memCacheWidth: width != null ? (width! * 2).round() : 400,
        fadeInDuration: AppDimens.animXFast,
        fadeOutDuration: AppDimens.animTapFeedback,
        placeholder: (context, url) => const SkeletonBox(
          height: double.infinity,
        ),
        errorWidget: (context, url, error) => _buildError(context),
      );
    }

    if (excludeFromSemantics) {
      child = ExcludeSemantics(child: child);
    } else if (semanticsLabel != null) {
      child = Semantics(label: semanticsLabel, image: true, child: child);
    }
    if (borderRadius != null) {
      return ClipRRect(borderRadius: borderRadius!, child: child);
    }
    return child;
  }

  Widget _buildError(BuildContext context) {
    final colors = context.appColors;
    return Container(
      width: width,
      height: height,
      color: colors.surface,
      child: Icon(
        errorIcon,
        size: errorIconSize,
        color: colors.textSecondary.withValues(alpha: 0.4),
      ),
    );
  }
}
