import 'package:feple/common/app_events.dart';
import 'package:feple/common/common.dart';
import 'package:feple/common/util/app_route.dart';
import 'package:feple/common/util/future_refreshable.dart';
import 'package:feple/common/util/navigation_guard.dart';
import 'package:feple/common/util/refresh_coordinator.dart';
import 'package:feple/model/post_model.dart';
import 'package:feple/screen/main/tab/community_board/w_board_preview_card.dart';
import 'package:feple/screen/main/tab/community_board/w_post_detail_card.dart';
import 'package:flutter/material.dart';

/// 아티스트·페스티벌 게시판 미리보기 카드 공통 위젯.
///
/// [fetchPosts] 로 데이터를 가져오고, 헤더 탭 시 [postListScreenFactory] 로 생성된
/// 전체 목록 화면으로 이동합니다.
class BoardPreviewSection extends StatefulWidget {
  final String name;
  final String? boardName;
  final IconData headerIcon;
  final Future<List<Post>> Function() fetchPosts;
  final Widget Function() postListScreenFactory;
  final VoidCallback? onWriteTap;

  const BoardPreviewSection({
    super.key,
    required this.name,
    this.boardName,
    required this.headerIcon,
    required this.fetchPosts,
    required this.postListScreenFactory,
    this.onWriteTap,
  });

  @override
  State<BoardPreviewSection> createState() => BoardPreviewSectionState();
}

class BoardPreviewSectionState extends State<BoardPreviewSection>
    with
        FutureRefreshable<List<Post>, BoardPreviewSection>,
        NavigationGuard,
        RefreshableSection<BoardPreviewSection> {
  @override
  void initState() {
    super.initState();
    AppEvents.postChanged.addListener(_onPostChanged);
  }

  @override
  void dispose() {
    AppEvents.postChanged.removeListener(_onPostChanged);
    super.dispose();
  }

  // 다른 화면에서 차단하거나 풀고 돌아오면 미리보기에도 반영한다
  void _onPostChanged() {
    if (AppEvents.postChanged.value?.authorId != null) refresh();
  }

  @override
  Future<List<Post>> fetchData() => widget.fetchPosts();

  @override
  Future<void> refreshSection() => refresh();

  @override
  Widget build(BuildContext context) {
    final colors = context.appColors;
    final boardName = widget.boardName ?? 'name_board'.tr(args: [widget.name]);
    return BoardPreviewCard(
      future: future,
      headerIcon: widget.headerIcon,
      headerTitle: boardName,
      headerColor: colors.activate,
      emptyHint: 'be_first_to_discuss'.tr(args: [widget.name]),
      onHeaderTap: () => guardedNavigate(() => Navigator.push(
        context,
        SlideRoute(builder: (_) => widget.postListScreenFactory()),
      )),
      onPostTap: (context, post) => guardedNavigate(() async {
        await Navigator.of(context, rootNavigator: true).push(
          SlideRoute(
            builder: (_) => PostDetailCard.fromPost(boardName: boardName, post: post),
          ),
        );
        if (mounted) unawaited(refresh());
      }),
      onRetry: refresh,
      onWriteTap: widget.onWriteTap,
    );
  }
}
