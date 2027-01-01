import 'package:feple/common/common.dart';
import 'package:feple/common/util/navigation_guard.dart';
import 'package:feple/common/util/refresh_coordinator.dart';
import 'package:feple/common/util/section_content_loader.dart';
import 'package:feple/common/widget/w_error_state.dart';
import 'package:feple/screen/main/tab/home/w_home_section_header.dart';
import 'package:feple/screen/main/tab/my_page/my_page_section_navigation.dart';
import 'package:feple/screen/main/tab/my_page/w_section_see_all_button.dart';
import 'package:feple/model/certification_model.dart';
import 'package:feple/screen/main/tab/my_page/s_certification_list.dart';
import 'package:feple/screen/main/tab/my_page/w_certification_badge.dart';
import 'package:feple/screen/main/tab/my_page/w_section_empty_state.dart';
import 'package:feple/injection.dart';
import 'package:feple/service/certification_service.dart';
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
          ErrorState.network(loadError!, onRetry: retry)
        else
          // 승인된 것만 보여주면 대기중/거절만 있는 경우 "제출 이력이 없다"는
          // 빈 상태로 잘못 보임 — 상세 화면과 동일하게 모든 상태를 표시
          CertificationBadgeList(
            certifications: content,
            emptyState: _buildEmptyState(),
            showStatus: true,
            onTap: (_) => _openDetail(),
          ),
      ],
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
}
