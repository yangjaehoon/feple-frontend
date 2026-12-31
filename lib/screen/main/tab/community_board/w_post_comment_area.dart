import 'package:feple/common/common.dart';
import 'package:feple/common/util/login_gate.dart';
import 'package:feple/common/widget/w_error_state.dart';
import 'package:feple/common/widget/w_report_sheet.dart';
import 'package:feple/injection.dart';
import 'package:feple/provider/user_provider.dart';
import 'package:feple/screen/main/tab/community_board/post_detail_notifier.dart';
import 'package:feple/screen/main/tab/community_board/w_comment_section.dart';
import 'package:feple/screen/main/tab/community_board/w_edit_comment_dialog.dart';
import 'package:feple/screen/main/tab/my_page/user_profile_navigation.dart';
import 'package:feple/service/report_service.dart';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

/// 게시글 상세의 댓글 영역 — 로딩·에러·목록 표시와 댓글별 동작(좋아요·수정·삭제·신고)을
/// 맡는다. 답글 대상은 화면 하단 입력창이 쓰므로 [onReply]로 올려보낸다.
class PostCommentArea extends StatelessWidget {
  final PostDetailNotifier notifier;
  final int? currentUserId;
  final void Function(int commentId, String nickname) onReply;

  const PostCommentArea({
    super.key,
    required this.notifier,
    required this.currentUserId,
    required this.onReply,
  });

  // commentsVersion은 댓글 추가/수정/삭제 시에만 증가 — 좋아요 토글은
  // CommentSection의 _LikeButton이 로컬 상태로 처리하므로 이 리빌드에 관여하지 않음
  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: notifier.commentsVersion,
      builder: (_, _) =>
          notifier.commentsLoaded ? _buildSection(context) : _buildPlaceholder(),
    );
  }

  /// 아직 불러오지 못한 동안은 "첫 댓글을 달아보세요"를 띄우지 않는다.
  Widget _buildPlaceholder() {
    final error = notifier.commentsError;
    if (error == null) return const SizedBox.shrink();
    return ErrorState.network(error, onRetry: notifier.fetchComments);
  }

  Widget _buildSection(BuildContext context) {
    return CommentSection(
      rootComments: notifier.rootComments,
      repliesMap: notifier.repliesMap,
      currentUserId: currentUserId,
      onReport: (commentId) => _report(context, commentId),
      onReply: onReply,
      onToggleLike: (commentId) => _toggleLike(context, commentId),
      onDeleteComment: notifier.deleteComment,
      onEditComment: (commentId, content) => _edit(context, commentId, content),
      onAuthorTap: (authorId, nickname, profileImageUrl) =>
          navigateToUserProfile(
            context,
            userId: authorId,
            nickname: nickname,
            profileImageUrl: profileImageUrl,
            currentUserId: currentUserId,
          ),
    );
  }

  Future<void> _report(BuildContext context, int commentId) async {
    if (!await ensureLoggedIn(context)) return;
    if (!context.mounted) return;
    unawaited(showReportSheet(
      context,
      titleKey: 'report_comment',
      onSubmit: (reason, detail) => sl<ReportService>().submitCommentReport(
        commentId,
        reason,
        detail: detail,
      ),
      duplicateErrorKey: 'report_comment_duplicate',
    ));
  }

  Future<bool> _toggleLike(BuildContext context, int commentId) async {
    if (!await ensureLoggedIn(context)) return false;
    if (!context.mounted) return false;
    // 로그인 성공 직후엔 currentUserId가 null이었을 수 있으므로 최신값을 다시 읽는다.
    return notifier.toggleCommentLike(
      commentId,
      context.read<UserProvider>().currentUserId,
    );
  }

  Future<void> _edit(BuildContext context, int commentId, String content) async {
    final result = await showDialog<String>(
      context: context,
      barrierDismissible: false,
      builder: (_) => EditCommentDialog(initialContent: content),
    );
    if (result != null && result.isNotEmpty) {
      await notifier.updateComment(commentId, result);
    }
  }
}
