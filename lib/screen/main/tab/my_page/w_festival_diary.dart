import 'package:feple/common/common.dart';
import 'package:feple/common/constant/app_dimensions.dart';
import 'package:feple/common/widget/w_app_network_image.dart';
import 'package:feple/common/widget/w_error_state.dart';
import 'package:feple/common/widget/w_skeleton_box.dart';
import 'package:feple/common/widget/w_tap_scale.dart';
import 'package:feple/injection.dart';
import 'package:feple/model/festival_diary_model.dart';
import 'package:feple/screen/main/tab/home/w_home_section_header.dart';
import 'package:feple/screen/main/tab/my_page/my_page_section_navigation.dart';
import 'package:feple/screen/main/tab/my_page/s_festival_diary_list.dart';
import 'package:feple/screen/main/tab/my_page/w_section_empty_state.dart';
import 'package:feple/screen/main/tab/my_page/w_section_see_all_button.dart';
import 'package:feple/service/festival_diary_service.dart';
import 'package:flutter/material.dart';
import 'package:feple/common/util/navigation_guard.dart';
import 'package:feple/common/util/refresh_coordinator.dart';
import 'package:feple/common/util/section_content_loader.dart';
import 'package:feple/common/util/responsive_size.dart';

class FestivalDiaryWidget extends StatefulWidget {
  const FestivalDiaryWidget({super.key});

  @override
  State<FestivalDiaryWidget> createState() => FestivalDiaryWidgetState();
}

class FestivalDiaryWidgetState extends State<FestivalDiaryWidget>
    with
        NavigationGuard,
        RefreshableSection<FestivalDiaryWidget>,
        SectionContentLoader<List<FestivalDiaryModel>, FestivalDiaryWidget>,
        MyPageSectionNavigation<FestivalDiaryWidget> {
  final _diaryService = sl<FestivalDiaryService>();

  @override
  Future<List<FestivalDiaryModel>> fetchContent() => _diaryService.getMyDiaries();

  Future<void> _openList() => openAndRefresh(const FestivalDiaryListScreen());

  @override
  Widget build(BuildContext context) {
    final colors = context.appColors;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        HomeSectionHeader(
          title: 'festival_diary'.tr(),
          trailing: SectionSeeAllButton(onTap: isFirstLoading ? null : _openList),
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
                    : _buildDiaryList(colors),
          ),
      ],
    );
  }

  Widget _buildSkeletonList() {
    final size = ResponsiveSize(context).w(98);
    return ListView.builder(
      scrollDirection: Axis.horizontal,
      padding: const EdgeInsets.symmetric(horizontal: 12),
      itemCount: 3,
      itemBuilder: (_, _) => Padding(
        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 4),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            SkeletonBox(width: size, height: size, borderRadius: const BorderRadius.all(Radius.circular(16))),
            const SizedBox(height: AppDimens.space6),
            const SkeletonBox(width: 72, height: 11),
          ],
        ),
      ),
    );
  }

  Widget _buildEmptyState() {
    return SectionEmptyState(
      icon: Icons.menu_book_outlined,
      title: 'diary_no_history'.tr(),
      hint: 'diary_no_history_hint'.tr(),
      ctaLabel: 'diary_write'.tr(),
      onCta: _openList,
    );
  }

  Widget _buildDiaryList(AbstractThemeColors colors) {
    final diaries = content!;
    return ListView.builder(
      scrollDirection: Axis.horizontal,
      padding: const EdgeInsets.symmetric(horizontal: 12),
      itemCount: diaries.length,
      itemBuilder: (context, index) => _buildDiaryItem(diaries[index], context.isEnglish, colors),
    );
  }

  Widget _buildDiaryItem(FestivalDiaryModel diary, bool isEnglish, AbstractThemeColors colors) {
    final size = ResponsiveSize(context).w(98);
    return TapScale(
      onTap: _openList,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 4),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            ClipRRect(
              borderRadius: BorderRadius.circular(16),
              child: SizedBox(
                width: size,
                height: size,
                child: diary.photoUrls.isNotEmpty
                    ? AppNetworkImage(imageUrl: diary.photoUrls.first, width: size, height: size)
                    : Container(
                        color: colors.activate.withValues(alpha: 0.1),
                        child: Icon(Icons.menu_book_outlined, color: colors.activate.withValues(alpha: 0.4), size: 28),
                      ),
              ),
            ),
            const SizedBox(height: AppDimens.space4),
            SizedBox(
              width: ResponsiveSize(context).w(106),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(
                    diary.isPublic ? Icons.public_rounded : Icons.lock_outline_rounded,
                    size: 10,
                    color: colors.textSecondary,
                  ),
                  const SizedBox(width: 3),
                  Flexible(
                    child: Text(
                      diary.displayFestivalTitle(isEnglish),
                      style: TextStyle(fontSize: AppDimens.fontSizeXxs, fontWeight: FontWeight.w600, color: colors.textTitle),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
