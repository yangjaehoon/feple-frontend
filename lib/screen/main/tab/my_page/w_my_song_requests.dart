import 'package:feple/common/common.dart';
import 'package:feple/common/widget/w_empty_state.dart';
import 'package:feple/common/widget/w_error_state.dart';
import 'package:feple/common/widget/w_skeleton_box.dart';
import 'package:feple/injection.dart';
import 'package:feple/model/song_request_model.dart';
import 'package:feple/provider/user_provider.dart';
import 'package:feple/screen/main/tab/home/w_home_section_header.dart';
import 'package:feple/screen/main/tab/my_page/my_page_section_navigation.dart';
import 'package:feple/screen/main/tab/my_page/s_song_request_list.dart';
import 'package:feple/screen/main/tab/my_page/w_section_see_all_button.dart';
import 'package:feple/service/song_request_service.dart';
import 'package:feple/common/util/navigation_guard.dart';
import 'package:feple/common/util/refresh_coordinator.dart';
import 'package:feple/common/util/section_content_loader.dart';
import 'package:feple/common/constant/app_dimensions.dart';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

const _previewCount = 3;

class MySongRequestsView extends StatefulWidget {
  const MySongRequestsView({super.key});

  @override
  State<MySongRequestsView> createState() => MySongRequestsViewState();
}

class MySongRequestsViewState extends State<MySongRequestsView>
    with
        NavigationGuard,
        RefreshableSection<MySongRequestsView>,
        SectionContentLoader<List<SongRequestModel>, MySongRequestsView>,
        MyPageSectionNavigation<MySongRequestsView> {
  final _service = sl<SongRequestService>();

  @override
  Future<List<SongRequestModel>> fetchContent() async {
    final userId = context.read<UserProvider>().currentUserId;
    // 로그아웃 정리 중 — 곧 이 화면이 사라진다
    if (userId == null) return const [];
    return _service.fetchAllMyRequests(userId);
  }

  Future<void> _openFullList() => openAndRefresh(const SongRequestListScreen());

  @override
  Widget build(BuildContext context) {
    final colors = context.appColors;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        HomeSectionHeader(
          title: 'song_request_history'.tr(),
          trailing: SectionSeeAllButton(
            onTap: isFirstLoading ? null : _openFullList,
          ),
        ),
        _buildContent(colors),
      ],
    );
  }

  Widget _buildContent(AbstractThemeColors colors) {
    final error = loadError;
    if (error != null) return _buildError(error);
    final items = content;
    if (items == null) return _buildSkeleton();
    if (items.isEmpty) return _buildEmpty();

    final preview = items.take(_previewCount).toList();
    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16),
          child: Column(
            children: [
              for (int i = 0; i < preview.length; i++) ...[
                SongRequestItem(req: preview[i], verticalPadding: 12),
                if (i < preview.length - 1)
                  Divider(height: 1, color: colors.listDivider),
              ],
            ],
          ),
        ),
        if (items.length > _previewCount)
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 4, 16, 4),
            child: InkWell(
              onTap: _openFullList,
              borderRadius: BorderRadius.circular(AppDimens.radiusSmall),
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 10),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    Text(
                      '+ ${items.length - _previewCount}',
                      style: TextStyle(
                        fontSize: AppDimens.fontSizeSm,
                        fontWeight: FontWeight.w600,
                        color: colors.textSecondary,
                      ),
                    ),
                    const SizedBox(width: AppDimens.space4),
                    Text(
                      'see_all'.tr(),
                      style: TextStyle(
                        fontSize: AppDimens.fontSizeSm,
                        fontWeight: FontWeight.w600,
                        color: colors.textSecondary,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
      ],
    );
  }

  Widget _buildEmpty() {
    return EmptyState(
      icon: Icons.music_off_rounded,
      title: 'song_request_no_history'.tr(),
    );
  }

  Widget _buildSkeleton() {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16),
      child: Column(
        children: List.generate(
          _previewCount,
          (index) => Padding(
            padding: const EdgeInsets.symmetric(vertical: 12),
            child: Row(
              children: const [
                SkeletonBox(
                  width: 20,
                  height: 20,
                  borderRadius: BorderRadius.all(Radius.circular(4)),
                ),
                SizedBox(width: AppDimens.space12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      SkeletonBox(height: 14),
                      SizedBox(height: AppDimens.space4),
                      SkeletonBox(width: 80, height: 11),
                    ],
                  ),
                ),
                SizedBox(width: AppDimens.space8),
                SkeletonBox(
                  width: 50,
                  height: 20,
                  borderRadius: BorderRadius.all(Radius.circular(12)),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildError(Object error) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 8),
      child: ErrorState.network(error, onRetry: retry),
    );
  }
}
