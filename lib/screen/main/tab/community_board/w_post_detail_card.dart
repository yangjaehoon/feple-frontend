import 'package:feple/common/app_events.dart';
import 'package:feple/model/post_changed_event.dart';
import 'package:share_plus/share_plus.dart';
import 'package:feple/common/common.dart';
import 'package:feple/common/util/app_route.dart';
import 'package:feple/common/util/block_action_helper.dart';
import 'package:feple/common/util/confirm_dialog.dart';
import 'package:feple/common/util/login_gate.dart';
import 'package:feple/common/widget/w_keyboard_dismiss.dart';
import 'package:feple/common/widget/w_write_post.dart';
import 'package:feple/model/post_draft.dart';
import 'package:feple/model/post_model.dart';
import 'package:feple/common/widget/w_report_sheet.dart';
import 'package:feple/injection.dart';
import 'package:feple/service/block_service.dart';
import 'package:feple/service/report_service.dart';
import 'package:feple/common/constant/app_dimensions.dart';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../../../provider/user_provider.dart';
import '../my_page/user_profile_navigation.dart';
import 'post_detail_notifier.dart';
import 'w_comment_input_bar.dart';
import 'w_like_comment_row.dart';
import 'w_post_comment_area.dart';
import 'w_post_content_section.dart';
import 'w_post_detail_app_bar.dart';
import 'w_post_header_section.dart';
import 'w_post_image_viewer.dart';
import 'package:feple/common/util/forced_refresh.dart';

class PostDetailCard extends StatefulWidget {
  final String boardName;
  final Post post;

  const PostDetailCard({
    super.key,
    required this.boardName,
    required this.post,
  });

  @override
  State<PostDetailCard> createState() => _PostDetailCardState();
}

class _PostDetailCardState extends State<PostDetailCard> {
  final _reportService = sl<ReportService>();
  final _blockService = sl<BlockService>();
  final _commentController = TextEditingController();
  late final PostDetailNotifier _notifier;
  int? _replyToCommentId;
  String? _replyToNickname;

  // 이 화면에서 수정하면 바뀐다
  late Post _post = widget.post;

  void _setReplyTo(int commentId, String nickname) {
    setState(() {
      _replyToCommentId = commentId;
      _replyToNickname = nickname;
    });
    _commentController.clear();
  }

  void _cancelReply() {
    setState(() {
      _replyToCommentId = null;
      _replyToNickname = null;
    });
  }

  @override
  void initState() {
    super.initState();
    // UserProvider가 없는 컨텍스트(일부 위젯 테스트)에서는 게스트로 보지 않는다(기존 동작).
    final userProvider = context.read<UserProvider?>();
    _notifier = PostDetailNotifier(
      postId: _post.id,
      initialLikeCount: _post.likeCount,
      initialViewCount: _post.viewCount,
      isGuest: userProvider != null && userProvider.currentUserId == null,
      onCommentPosted: () {
        if (!mounted) return;
        _commentController.clear();
        _cancelReply();
        FocusScope.of(context).unfocus();
      },
      onSuccess: (key) {
        if (!mounted) return;
        context.showSuccessSnackbar(key.tr());
      },
      onError: (key) {
        if (!mounted) return;
        context.showErrorSnackbar(key.tr());
      },
      onPostDeleted: () {
        AppEvents.postChanged.value = PostChangedEvent.deleted(_post.id);
        if (mounted) Navigator.of(context, rootNavigator: true).pop();
      },
    );
    _notifier.init();
  }

  @override
  void dispose() {
    _commentController.dispose();
    _notifier.dispose();
    super.dispose();
  }

  void _showImageViewer(BuildContext context, List<String> images, int initialIndex) {
    Navigator.of(context).push(
      PageRouteBuilder(
        opaque: false,
        barrierColor: Colors.black87,
        pageBuilder: (_, _, _) =>
            PostImageViewer(images: images, initialIndex: initialIndex),
      ),
    );
  }

  Future<void> _onMenuSelected(String value) async {
    switch (value) {
      case 'edit':
        await _onEditPost();
      case 'delete':
        await _onDeletePost();
      case 'report':
        await _onReportPost();
      case 'block':
        await _onBlockUser();
      case 'share':
        unawaited(SharePlus.instance.share(ShareParams(text: '${_post.title}\n\n${_post.content}')));
    }
  }

  Future<void> _onEditPost() async {
    await Navigator.push(
      context,
      SlideRoute(
        builder: (_) => WritePost(
          title: 'edit_post'.tr(),
          initialTitle: _post.title,
          initialContent: _post.content,
          initialImageUrls: _post.imageUrls,
          isEditing: true,
          onSubmit: _submitEdit,
        ),
      ),
    );
  }

  Future<void> _submitEdit(PostDraft draft) async {
    final imageUrls = await _notifier.updatePost(draft);
    if (!mounted) return;
    setState(() {
      _post = _post.copyWith(
        title: draft.title,
        content: draft.content,
        imageUrls: imageUrls,
        updatedAt: DateTime.now(),
      );
    });
    if (imageUrls == null) {
      context.showErrorSnackbar('post_updated_image_refresh_failed'.tr());
    } else {
      context.showSuccessSnackbar('post_updated'.tr());
    }
  }

  Future<void> _onDeletePost() async {
    final confirmed = await showConfirmDialog(
      context,
      title: 'delete_post'.tr(),
      content: 'delete_post_confirm'.tr(),
      confirmLabel: 'delete_post'.tr(),
    );
    if (confirmed) await _notifier.deletePost();
  }

