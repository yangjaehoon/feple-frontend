import 'package:feple/common/common.dart';
import 'package:feple/common/constant/app_dimensions.dart';
import 'package:feple/common/widget/refreshable_list_state.dart';
import 'package:feple/common/widget/w_animated_list_item.dart';
import 'package:feple/common/widget/w_empty_state.dart';
import 'package:feple/common/widget/w_secondary_app_bar.dart';
import 'package:feple/common/widget/w_skeleton_box.dart';
import 'package:flutter/material.dart';

/// 내 게시글·스크랩처럼 '제목 + 서브텍스트 + trailing 숫자' 형태 목록의 기본 스켈레톤.
Widget postListSkeleton(AbstractThemeColors colors) {
  Widget item() => Padding(
    padding: const EdgeInsets.symmetric(
      horizontal: AppDimens.paddingHorizontal,
      vertical: 12,
    ),
    child: Row(
      children: [
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: const [
              SkeletonBox(height: 15),
              SizedBox(height: AppDimens.space6),
              SkeletonBox(width: 80, height: 11),
            ],
          ),
        ),
        const SizedBox(width: AppDimens.space12),
        const SkeletonBox(width: 50, height: 13),
      ],
    ),
  );
  return Column(
    children: [
      for (int i = 0; i < 5; i++) ...[
        item(),
        if (i < 4) Divider(thickness: 1, color: colors.listDivider),
      ],
    ],
  );
}

/// 마이페이지의 목록형 서브 화면(내 게시글, 내 댓글, 스크랩)에서 공유하는 스캐폴드.
///
/// 로딩 → 스켈레톤, 에러 → 재시도 버튼, 빈 목록 → [emptyIcon]/[emptyTitle],
/// 데이터 있음 → [itemBuilder]를 사용한 ListView.separated 를 표준 방식으로 렌더합니다.
class MyPageList<T> extends StatefulWidget {
  final String title;
  final Future<List<T>> Function() loader;
  final Widget Function(AbstractThemeColors colors) skeletonBuilder;
  final Widget Function(BuildContext context, T item, VoidCallback reload)
  itemBuilder;
  final IconData emptyIcon;
  final String emptyTitle;

  const MyPageList({
    super.key,
    required this.title,
    required this.loader,
    required this.skeletonBuilder,
    required this.itemBuilder,
    required this.emptyIcon,
    required this.emptyTitle,
  });

  @override
  State<MyPageList<T>> createState() => _MyPageListState<T>();
}

class _MyPageListState<T> extends State<MyPageList<T>>
    with RefreshableListState<T, MyPageList<T>> {
  @override
  Future<List<T>> fetchItems() => widget.loader();

  @override
  void initState() {
    super.initState();
    loadItems();
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.appColors;
    return Scaffold(
      backgroundColor: colors.backgroundMain,
      body: Column(
        children: [
          SecondaryAppBar(title: widget.title),
          Expanded(
            child: buildRefreshableBody(
              colors: colors,
              displayedItems: items,
              skeleton: widget.skeletonBuilder(colors),
              emptyState: EmptyState(
                icon: widget.emptyIcon,
                title: widget.emptyTitle,
              ),
              listBuilder: (items) => _buildList(items, colors),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildList(List<T> items, AbstractThemeColors colors) {
    return ListView.separated(
      physics: const AlwaysScrollableScrollPhysics(),
      itemCount: items.length,
      separatorBuilder: (_, _) =>
          Divider(thickness: 1, color: colors.listDivider),
      itemBuilder: (context, index) => AnimatedListItem(
        index: index,
        child: widget.itemBuilder(
          context,
          items[index],
          // 상세에서 돌아올 때의 갱신은 사용자가 요청한 것이 아니다
          () => refreshItems(silent: true),
        ),
      ),
    );
  }
}
