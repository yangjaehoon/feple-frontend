import 'package:feple/common/common.dart';
import 'package:feple/common/post_cursor_controller.dart';
import 'package:feple/common/widget/w_selectable_chip.dart';
import 'package:feple/common/constant/app_dimensions.dart';
import 'package:feple/common/widget/w_secondary_app_bar.dart';
import 'package:feple/common/widget/w_write_post_fab.dart';
import 'package:feple/common/widget/w_write_post.dart';
import 'package:feple/common/constant/board_types.dart';
import 'package:feple/common/util/app_route.dart';
import 'package:feple/common/util/login_gate.dart';
import 'package:feple/common/util/navigation_guard.dart';
import 'package:feple/common/util/post_cursor_controller_listener.dart';
import 'package:feple/common/util/write_post_submit_handler.dart';
import 'package:feple/common/widget/w_animated_list_item.dart';
import 'package:feple/common/widget/w_error_state.dart';
import 'package:feple/common/widget/w_keyboard_dismiss.dart';
import 'package:feple/common/widget/w_refreshable_center.dart';
import 'package:flutter/material.dart';
import 'package:feple/screen/main/tab/community_board/board_search_controller.dart';
import 'package:feple/screen/main/tab/community_board/w_post_detail_card.dart';
import 'package:feple/screen/main/tab/community_board/w_post_list_tile.dart';
import 'package:feple/screen/main/tab/community_board/w_post_skeleton_list.dart';
import 'package:feple/screen/main/tab/my_page/user_profile_navigation.dart';
import 'package:feple/injection.dart';
import 'package:feple/service/post_service.dart';
import 'package:feple/model/post_changed_event.dart';
import 'package:feple/model/post_model.dart';

import 'package:feple/common/util/forced_refresh.dart';

class CommunityPost extends StatefulWidget {
  final String boardName;
  final String boardType;

  const CommunityPost({
    super.key,
    required this.boardName,
    required this.boardType,
  });

  @override
  State<CommunityPost> createState() => _CommunityPostState();
}

