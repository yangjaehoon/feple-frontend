import 'package:feple/common/common.dart';
import 'package:feple/common/constant/app_dimensions.dart';
import 'package:feple/common/util/confirm_dialog.dart';
import 'package:feple/common/util/popup_menu_item_builder.dart';
import 'package:feple/common/util/responsive_size.dart';
import 'package:feple/common/widget/w_empty_state.dart';
import 'package:feple/common/widget/w_expandable_text.dart';
import 'package:feple/common/widget/w_inline_badge.dart';
import 'package:feple/common/widget/w_profile_avatar.dart';
import 'package:feple/model/comment_detail.dart';
import 'package:flutter/material.dart';

/// 댓글 목록 위젯.
/// [rootComments], [repliesMap]은 PostDetailNotifier의 캐시 게터에서 전달받는다.
class CommentSection extends StatelessWidget {
  final List<CommentDetail> rootComments;
  final Map<int, List<CommentDetail>> repliesMap;
  final int? currentUserId;
  final void Function(int commentId)? onReport;
  final void Function(int commentId, String nickname)? onReply;
  final Future<bool> Function(int commentId)? onToggleLike;
  final void Function(int commentId)? onDeleteComment;
  final void Function(int commentId, String currentContent)? onEditComment;
  final void Function(int userId, String nickname, String? profileImageUrl)?
  onAuthorTap;

  const CommentSection({
    super.key,
    required this.rootComments,
    required this.repliesMap,
    this.currentUserId,
    this.onReport,
    this.onReply,
    this.onToggleLike,
    this.onDeleteComment,
    this.onEditComment,
    this.onAuthorTap,
  });

  Widget _buildEmpty() {
    return EmptyState(
      icon: Icons.mode_comment_outlined,
      title: 'be_first_to_comment'.tr(),
    );
  }

  /// 답글만 남은 스레드의 부모 자리. 삭제뿐 아니라 신고로 가려졌거나 내가 차단한
  /// 사용자의 댓글일 수도 있어 이유를 단정하지 않는다.
  Widget _buildUnavailableRoot(AbstractThemeColors colors) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 16, horizontal: 8),
      child: Text(
        'comment_unavailable'.tr(),
        style: TextStyle(
          color: colors.textSecondary,
          fontSize: AppDimens.fontSizeSm,
        ),
      ),
    );
  }

  Widget _buildTile(CommentDetail comment, {required bool isReply}) {
    return _CommentTile(
      comment: comment,
      isReply: isReply,
      isOwn: currentUserId != null && comment.userId == currentUserId,
      onReport: onReport != null ? () => onReport!(comment.id) : null,
      onReply: (!isReply && onReply != null)
          ? () => onReply!(comment.id, comment.nickname)
          : null,
      onToggleLike: onToggleLike != null
          ? () => onToggleLike!(comment.id)
          : null,
      onDelete: onDeleteComment != null
          ? () => onDeleteComment!(comment.id)
          : null,
      onEdit: onEditComment != null
          ? () => onEditComment!(comment.id, comment.content)
          : null,
      onAuthorTap: onAuthorTap != null && !comment.anonymous
          ? () => onAuthorTap!(
              comment.userId,
              comment.nickname,
              comment.profileImageUrl,
            )
          : null,
    );
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.appColors;
    final rootsById = {for (final root in rootComments) root.id: root};
    // 부모가 지워졌거나 가려져도 답글은 남는다. 댓글 id는 작성순으로 커지므로 id로
    // 정렬하면 사라진 부모도 원래 자리에 놓인다.
    final threadIds = {...rootsById.keys, ...repliesMap.keys}.toList()..sort();
    if (threadIds.isEmpty) return _buildEmpty();

    final items = <Widget>[];
    for (final (threadIndex, threadId) in threadIds.indexed) {
      if (threadIndex > 0) {
        items.add(Divider(color: colors.listDivider, height: 1));
      }
      final root = rootsById[threadId];
      items.add(
        root != null
            ? _buildTile(root, isReply: false)
            : _buildUnavailableRoot(colors),
      );

      final replies = repliesMap[threadId] ?? [];
      for (final reply in replies) {
        items.add(
          Divider(
            color: colors.listDivider,
            height: 1,
            indent: 48,
            endIndent: 0,
          ),
        );
        items.add(
          Padding(
            padding: const EdgeInsets.only(left: 32),
            child: _buildTile(reply, isReply: true),
          ),
        );
      }
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: items,
    );
  }
}

