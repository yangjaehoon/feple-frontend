import 'package:feple/common/common.dart';
import 'package:feple/common/util/navigation_guard.dart';
import 'package:feple/common/util/refresh_coordinator.dart';
import 'package:feple/common/util/section_content_loader.dart';
import 'package:feple/common/util/responsive_size.dart';
import 'package:feple/common/widget/w_error_state.dart';
import 'package:feple/common/widget/w_tap_scale.dart';
import 'package:feple/screen/main/tab/home/w_home_section_header.dart';
import 'package:feple/screen/main/tab/my_page/my_page_section_navigation.dart';
import 'package:feple/screen/main/tab/my_page/w_section_see_all_button.dart';
import 'package:feple/common/widget/w_skeleton_box.dart';
import 'package:feple/model/certification_model.dart';
import 'package:feple/screen/main/tab/my_page/cert_status_style.dart';
import 'package:feple/screen/main/tab/my_page/s_certification_list.dart';
import 'package:feple/screen/main/tab/my_page/w_certification_ring.dart';
import 'package:feple/screen/main/tab/my_page/w_section_empty_state.dart';
import 'package:feple/injection.dart';
import 'package:feple/service/certification_service.dart';
import 'package:feple/common/constant/app_dimensions.dart';
import 'package:flutter/material.dart';

class FestivalCertificationWidget extends StatefulWidget {
  const FestivalCertificationWidget({super.key});

  @override
  State<FestivalCertificationWidget> createState() => FestivalCertificationWidgetState();
}

class FestivalCertificationWidgetState extends State<FestivalCertificationWidget>
    with
        NavigationGuard,
        RefreshableSection<FestivalCertificationWidget>,
        SectionContentLoader<List<CertificationModel>, FestivalCertificationWidget>,
        MyPageSectionNavigation<FestivalCertificationWidget> {
  final _certService = sl<CertificationService>();

  @override
  Future<List<CertificationModel>> fetchContent() =>
      _certService.getMyCertifications();

  Future<void> _openDetail() => openAndRefresh(const CertificationListScreen());

  @override
  Widget build(BuildContext context) {
    final colors = context.appColors;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        HomeSectionHeader(
          title: 'festival_certification'.tr(),
          trailing: SectionSeeAllButton(
            onTap: isFirstLoading ? null : _openDetail,
          ),
        ),
        if (loadError != null)
          ErrorState(message: 'load_error'.tr(), onRetry: retry)
        else
          SizedBox(
            height: ResponsiveSize(context).w(150),
            child: isFirstLoading
                ? _buildSkeletonList()
                : content!.isEmpty
                    ? _buildEmptyState()
                    : _buildCertList(colors),
          ),
      ],
    );
  }

  Widget _buildSkeletonList() {
    final ringSize = CertificationRing.diameter(context);
    return ListView.builder(
      scrollDirection: Axis.horizontal,
      padding: const EdgeInsets.symmetric(horizontal: 12),
      itemCount: 3,
      itemBuilder: (_, _) => Padding(
        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 4),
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
            const SizedBox(height: AppDimens.space4),
            const SkeletonBox(width: 48, height: 10, borderRadius: BorderRadius.all(Radius.circular(20))),
          ],
        ),
      ),
    );
  }

  Widget _buildEmptyState() {
    return SectionEmptyState(
      icon: Icons.workspace_premium_outlined,
      title: 'cert_no_history'.tr(),
      hint: 'cert_no_history_hint'.tr(),
      ctaLabel: 'cert_submit'.tr(),
      onCta: _openDetail,
    );
  }

  Widget _buildCertList(AbstractThemeColors colors) {
    // 승인된 것만 보여주면 대기중/거절만 있는 경우 "제출 이력이 없다"는
    // 빈 상태로 잘못 보임 — 상세 화면과 동일하게 모든 상태를 표시
    final certs = content!;
    return ListView.builder(
      scrollDirection: Axis.horizontal,
      padding: const EdgeInsets.symmetric(horizontal: 12),
      itemCount: certs.length,
      itemBuilder: (context, index) {
        return _buildCertItem(certs[index], context.isEnglish, colors);
      },
    );
  }

  Widget _buildCertItem(CertificationModel cert, bool isEnglish, AbstractThemeColors colors) {
    final isApproved = cert.status == CertStatus.approved;
    final ringColor = cert.status.displayColor(colors);

    return TapScale(
      onTap: _openDetail,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 4),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            CertificationRing(
              imageUrl: cert.posterUrl,
              ringColor: ringColor,
              ringAlpha: isApproved ? 0.6 : 0.3,
            ),
            const SizedBox(height: AppDimens.space4),
            SizedBox(
              width: ResponsiveSize(context).w(106),
              child: Text(
                cert.displayFestivalTitle(isEnglish),
                style: TextStyle(fontSize: AppDimens.fontSizeXxs, fontWeight: FontWeight.w600, color: colors.textTitle),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                textAlign: TextAlign.center,
              ),
            ),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
              decoration: BoxDecoration(
                color: ringColor.withValues(alpha: 0.15),
                borderRadius: BorderRadius.circular(AppDimens.cardRadius),
              ),
              child: Text(
                cert.status.labelKey.tr(),
                style: TextStyle(fontSize: AppDimens.fontSizeTiny, fontWeight: FontWeight.w600, color: ringColor),
              ),
            ),
          ],
        ),
      ),
    );
  }

}
