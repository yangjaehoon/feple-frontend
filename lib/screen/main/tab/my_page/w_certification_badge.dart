import 'package:feple/common/common.dart';
import 'package:feple/common/constant/app_dimensions.dart';
import 'package:feple/common/util/responsive_size.dart';
import 'package:feple/common/widget/w_skeleton_box.dart';
import 'package:feple/common/widget/w_tap_loading_indicator.dart';
import 'package:feple/common/widget/w_tap_scale.dart';
import 'package:feple/model/certification_model.dart';
import 'package:feple/screen/main/tab/my_page/cert_status_style.dart';
import 'package:feple/screen/main/tab/my_page/w_certification_ring.dart';
import 'package:flutter/material.dart';

const _badgePadding = EdgeInsets.symmetric(horizontal: 6, vertical: 4);

/// 페스티벌 인증 배지 가로 목록. 내 마이페이지와 다른 사용자 프로필에서 공용으로 쓴다.
/// [certifications]가 null이면 스켈레톤, 비어 있으면 [emptyState]를 보여준다.
class CertificationBadgeList extends StatelessWidget {
  static const int _skeletonCount = 3;

  final List<CertificationModel>? certifications;
  final Widget emptyState;
  final ValueChanged<CertificationModel> onTap;

  /// 심사 상태 라벨 표시 여부. 승인된 것만 오는 목록에서는 끈다.
  final bool showStatus;

  /// 탭한 뒤 이동을 기다리는 페스티벌 — 해당 배지에 로딩을 표시한다.
  final int? loadingFestivalId;

  const CertificationBadgeList({
    super.key,
    required this.certifications,
    required this.emptyState,
    required this.onTap,
    this.showStatus = false,
    this.loadingFestivalId,
  });

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      height: ResponsiveSize(context).w(150),
      child: _buildContent(),
    );
  }

  Widget _buildContent() {
    final certs = certifications;
    if (certs == null) {
      return _buildStrip(
        _skeletonCount,
        (_) => _CertificationBadgeSkeleton(showStatus: showStatus),
      );
    }
    if (certs.isEmpty) return emptyState;
    return _buildStrip(certs.length, (index) {
      final cert = certs[index];
      return _CertificationBadge(
        cert: cert,
        showStatus: showStatus,
        isLoading: cert.festivalId == loadingFestivalId,
        onTap: () => onTap(cert),
      );
    });
  }

  Widget _buildStrip(int count, Widget Function(int index) itemBuilder) {
    return ListView.builder(
      scrollDirection: Axis.horizontal,
      padding: const EdgeInsets.symmetric(horizontal: 12),
      itemCount: count,
      itemBuilder: (_, index) => itemBuilder(index),
    );
  }
}

class _CertificationBadge extends StatelessWidget {
  final CertificationModel cert;
  final bool showStatus;
  final bool isLoading;
  final VoidCallback onTap;

  const _CertificationBadge({
    required this.cert,
    required this.showStatus,
    required this.isLoading,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final colors = context.appColors;
    final statusColor = cert.status.displayColor(colors);
    return TapScale(
      onTap: isLoading ? null : onTap,
      child: Padding(
        padding: _badgePadding,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            CertificationRing(
              imageUrl: cert.posterUrl,
              ringColor: statusColor,
              ringAlpha: cert.status == CertStatus.approved ? 0.6 : 0.3,
              overlay: isLoading ? const TapLoadingIndicator() : null,
            ),
            SizedBox(height: showStatus ? AppDimens.space4 : AppDimens.space6),
            _buildTitle(context, colors),
            if (showStatus) _buildStatusLabel(statusColor),
          ],
        ),
      ),
    );
  }

  Widget _buildTitle(BuildContext context, AbstractThemeColors colors) {
    return SizedBox(
      width: ResponsiveSize(context).w(106),
      child: Text(
        cert.displayFestivalTitle(context.isEnglish),
        style: TextStyle(
          fontSize: AppDimens.fontSizeXxs,
          fontWeight: FontWeight.w600,
          color: colors.textTitle,
        ),
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        textAlign: TextAlign.center,
      ),
    );
  }

  Widget _buildStatusLabel(Color statusColor) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
      decoration: BoxDecoration(
        color: statusColor.withValues(alpha: 0.15),
        borderRadius: BorderRadius.circular(AppDimens.cardRadius),
      ),
      child: Text(
        cert.status.labelKey.tr(),
        style: TextStyle(
          fontSize: AppDimens.fontSizeTiny,
          fontWeight: FontWeight.w600,
          color: statusColor,
        ),
      ),
    );
  }
}

class _CertificationBadgeSkeleton extends StatelessWidget {
  final bool showStatus;

  const _CertificationBadgeSkeleton({required this.showStatus});

  @override
  Widget build(BuildContext context) {
    final ringSize = CertificationRing.diameter(context);
    return Padding(
      padding: _badgePadding,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          SkeletonBox(
            width: ringSize,
            height: ringSize,
            borderRadius: BorderRadius.circular(ringSize / 2),
          ),
          const SizedBox(height: AppDimens.space6),
          const SkeletonBox(width: 72, height: 11),
          if (showStatus) ...[
            const SizedBox(height: AppDimens.space4),
            const SkeletonBox(
              width: 48,
              height: 10,
              borderRadius: BorderRadius.all(Radius.circular(20)),
            ),
          ],
        ],
      ),
    );
  }
}
