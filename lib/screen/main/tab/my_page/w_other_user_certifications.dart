import 'package:feple/common/common.dart';
import 'package:feple/common/constant/app_dimensions.dart';
import 'package:feple/common/util/navigate_after_fetch.dart';
import 'package:feple/injection.dart';
import 'package:feple/model/certification_model.dart';
import 'package:feple/screen/main/tab/my_page/w_certification_badge.dart';
import 'package:feple/screen/main/tab/search/festival_information/f_festival_information.dart';
import 'package:feple/service/festival_service.dart';
import 'package:flutter/material.dart';

/// 타인 프로필 화면의 페스티벌 인증 뱃지 가로 목록.
/// [certifications]가 null이면 스켈레톤, 비어 있으면 안내, 있으면 목록.
/// 뱃지 탭 → 페스티벌 상세로 이동(fetch 중 로딩 오버레이는 이 위젯이 자체 관리).
class OtherUserCertifications extends StatefulWidget {
  final List<CertificationModel>? certifications;

  const OtherUserCertifications({super.key, required this.certifications});

  @override
  State<OtherUserCertifications> createState() =>
      _OtherUserCertificationsState();
}

class _OtherUserCertificationsState extends State<OtherUserCertifications> {
  final _festivalService = sl<FestivalService>();

  // 인증 카드 탭 → fetchById → 화면 전환까지 아무 피드백 없이 멈춰 보이는 걸 방지
  int? _navigatingFestivalId;

  @override
  Widget build(BuildContext context) {
    final colors = context.appColors;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _buildHeader(colors),
        const SizedBox(height: AppDimens.space12),
        CertificationBadgeList(
          certifications: widget.certifications,
          emptyState: _buildEmpty(colors),
          loadingFestivalId: _navigatingFestivalId,
          onTap: (cert) => _navigateToFestival(cert.festivalId),
        ),
      ],
    );
  }

  Widget _buildHeader(AbstractThemeColors colors) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 20),
      child: Row(
        children: [
          Icon(Icons.verified_rounded, color: colors.activate, size: 18),
          const SizedBox(width: AppDimens.space6),
          Text(
            'certification_badge'.tr(),
            style: TextStyle(
              fontSize: AppDimens.fontSizeMd,
              fontWeight: FontWeight.w700,
              color: colors.textTitle,
            ),
          ),
          if (widget.certifications case final certs?) ...[
            const SizedBox(width: AppDimens.space6),
            Text(
              '${certs.length}',
              style: TextStyle(
                fontSize: AppDimens.fontSizeSm,
                fontWeight: FontWeight.w600,
                color: colors.textSecondary,
              ),
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildEmpty(AbstractThemeColors colors) {
    return Center(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(Icons.workspace_premium_outlined,
              size: 32, color: colors.activate.withValues(alpha: 0.4)),
          const SizedBox(height: AppDimens.space8),
          Text(
            'no_certification'.tr(),
            style: TextStyle(
                fontSize: AppDimens.fontSizeSm, color: colors.textSecondary),
          ),
        ],
      ),
    );
  }

  Future<void> _navigateToFestival(int festivalId) async {
    if (_navigatingFestivalId != null) return;
    await navigateAfterFetch(
      context,
      fetch: () => _festivalService.fetchById(festivalId),
      builder: (festival) => FestivalInformationFragment(poster: festival),
      setLoading: (v) {
        if (mounted) {
          setState(() => _navigatingFestivalId = v ? festivalId : null);
        }
      },
      errorTag: 'OtherUserProfile',
      awaitNavigation: false,
    );
  }
}
