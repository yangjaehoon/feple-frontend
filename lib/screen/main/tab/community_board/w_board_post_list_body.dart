import 'package:feple/common/common.dart';
import 'package:feple/common/constant/app_dimensions.dart';
import 'package:feple/common/post_cursor_controller.dart';
import 'package:feple/common/util/forced_refresh.dart';
import 'package:feple/common/util/navigation_guard.dart';
import 'package:feple/common/util/post_cursor_controller_listener.dart';
import 'package:feple/common/widget/w_empty_state.dart';
import 'package:feple/model/post_model.dart';
import 'package:feple/screen/main/tab/community_board/post_detail_navigation.dart';
import 'package:feple/screen/main/tab/community_board/w_post_list_view.dart';
import 'package:flutter/material.dart';

/// 아티스트·페스티벌 게시판의 목록 본문 — 첫 로딩, 무한 스크롤, 당겨서 새로고침,
/// 상세 이동까지 맡는다. [controller]는 글 등록 후 새로고침할 수 있게 부모가 소유하고
/// 해제한다.
class BoardPostListBody extends StatefulWidget {
  final String boardName;
  final PostCursorController controller;

  const BoardPostListBody({
    super.key,
    required this.boardName,
    required this.controller,
  });

  @override
  State<BoardPostListBody> createState() => _BoardPostListBodyState();
}

class _BoardPostListBodyState extends State<BoardPostListBody>
    with
        AutomaticKeepAliveClientMixin,
        NavigationGuard,
        PostCursorControllerListener {
  final _scrollController = ScrollController();

  // 탭으로 나란히 놓일 때 탭을 오가도 목록과 스크롤 위치를 유지한다
  @override
  bool get wantKeepAlive => true;

  @override
  PostCursorController get postCursorController => widget.controller;

  @override
  void initState() {
    super.initState();
    _scrollController.addListener(_onScroll);
    widget.controller.load();
  }

  @override
  void dispose() {
    _scrollController.dispose();
    super.dispose();
  }

  void _onScroll() => widget.controller.onScroll(_scrollController);

  Future<void> _openPost(Post post) => guardedNavigate(() async {
    await openPostDetail(context, boardName: widget.boardName, post: post);
    if (mounted) unawaited(syncPost(post.id));
  });

  @override
  Widget build(BuildContext context) {
    super.build(context);
    return RefreshIndicator(
      color: context.appColors.activate,
      onRefresh: () => withForcedRefresh(widget.controller.refresh),
      child: PagedPostListView(
        controller: widget.controller,
        scrollController: _scrollController,
        onOpenPost: _openPost,
        bottomPadding: AppDimens.scrollPaddingBottom,
        emptyState: EmptyState(
          icon: Icons.article_outlined,
          title: 'no_posts_yet'.tr(),
          subtitle: 'first_post_hint'.tr(),
        ),
      ),
    );
  }
}