/// 개별 댓글 타일
class _CommentTile extends StatelessWidget {
  static const _avatarPaddingReply = 11.0;
  static const _avatarPaddingRoot = 8.0;

  final CommentDetail comment;
  final bool isOwn;
  final bool isReply;
  final VoidCallback? onReport;
  final VoidCallback? onReply;
  final Future<bool> Function()? onToggleLike;
  final VoidCallback? onDelete;
  final VoidCallback? onEdit;
  final VoidCallback? onAuthorTap;

  const _CommentTile({
    required this.comment,
    required this.isOwn,
    this.isReply = false,
    this.onReport,
    this.onReply,
    this.onToggleLike,
    this.onDelete,
    this.onEdit,
    this.onAuthorTap,
  });

  @override
  Widget build(BuildContext context) {
    final colors = context.appColors;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 8),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Semantics(
            button: onAuthorTap != null,
            label: comment.anonymous
                ? null
                : 'view_author_profile'.tr(args: [comment.nickname]),
            child: GestureDetector(
              onTap: onAuthorTap,
              child: Padding(
                // 답글 아바타는 루트보다 작지만(radius 13 vs 16) 패딩으로 전체
                // 지름을 맞춰 본문 시작선이 어긋나지 않게 한다.
                padding: EdgeInsets.all(
                  isReply ? _avatarPaddingReply : _avatarPaddingRoot,
                ),
                child: ProfileAvatar(
                  imageUrl: comment.anonymous ? null : comment.profileImageUrl,
                  nickname: comment.nickname,
                  certified: comment.anonymous ? false : comment.certified,
                  userRole: comment.anonymous ? null : comment.userRole,
                  radius: ResponsiveSize(context).w(isReply ? 13 : 16),
                  anonymous: comment.anonymous,
                ),
              ),
            ),
          ),
          const SizedBox(width: AppDimens.space10),
          Expanded(child: _buildBody(colors)),
          _buildMenu(context, colors),
        ],
      ),
    );
  }

  Widget _buildBody(AbstractThemeColors colors) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Text(
              comment.nickname,
              style: TextStyle(
                color: colors.textSecondary,
                fontSize: AppDimens.fontSizeXs,
                fontWeight: FontWeight.bold,
              ),
            ),
            if (!comment.anonymous)
              InlineBadge(
                userRole: comment.userRole,
                certified: comment.certified,
              ),
          ],
        ),
        Row(
          children: [
            Text(
              comment.createdAt.relativeTime,
              style: TextStyle(
                fontSize: AppDimens.fontSizeTiny,
                color: colors.textSecondary.withValues(alpha: 0.6),
              ),
            ),
            if (comment.isEdited) ...[
              const SizedBox(width: AppDimens.space4),
              Text(
                'edited'.tr(),
                style: TextStyle(
                  fontSize: AppDimens.fontSizeMini,
                  color: colors.textSecondary.withValues(alpha: 0.45),
                ),
              ),
            ],
          ],
        ),
        const SizedBox(height: 2),
        ExpandableText(
          text: comment.content,
          style: TextStyle(color: colors.textTitle),
        ),
        const SizedBox(height: AppDimens.space4),
        _buildActions(colors),
      ],
    );
  }

  Widget _buildActions(AbstractThemeColors colors) {
    return Row(
      children: [
        _LikeButton(
          key: ValueKey(comment.id),
          liked: comment.liked,
          likeCount: comment.likeCount,
          onToggle: onToggleLike,
        ),
        if (!isReply && onReply != null) ...[
          const SizedBox(width: AppDimens.space4),
          Semantics(
            button: true,
            label: 'reply_comment'.tr(),
            child: SizedBox(
              height: AppDimens.minTouchTarget,
              child: GestureDetector(
                onTap: onReply,
                behavior: HitTestBehavior.opaque,
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 4),
                  child: Center(
                    child: Text(
                      'reply_comment'.tr(),
                      style: TextStyle(
                        fontSize: AppDimens.fontSizeXxs,
                        color: colors.textSecondary,
                        fontWeight: FontWeight.w500,
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ],
      ],
    );
  }

  Widget _buildMenu(BuildContext context, AbstractThemeColors colors) {
    if (isOwn) {
      return _menuButton(
        colors: colors,
        onSelected: (value) => _onOwnMenuSelected(context, value),
        items: [
          buildPopupMenuItem(
            value: 'edit',
            icon: Icons.edit_outlined,
            label: 'edit_comment'.tr(),
            colors: colors,
            fontSize: AppDimens.fontSizeSm,
          ),
          const PopupMenuDivider(height: 1),
          buildPopupMenuItem(
            value: 'delete',
            icon: Icons.delete_outline_rounded,
            label: 'delete_comment'.tr(),
            colors: colors,
            danger: true,
            fontSize: AppDimens.fontSizeSm,
          ),
        ],
      );
    }
    if (onReport != null) {
      return _menuButton(
        colors: colors,
        onSelected: (value) {
          if (value == 'report') onReport!();
        },
        items: [
          buildPopupMenuItem(
            value: 'report',
            icon: Icons.flag_outlined,
            label: 'report_comment'.tr(),
            colors: colors,
            danger: true,
            fontSize: AppDimens.fontSizeSm,
          ),
        ],
      );
    }
    return const SizedBox.shrink();
  }

  Widget _menuButton({
    required AbstractThemeColors colors,
    required void Function(String) onSelected,
    required List<PopupMenuEntry<String>> items,
  }) {
    return PopupMenuButton<String>(
      icon: Icon(Icons.more_vert, size: 16, color: colors.textSecondary),
      color: colors.surface,
      elevation: 3,
      shadowColor: colors.cardShadow.withValues(alpha: 0.18),
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.all(Radius.circular(AppDimens.shapeDialog)),
      ),
      position: PopupMenuPosition.under,
      onSelected: onSelected,
      itemBuilder: (_) => items,
    );
  }

  Future<void> _onOwnMenuSelected(BuildContext context, String value) async {
    if (value == 'edit') {
      onEdit?.call();
    } else if (value == 'delete') {
      final confirmed = await showConfirmDialog(
        context,
        title: 'delete_comment'.tr(),
        content: 'delete_comment_confirm'.tr(),
        confirmLabel: 'delete_comment'.tr(),
      );
      if (confirmed) onDelete?.call();
    }
  }
}

/// 댓글 좋아요 버튼.
/// 탭 즉시 로컬 상태로 낙관적 반영하고 [onToggle] 결과가 실패면 되돌린다.
/// 상위 [CommentSection]의 commentsVersion을 올리지 않아, 댓글 하나를 좋아요
/// 눌러도 전체 댓글 리스트가 다시 빌드되지 않는다.
class _LikeButton extends StatefulWidget {
  final bool liked;
  final int likeCount;
  final Future<bool> Function()? onToggle;

  const _LikeButton({
    super.key,
    required this.liked,
    required this.likeCount,
    this.onToggle,
  });

  @override
  State<_LikeButton> createState() => _LikeButtonState();
}

class _LikeButtonState extends State<_LikeButton> {
  late bool _liked = widget.liked;
  late int _likeCount = widget.likeCount;

  @override
  void didUpdateWidget(covariant _LikeButton oldWidget) {
    super.didUpdateWidget(oldWidget);
    // 댓글 수정/삭제 등 다른 이유로 부모가 새 comment 데이터를 내려주면 동기화
    if (oldWidget.liked != widget.liked ||
        oldWidget.likeCount != widget.likeCount) {
      _liked = widget.liked;
      _likeCount = widget.likeCount;
    }
  }

  Future<void> _handleTap() async {
    final onToggle = widget.onToggle;
    if (onToggle == null) return;
    setState(() {
      _liked = !_liked;
      _likeCount += _liked ? 1 : -1;
    });
    final success = await onToggle();
    if (!success && mounted) {
      setState(() {
        _liked = !_liked;
        _likeCount += _liked ? 1 : -1;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.appColors;
    return Semantics(
      button: true,
      label: 'like'.tr(),
      child: ConstrainedBox(
        constraints: const BoxConstraints(
          minWidth: AppDimens.minTouchTarget,
          minHeight: AppDimens.minTouchTarget,
        ),
        child: GestureDetector(
          onTap: _handleTap,
          behavior: HitTestBehavior.opaque,
          child: Align(
            alignment: Alignment.centerLeft,
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 4),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(
                    _liked
                        ? Icons.favorite_rounded
                        : Icons.favorite_border_rounded,
                    size: 13,
                    color: _liked
                        ? colors.likeActiveColor
                        : colors.textSecondary,
                  ),
                  if (_likeCount > 0) ...[
                    const SizedBox(width: 3),
                    Text(
                      _likeCount.toString(),
                      style: TextStyle(
                        fontSize: AppDimens.fontSizeXxs,
                        color: colors.textSecondary,
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
