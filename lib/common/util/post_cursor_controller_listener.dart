import 'package:feple/common/app_events.dart';
import 'package:feple/common/common.dart';
import 'package:feple/common/post_cursor_controller.dart';
import 'package:feple/injection.dart';
import 'package:feple/model/post_changed_event.dart';
import 'package:feple/service/post_service.dart';
import 'package:flutter/widgets.dart';

/// [PostCursorController]를 쓰는 화면의 공통 동작.
/// - 컨트롤러가 바뀌면 다시 그리고 refreshError를 스낵바로 한 번 표시
/// - 글이 바뀌면([AppEvents.postChanged]) 목록 전체가 아니라 그 글만 반영
///   (다시 불러오면 무한 스크롤로 쌓은 페이지와 스크롤 위치가 사라진다)
mixin PostCursorControllerListener<T extends StatefulWidget> on State<T> {
  PostCursorController get postCursorController;

  @override
  void initState() {
    super.initState();
    postCursorController.addListener(_onPostCursorControllerChanged);
    AppEvents.postChanged.addListener(_onPostChangedSignal);
  }

  @override
  void dispose() {
    AppEvents.postChanged.removeListener(_onPostChangedSignal);
    postCursorController.removeListener(_onPostCursorControllerChanged);
    super.dispose();
  }

  void _onPostCursorControllerChanged() {
    setState(() {});
    final refreshError = postCursorController.refreshError;
    if (refreshError != null) {
      postCursorController.clearRefreshError();
      context.showErrorSnackbar(refreshError);
    }
  }

  void _onPostChangedSignal() {
    final event = AppEvents.postChanged.value;
    if (event != null) onPostChanged(event);
  }

  @mustCallSuper
  void onPostChanged(PostChangedEvent event) {
    final postId = event.postId;
    final authorId = event.authorId;
    if (authorId != null) {
      onAuthorBlockChanged(authorId, isBlocked: event.isBlocked);
    } else if (postId == null) {
      onAllPostsChanged();
    } else if (event.isDeleted) {
      postCursorController.removePost(postId);
    } else {
      unawaited(syncPost(postId));
    }
  }

  void onAuthorBlockChanged(int authorId, {required bool isBlocked}) {
    // 익명 글은 작성자를 알 수 없어 서버가 걸러 준 목록을 다시 받아야 한다
    unawaited(postCursorController.reload());
    if (isBlocked) {
      postCursorController.removeWhere((p) => p.userId == authorId);
    }
  }

  /// 전체 갱신 신호. 기본은 무시 — 커뮤니티 탭을 누르기만 해도 오는 신호라, 다른 탭의
  /// 게시판까지 첫 페이지로 돌아가면 안 된다.
  void onAllPostsChanged() {}

  /// 목록에 있는 글 하나를 서버의 최신 상태로 바꾼다. 상세 화면에서 돌아온 뒤에도
  /// 부른다(좋아요는 이벤트가 없다).
  Future<void> syncPost(int postId) => postCursorController.syncPost(
    postId,
    () => sl<PostService>().fetchLatestPost(postId),
  );
}
