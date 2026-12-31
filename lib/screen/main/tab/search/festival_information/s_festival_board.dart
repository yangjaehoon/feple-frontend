import 'package:feple/common/common.dart';
import 'package:feple/common/constant/app_dimensions.dart';
import 'package:feple/common/post_cursor_controller.dart';
import 'package:feple/common/util/app_route.dart';
import 'package:feple/common/util/login_gate.dart';
import 'package:feple/common/widget/w_write_post.dart';
import 'package:feple/common/widget/w_write_post_fab.dart';
import 'package:feple/injection.dart';
import 'package:feple/model/post_model.dart';
import 'package:feple/screen/main/tab/community_board/w_board_post_list_body.dart';
import 'package:feple/service/post_service.dart';
import 'package:flutter/material.dart';

class FestivalBoardScreen extends StatefulWidget {
  final int festivalId;
  final String festivalName;

  const FestivalBoardScreen({
    super.key,
    required this.festivalId,
    required this.festivalName,
  });

  @override
  State<FestivalBoardScreen> createState() => _FestivalBoardScreenState();
}

class _FestivalBoardScreenState extends State<FestivalBoardScreen>
    with SingleTickerProviderStateMixin {
  late final TabController _tabController;
  late final List<_BoardTab> _tabs;

  @override
  void initState() {
    super.initState();
    final postService = sl<PostService>();
    _tabs = [
      _BoardTab(
        name: 'name_board'.tr(args: [widget.festivalName]),
        fetchPage: ({int? cursor, int size = 20}) =>
            postService.fetchFestivalPostsPage(
              widget.festivalId,
              cursor: cursor,
              size: size,
            ),
        submit: (draft) => postService.createFestivalPost(
          festivalId: widget.festivalId,
          draft: draft,
        ),
      ),
      _BoardTab(
        name: 'companion_board'.tr(),
        fetchPage: ({int? cursor, int size = 20}) =>
            postService.fetchFestivalCompanionPostsPage(
              widget.festivalId,
              cursor: cursor,
              size: size,
            ),
        submit: (draft) => postService.createFestivalCompanionPost(
          festivalId: widget.festivalId,
          draft: draft,
        ),
      ),
      _BoardTab(
        name: 'ticket_board'.tr(),
        fetchPage: ({int? cursor, int size = 20}) =>
            postService.fetchFestivalTicketPostsPage(
              widget.festivalId,
              cursor: cursor,
              size: size,
            ),
        submit: (draft) => postService.createFestivalTicketPost(
          festivalId: widget.festivalId,
          draft: draft,
        ),
      ),
    ];
    _tabController = TabController(length: _tabs.length, vsync: this);
  }

  @override
  void dispose() {
    _tabController.dispose();
    for (final tab in _tabs) {
      tab.controller.dispose();
    }
    super.dispose();
  }

  Future<void> _openWrite(int index) async {
    // 페스티벌 게시판은 게스트도 열람할 수 있으므로, 글쓰기는 로그인 화면으로
    // 유도한다 — 앱 전역의 다른 계정 전용 액션과 동일.
    if (!await ensureLoggedIn(context)) return;
    if (!mounted) return;
    final tab = _tabs[index];
    await Navigator.push(
      context,
      SlideRoute(
        builder: (_) => WritePost(
          title: tab.name,
          onSubmit: (draft) => _submitPost(tab, draft),
        ),
      ),
    );
  }

  Future<void> _submitPost(_BoardTab tab, PostDraft draft) async {
    await tab.submit(draft);
    if (mounted) unawaited(tab.controller.refresh());
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.appColors;
    return Scaffold(
      backgroundColor: colors.backgroundMain,
      floatingActionButton: WritePostFab(
        onPressed: () => _openWrite(_tabController.index),
      ),
      floatingActionButtonLocation: FloatingActionButtonLocation.centerFloat,
      body: Column(
        children: [
          _buildAppBarSection(colors),
          Expanded(
            child: TabBarView(
              controller: _tabController,
              children: List.generate(
                _tabs.length,
                (i) => BoardPostListBody(
                  key: ValueKey(i),
                  boardName: _tabs[i].name,
                  controller: _tabs[i].controller,
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildAppBarSection(AbstractThemeColors colors) {
    return SafeArea(
      bottom: false,
      child: Container(
        color: colors.appBarColor,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            SizedBox(
              height: AppDimens.appBarHeight,
              child: Row(
                children: [
                  IconButton(
                    tooltip: 'back'.tr(),
                    icon: Icon(
                      Icons.arrow_back_ios_rounded,
                      color: colors.appBarIconColor,
                    ),
                    onPressed: () => Navigator.pop(context),
                  ),
                  Expanded(
                    child: Text(
                      widget.festivalName,
                      style: TextStyle(
                        color: colors.appBarIconColor,
                        fontSize: AppDimens.fontSizeTitle,
                        fontWeight: FontWeight.w500,
                      ),
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                ],
              ),
            ),
            TabBar(
              controller: _tabController,
              labelColor: colors.appBarIconColor,
              unselectedLabelColor: colors.appBarIconColor.withValues(
                alpha: 0.54,
              ),
              indicatorColor: colors.appBarIconColor,
              indicatorWeight: 2.5,
              labelStyle: const TextStyle(
                fontWeight: FontWeight.w700,
                fontSize: AppDimens.fontSizeMd,
              ),
              unselectedLabelStyle: const TextStyle(
                fontWeight: FontWeight.w500,
                fontSize: AppDimens.fontSizeMd,
              ),
              tabs: [
                Tab(text: 'free_board'.tr()),
                Tab(text: 'companion_tab'.tr()),
                Tab(text: 'ticket_tab'.tr()),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

typedef _SubmitFn = Future<void> Function(PostDraft draft);

class _BoardTab {
  final String name;
  final _SubmitFn submit;

  // 글쓰기 버튼은 탭 바깥(화면)에 있어, 등록 후 새로고침할 수 있게 화면이 소유한다
  final PostCursorController controller;

  _BoardTab({
    required this.name,
    required Future<PostCursorPage> Function({int? cursor, int size}) fetchPage,
    required this.submit,
  }) : controller = PostCursorController(fetchPage: fetchPage);
}