class _CommunityPostState extends State<CommunityPost>
    with NavigationGuard, PostCursorControllerListener {
  static const _pageSize = 20;
  static const _sortLatest = 'latest';
  static const _sortPopular = 'popular';

  final PostService _postService = sl<PostService>();
  final ScrollController _scrollController = ScrollController();
  final TextEditingController _searchController = TextEditingController();
  late final _controller = PostCursorController(
    fetchPage: _fetchPage,
    pageSize: _pageSize,
  );
  late final _search = BoardSearchController(
    postService: _postService,
    boardType: widget.boardType,
  );

  String _sort = _sortLatest;
  bool _showScrollTop = false;

  @override
  PostCursorController get postCursorController => _controller;

  String get _serviceBoardType => widget.boardType;

  bool get _isPaginated => BoardTypes.isPaginated(_serviceBoardType);

  bool get _showWriteButton => BoardTypes.showWriteButton(_serviceBoardType);

  /// 비페이지네이션 게시판(hot 등)은 fetchPosts 결과를 hasNext:false인
  /// 1페이지짜리 PostCursorPage로 감싸 PostCursorController와 동일하게 다룬다.
  Future<PostCursorPage> _fetchPage({int? cursor, int size = 20}) async {
    if (_isPaginated) {
      return _postService.fetchPostsPage(
        _serviceBoardType,
        cursor: cursor,
        size: size,
        sort: _sort,
      );
    }
    final items = await _postService.fetchPosts(_serviceBoardType);
    return PostCursorPage(content: items, hasNext: false);
  }

  @override
  void initState() {
    super.initState();
    _controller.load();
    _scrollController.addListener(_onScroll);
    _search.addListener(_onSearchChanged);
  }

  @override
  void dispose() {
    _search.removeListener(_onSearchChanged);
    _search.dispose();
    _scrollController.removeListener(_onScroll);
    _scrollController.dispose();
    _searchController.dispose();
    _controller.dispose();
    super.dispose();
  }

  void _onSearchChanged() => setState(() {});

  @override
  void onPostChanged(PostChangedEvent event) {
    super.onPostChanged(event);
    unawaited(_search.refresh());
  }

  // load()가 아닌 refresh() 사용 — 이 화면을 보고 있지 않을 때도(IndexedStack
  // 백그라운드 탭) 호출될 수 있어, 스켈레톤 플래시 없이 조용히 최신화해야 함
  @override
  void onAllPostsChanged() => unawaited(_controller.refresh(silent: true));

  void _onScroll() {
    final pos = _scrollController.position;
    final showScrollTop = pos.pixels > AppDimens.scrollToTopThreshold;
    if (showScrollTop != _showScrollTop) {
      setState(() => _showScrollTop = showScrollTop);
    }
    _controller.onScroll(_scrollController);
  }

  Future<void> _openPost(Post post) async {
    await guardedNavigate(() async {
      await Navigator.of(context, rootNavigator: true).push(
        SlideRoute(
          builder: (_) =>
              PostDetailCard.fromPost(boardName: widget.boardName, post: post),
        ),
      );
      if (!mounted) return;
      // 여기서 _controller.refresh()를 부르지 말 것 — 1페이지만 받아 통째로 덮어쓰므로
      // 무한스크롤로 쌓아둔 페이지와 스크롤 위치가 날아간다.
      unawaited(syncPost(post.id));
      unawaited(_search.refresh());
    });
  }

  /// 당겨서 새로고침 — 검색 화면이면 가려진 게시판이 아니라 검색을 다시 한다.
  Future<void> _refreshVisible() async {
    if (_search.error != null) return _search.retry();
    if (!_search.isActive) return _controller.refresh();
    final refreshed = await _search.refresh();
    if (!refreshed && mounted) {
      context.showErrorSnackbar('err_fetch_data'.tr());
    }
  }

  Widget _buildList(AbstractThemeColors colors) {
    if (_search.isSearching && !_search.isActive) {
      return const PostSkeletonList();
    }
    final searchError = _search.error;
    if (searchError != null) {
      return RefreshableCenter(
        child: ErrorState.network(searchError, onRetry: _search.retry),
      );
    }
    if (_search.isActive) {
      return _buildSearchResults(colors);
    }
    if (_controller.hasError) {
      return ErrorState.network(_controller.error!, onRetry: _controller.load);
    }
    if (_controller.posts.isEmpty) {
      return _buildEmptyState(colors);
    }
    return _buildPostListView(colors);
  }

  Widget _buildSearchResults(AbstractThemeColors colors) {
    if (_search.isSearching) {
      return const PostSkeletonList();
    }
    final displayPosts = _search.results!;
    if (displayPosts.isEmpty) {
      return Center(
        child: Text(
          'no_search_results'.tr(),
          style: TextStyle(color: colors.textSecondary),
        ),
      );
    }
    return _buildPostTileList(
      colors,
      displayPosts,
      highlightKeyword: _searchController.text.trim(),
    );
  }

  Widget _buildEmptyState(AbstractThemeColors colors) {
    return RefreshableCenter(
      child: Padding(
        padding: const EdgeInsets.all(32),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              Icons.chat_bubble_outline_rounded,
              size: 48,
              color: colors.textSecondary.withValues(alpha: 0.3),
            ),
            const SizedBox(height: AppDimens.space12),
            Text(
              'be_first_to_discuss'.tr(args: [widget.boardName]),
              style: TextStyle(
                fontSize: AppDimens.fontSizeMd,
                color: colors.textSecondary,
              ),
              textAlign: TextAlign.center,
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildPostListView(AbstractThemeColors colors) {
    return _buildPostTileList(
      colors,
      _controller.posts,
      animate: true,
      scrollController: _scrollController,
      showLoadingMore: _controller.isLoadingMore,
    );
  }

  /// 검색 결과 목록과 일반 게시글 목록이 공유하는 ListView 빌더 —
  /// highlightKeyword 유무·AnimatedListItem 래핑·무한스크롤 "더 보기" 표시만 다름.
  Widget _buildPostTileList(
    AbstractThemeColors colors,
    List<Post> posts, {
    String? highlightKeyword,
    bool animate = false,
    ScrollController? scrollController,
    bool showLoadingMore = false,
  }) {
    return ListView.separated(
      controller: scrollController,
      physics: const AlwaysScrollableScrollPhysics(),
      padding: const EdgeInsets.only(bottom: AppDimens.scrollPaddingBottomLarge),
      itemCount: posts.length + (showLoadingMore ? 1 : 0),
      itemBuilder: (context, index) {
        if (index == posts.length) {
          return Padding(
            padding: const EdgeInsets.symmetric(vertical: 16),
            child: Center(
              child: CircularProgressIndicator(color: colors.activate),
            ),
          );
        }
        final post = posts[index];
        final tile = PostListTile(
          post: post,
          highlightKeyword: highlightKeyword,
          onTap: () => _openPost(post),
          onAuthorTap: () => navigateToPostAuthor(
            context,
            userId: post.userId,
            nickname: post.nickname,
            profileImageUrl: post.profileImageUrl,
          ),
        );
        return animate ? AnimatedListItem(index: index, child: tile) : tile;
      },
      separatorBuilder: (_, _) =>
          Divider(thickness: 1, color: colors.listDivider),
    );
  }

  Widget _buildFab(AbstractThemeColors colors) {
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        if (_showScrollTop) ...[
          FloatingActionButton.small(
            heroTag: 'scrollTop',
            onPressed: () => _scrollController.animateTo(
              0,
              duration: AppDimens.animNormal,
              curve: Curves.easeOut,
            ),
            backgroundColor: colors.surface,
            foregroundColor: colors.textTitle,
            elevation: 6,
            child: const Icon(Icons.arrow_upward_rounded, size: 20),
          ),
          const SizedBox(height: AppDimens.space8),
        ],
        if (_showWriteButton)
          WritePostFab(
            onPressed: () async {
              if (!await ensureLoggedIn(context)) return;
              if (!mounted) return;
              await Navigator.push(
                context,
                SlideRoute(
                  builder: (_) => WritePost(
                    title: 'write_post'.tr(),
                    onSubmit: createPostSubmitHandler(_postService, _serviceBoardType),
                  ),
                ),
              );
            },
          ),
      ],
    );
  }

  void _clearSearch(StateSetter setSearchState) {
    _searchController.clear();
    setSearchState(() {});
    _search.clear();
  }

  InputDecoration _searchFieldDecoration(
    AbstractThemeColors colors,
    StateSetter setSearchState,
  ) {
    return InputDecoration(
      hintText: 'search_posts_hint'.tr(),
      prefixIcon: Icon(
        Icons.search_rounded,
        color: colors.textSecondary,
        size: 20,
      ),
      suffixIcon: _searchController.text.isNotEmpty
          ? IconButton(
              tooltip: 'clear'.tr(),
              icon: Icon(
                Icons.close_rounded,
                size: 18,
                color: colors.textSecondary,
              ),
              onPressed: () => _clearSearch(setSearchState),
            )
          : null,
      isDense: true,
      contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      filled: true,
      fillColor: colors.surface,
      border: OutlineInputBorder(
        borderRadius: BorderRadius.circular(AppDimens.radiusMedium),
        borderSide: BorderSide.none,
      ),
    );
  }

  Widget _buildSearchBar(AbstractThemeColors colors) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
      child: StatefulBuilder(
        builder: (context, setSearchState) => TextField(
          controller: _searchController,
          onChanged: (v) {
            setSearchState(() {});
            _search.schedule(v);
          },
          onSubmitted: (v) => _search.search(v),
          style: TextStyle(
            color: colors.textTitle,
            fontSize: AppDimens.fontSizeMd,
          ),
          decoration: _searchFieldDecoration(colors, setSearchState),
        ),
      ),
    );
  }

  Widget _buildSortChips() {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
      child: Row(
        children: [
          SelectableChip(
            label: 'sort_latest'.tr(),
            selected: _sort == _sortLatest,
            margin: EdgeInsets.zero,
            onTap: () {
              setState(() => _sort = _sortLatest);
              _controller.load();
            },
          ),
          const SizedBox(width: AppDimens.space8),
          SelectableChip(
            label: 'sort_popular'.tr(),
            selected: _sort == _sortPopular,
            margin: EdgeInsets.zero,
            onTap: () {
              setState(() => _sort = _sortPopular);
              _controller.load();
            },
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.appColors;
    return Scaffold(
      backgroundColor: colors.backgroundMain,
      floatingActionButton: _buildFab(colors),
      floatingActionButtonLocation: FloatingActionButtonLocation.centerFloat,
      body: KeyboardDismiss(
        child: Column(
          children: [
            SecondaryAppBar(title: widget.boardName),
            _buildSearchBar(colors),
            if (_isPaginated) _buildSortChips(),
            Expanded(
              child: RefreshIndicator(
                color: colors.activate,
                onRefresh: () => withForcedRefresh(_refreshVisible),
                child: _controller.isLoading
                    ? const PostSkeletonList()
                    : _buildList(colors),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
