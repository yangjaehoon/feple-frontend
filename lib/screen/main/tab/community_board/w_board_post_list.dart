import 'package:feple/common/common.dart';
import 'package:feple/common/post_cursor_controller.dart';
import 'package:feple/common/util/app_route.dart';
import 'package:feple/common/util/login_gate.dart';
import 'package:feple/common/widget/w_secondary_app_bar.dart';
import 'package:feple/common/widget/w_write_post.dart';
import 'package:feple/common/widget/w_write_post_fab.dart';
import 'package:feple/model/post_draft.dart';
import 'package:feple/model/post_model.dart';
import 'package:feple/screen/main/tab/community_board/w_board_post_list_body.dart';
import 'package:flutter/material.dart';

class BoardPostList extends StatefulWidget {
  final String boardName;
  final Future<PostCursorPage> Function({int? cursor, int size}) fetchPage;
  final String writeScreenTitle;
  final Future<void> Function(PostDraft draft) onSubmitPost;

  const BoardPostList({
    super.key,
    required this.boardName,
    required this.fetchPage,
    required this.writeScreenTitle,
    required this.onSubmitPost,
  });

  @override
  State<BoardPostList> createState() => _BoardPostListState();
}

class _BoardPostListState extends State<BoardPostList> {
  late final _controller = PostCursorController(fetchPage: widget.fetchPage);

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  Future<void> _openWrite() async {
    // 아티스트 게시판 등 게스트도 열람할 수 있는 경로로 재사용되므로
    // 글쓰기는 로그인 화면으로 유도한다.
    if (!await ensureLoggedIn(context)) return;
    if (!mounted) return;
    await Navigator.push(
      context,
      SlideRoute(
        builder: (_) => WritePost(
          title: widget.writeScreenTitle,
          onSubmit: _submitPost,
        ),
      ),
    );
  }

  Future<void> _submitPost(PostDraft draft) async {
    await widget.onSubmitPost(draft);
    if (mounted) unawaited(_controller.refresh());
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: context.appColors.backgroundMain,
      floatingActionButton: WritePostFab(onPressed: _openWrite),
      floatingActionButtonLocation: FloatingActionButtonLocation.centerFloat,
      body: Column(
        children: [
          SecondaryAppBar(title: widget.boardName),
          Expanded(
            child: BoardPostListBody(
              boardName: widget.boardName,
              controller: _controller,
            ),
          ),
        ],
      ),
    );
  }
}
