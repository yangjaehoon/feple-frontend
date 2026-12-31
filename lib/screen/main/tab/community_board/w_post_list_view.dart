import 'package:feple/common/common.dart';
import 'package:feple/common/constant/app_dimensions.dart';
import 'package:feple/common/post_cursor_controller.dart';
import 'package:feple/common/widget/w_animated_list_item.dart';
import 'package:feple/common/widget/w_error_state.dart';
import 'package:feple/common/widget/w_refreshable_center.dart';
import 'package:feple/model/post_model.dart';
import 'package:feple/screen/main/tab/community_board/w_post_list_tile.dart';
import 'package:feple/screen/main/tab/community_board/w_post_skeleton_list.dart';
import 'package:feple/screen/main/tab/my_page/user_profile_navigation.dart';
import 'package:flutter/material.dart';

/// 게시글 타일 목록 — 게시판 목록과 검색 결과가 공유한다.
class PostListView extends StatelessWidget {
  final List<Post> posts;
  final void Function(Post post) onOpenPost;
  final String? highlightKeyword;
  final bool animate;
  final ScrollController? scrollController;

  /// 목록 끝에 다음 페이지 로딩 표시를 붙인다.
  final bool isLoadingMore;
  final double bottomPadding;

  const PostListView({
    super.key,
    required this.posts,
    required this.onOpenPost,
    this.highlightKeyword,
    this.animate = false,
    this.scrollController,
    this.isLoadingMore = false,
    this.bottomPadding = AppDimens.scrollPaddingBottomLarge,
  });

  @override
  Widget build(BuildContext context) {
    return ListView.separated(
      controller: scrollController,
      physics: const AlwaysScrollableScrollPhysics(),
      padding: EdgeInsets.only(bottom: bottomPadding),
      itemCount: posts.length + (isLoadingMore ? 1 : 0),
      itemBuilder: (context, index) => index == posts.length
          ? _buildLoadingMore()
          : _buildTile(context, index),
      separatorBuilder: (context, _) =>
          Divider(thickness: 1, color: context.appColors.listDivider),
    );
  }

  Widget _buildLoadingMore() => const Padding(
    padding: EdgeInsets.symmetric(vertical: 16),
    child: Center(child: CircularProgressIndicator.adaptive()),
  );

  Widget _buildTile(BuildContext context, int index) {
    final post = posts[index];
    final tile = PostListTile(
      post: post,
      highlightKeyword: highlightKeyword,
      onTap: () => onOpenPost(post),
      onAuthorTap: () => navigateToPostAuthor(
        context,
        userId: post.userId,
        nickname: post.nickname,
        profileImageUrl: post.profileImageUrl,
      ),
    );
    return animate ? AnimatedListItem(index: index, child: tile) : tile;
  }
}

/// [PostCursorController]의 상태(로딩·에러·빈 목록·목록)를 그린다.
/// 컨트롤러 변화는 구독하지 않는다 — 감싸는 화면이 PostCursorControllerListener로
/// 다시 그린다.
class PagedPostListView extends StatelessWidget {
  final PostCursorController controller;
  final ScrollController scrollController;
  final void Function(Post post) onOpenPost;
  final Widget emptyState;
  final double bottomPadding;

  const PagedPostListView({
    super.key,
    required this.controller,
    required this.scrollController,
    required this.onOpenPost,
    required this.emptyState,
    this.bottomPadding = AppDimens.scrollPaddingBottomLarge,
  });

  @override
  Widget build(BuildContext context) {
    if (controller.isLoading) return const PostSkeletonList();
    if (controller.hasError) {
      // ErrorState는 스스로 스크롤된다 — RefreshableCenter로 감싸면 스크롤이 겹쳐
      // 당겨서 새로고침이 동작하지 않는다
      return ErrorState.network(controller.error!, onRetry: controller.load);
    }
    if (controller.posts.isEmpty) return RefreshableCenter(child: emptyState);
    return PostListView(
      posts: controller.posts,
      onOpenPost: onOpenPost,
      animate: true,
      scrollController: scrollController,
      isLoadingMore: controller.isLoadingMore,
      bottomPadding: bottomPadding,
    );
  }
}