  Future<void> _onReportPost() async {
    if (!await ensureLoggedIn(context)) return;
    if (!mounted) return;
    unawaited(showReportSheet(
      context,
      titleKey: 'report_post',
      onSubmit: (reason, detail) =>
          _reportService.submitReport(_post.id, reason, detail: detail),
      duplicateErrorKey: 'report_duplicate',
    ));
  }

  Future<void> _onBlockUser() async {
    final authorId = _post.userId;
    if (authorId == null) return;
    if (!await ensureLoggedIn(context)) return;
    if (!mounted) return;
    final success = await confirmAndToggleBlock(
      context,
      blockService: _blockService,
      userId: authorId,
      nickname: _post.nickname,
      block: true,
    );
    if (success && mounted) Navigator.pop(context);
  }

  Widget _buildScrollContent(AbstractThemeColors colors, int? userId) {
    return RefreshIndicator(
      color: colors.activate,
      onRefresh: () => withForcedRefresh(_notifier.refresh),
      child: SingleChildScrollView(
        physics: const AlwaysScrollableScrollPhysics(),
        padding: const EdgeInsets.all(16.0),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            PostHeaderSection(
              title: _post.title,
              nickname: _post.nickname,
              profileImageUrl: _post.profileImageUrl,
              certified: _post.certified,
              userRole: _post.userRole,
              anonymous: _post.anonymous,
              authorLevel: _post.authorLevel,
              createdAt: _post.createdAt,
              updatedAt: _post.updatedAt,
              onAuthorTap: () => navigateToPostAuthor(
                context,
                userId: _post.userId,
                nickname: _post.nickname,
                profileImageUrl: _post.profileImageUrl,
              ),
            ),
            Divider(thickness: 1, height: 24, color: colors.listDivider),
            PostContentSection(
              content: _post.content,
              imageUrls: _post.imageUrls,
              onImageTap: (i) => _showImageViewer(context, _post.imageUrls, i),
            ),
            Divider(thickness: 1, height: 40, color: colors.listDivider),
            _buildInteractionArea(colors, userId),
            const SizedBox(height: AppDimens.space24),
            PostCommentArea(
              notifier: _notifier,
              currentUserId: userId,
              onReply: _setReplyTo,
            ),
            const SizedBox(height: AppDimens.space16),
          ],
        ),
      ),
    );
  }

  // 좋아요/스크랩/조회수 변경 시만 리빌드 — 댓글 리빌드와 분리
  Widget _buildInteractionArea(AbstractThemeColors colors, int? userId) {
    return ListenableBuilder(
      listenable: _notifier,
      builder: (_, _) => Column(
        children: [
          LikeCommentRow(
            interaction: PostInteractionData(
              liked: _notifier.liked,
              likeCount: _notifier.likeCount,
              commentCount: _notifier.comments.length,
              scraped: _notifier.scraped,
              scrapCount: _notifier.scrapCount,
            ),
            onLikeTap: () async {
              if (!await ensureLoggedIn(context)) return;
              if (!mounted) return;
              // 로그인 성공 직후엔 userId가 null이었을 수 있으므로 최신값을 다시 읽는다.
              unawaited(_notifier.toggleLike(context.read<UserProvider>().currentUserId));
            },
            onScrapTap: () async {
              if (!await ensureLoggedIn(context)) return;
              if (!mounted) return;
              unawaited(_notifier.toggleScrap(context.read<UserProvider>().currentUserId));
            },
          ),
          const SizedBox(height: AppDimens.space8),
          _buildViewCountRow(colors),
        ],
      ),
    );
  }

  Widget _buildViewCountRow(AbstractThemeColors colors) {
    return Row(
      children: [
        Icon(
          Icons.remove_red_eye_outlined,
          size: 14,
          color: colors.textSecondary.withValues(alpha: 0.5),
        ),
        const SizedBox(width: AppDimens.space4),
        Text(
          'view_count'.tr(args: [_notifier.viewCount.toDisplayCount(context.locale.languageCode)]),
          style: TextStyle(
            fontSize: AppDimens.fontSizeXs,
            color: colors.textSecondary.withValues(alpha: 0.5),
          ),
        ),
      ],
    );
  }

  Widget _buildBottomBar(int? userId) {
    // 좋아요/스크랩 토글(전체 notifier)이 아니라 isSubmitting/commentError만
    // 담긴 inputBarState를 구독 — 포스트 좋아요를 눌러도 입력창은 안 그려짐
    return ValueListenableBuilder(
      valueListenable: _notifier.inputBarState,
      builder: (_, state, _) => CommentInputBar(
        controller: _commentController,
        isSubmitting: state.isSubmitting,
        onSubmit: (anonymous) async {
          if (!await ensureLoggedIn(context)) return;
          if (!mounted) return;
          unawaited(_notifier.submitComment(
            _commentController.text.trim(),
            parentId: _replyToCommentId,
            anonymous: anonymous,
          ));
        },
        errorText: state.commentError?.tr(),
        replyToNickname: _replyToNickname,
        onCancelReply: _cancelReply,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.appColors;
    // 이 화면에서 로그인하면 본인 글·댓글 메뉴가 바로 나타나도록 구독한다
    final userId = context.select((UserProvider p) => p.currentUserId);
    final bool isOwn = userId != null && userId == _post.userId;

    return Scaffold(
      resizeToAvoidBottomInset: true,
      bottomNavigationBar: _buildBottomBar(userId),
      body: KeyboardDismiss(
        child: Column(
          children: [
            PostDetailAppBar(
              title: widget.boardName,
              isOwn: isOwn,
              onSelected: _onMenuSelected,
            ),
            Expanded(
              child: Container(
                color: colors.backgroundMain,
                child: _buildScrollContent(colors, userId),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
