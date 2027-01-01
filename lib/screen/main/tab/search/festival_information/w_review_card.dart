import 'package:feple/common/util/nickname_initial.dart';
import 'package:feple/common/common.dart';
import 'package:feple/common/constant/app_dimensions.dart';
import 'package:feple/common/util/login_gate.dart';
import 'package:feple/common/util/responsive_size.dart';
import 'package:feple/common/widget/w_expandable_text.dart';
import 'package:feple/common/widget/w_report_sheet.dart';
import 'package:feple/common/widget/w_star_rating_row.dart';
import 'package:feple/injection.dart';
import 'package:feple/model/festival_review.dart';
import 'package:feple/service/certification_service.dart';
import 'package:feple/service/report_service.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

/// 페스티벌 리뷰 시트의 리뷰 한 건 — 아바타·닉네임·별점·본문 + 좋아요(낙관적) + 신고.
///
/// 후기에는 작성자 프로필로 가는 길이 없어 차단할 수 없으므로, 신고가 유일한 조치 경로다.
class ReviewCard extends StatefulWidget {
  final FestivalReview review;
  final AbstractThemeColors colors;
  final CertificationService certService;

  /// 이 후기를 게스트로 받아 내 좋아요 여부를 모를 때만 넘긴다. 로그인한 뒤 호출하면
  /// 내 좋아요 여부가 담긴 [review]로 이 카드가 다시 그려진 뒤 완료된다.
  final Future<void> Function()? reloadAsMember;

  const ReviewCard({
    super.key,
    required this.review,
    required this.colors,
    required this.certService,
    this.reloadAsMember,
  });

  @override
  State<ReviewCard> createState() => _ReviewCardState();
}

class _ReviewCardState extends State<ReviewCard> {
  late int _likeCount;
  late bool _likedByMe;
  bool _isSubmitting = false;

  @override
  void initState() {
    super.initState();
    _applyReview(widget.review);
  }

  @override
  void didUpdateWidget(ReviewCard oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!identical(oldWidget.review, widget.review)) _applyReview(widget.review);
  }

  void _applyReview(FestivalReview review) {
    _likeCount = review.likeCount;
    _likedByMe = review.likedByMe;
  }

  // 신고할 내용(한줄 후기 글)이 있는 남의 후기에만 신고 버튼을 보인다
  bool get _canReport {
    final review = widget.review;
    final text = review.userReview;
    return !review.mine && text != null && text.isNotEmpty;
  }

  Future<void> _report() async {
    if (!await ensureLoggedIn(context)) return;
    if (!mounted) return;
    await showReportSheet(
      context,
      titleKey: 'report_review',
      onSubmit: (reason, detail) => sl<ReportService>().submitReviewReport(
        widget.review.reviewId,
        reason,
        detail: detail,
      ),
      duplicateErrorKey: 'report_review_duplicate',
    );
  }

  Future<void> _toggleLike() async {
    if (_isSubmitting) return;
    final wantLiked = !_likedByMe; // 다시 받아 값이 바뀌기 전, 사용자가 원한 상태
    if (!await ensureLoggedIn(context)) return;
    if (!mounted || _isSubmitting) return;
    unawaited(HapticFeedback.lightImpact());
    _isSubmitting = true;
    try {
      if (!await _syncMyLike() || !mounted) return;
      if (_likedByMe != wantLiked) await _submitLikeToggle();
    } finally {
      _isSubmitting = false;
    }
  }

  /// 서버의 좋아요는 토글이라 내 좋아요 여부를 모르고 보내면 이미 누른 좋아요가
  /// 취소된다. 게스트로 받은 후기면 먼저 다시 받아 온다.
  Future<bool> _syncMyLike() async {
    final reload = widget.reloadAsMember;
    if (reload == null) return true;
    try {
      await reload();
      // 다시 받는 데 성공했을 때만 reloadAsMember가 비워진다
      return mounted && widget.reloadAsMember == null;
    } catch (e) {
      debugPrint('[ReviewCard] reload error: $e');
      if (mounted) context.showErrorSnackbar('like_failed'.tr());
      return false;
    }
  }

  Future<void> _submitLikeToggle() async {
    final wasLiked = _likedByMe;
    setState(() {
      _likedByMe = !wasLiked;
      _likeCount += wasLiked ? -1 : 1;
    });
    try {
      await widget.certService.toggleReviewLike(widget.review.reviewId);
    } catch (e) {
      debugPrint('[ReviewCard] like toggle error: $e');
      if (!mounted) return;
      setState(() {
        _likedByMe = wasLiked;
        _likeCount += wasLiked ? 1 : -1;
      });
      context.showErrorSnackbar('like_failed'.tr());
    }
  }

  @override
  Widget build(BuildContext context) {
    final colors = widget.colors;
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 14, 20, 0),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              _buildAvatar(colors),
              const SizedBox(width: AppDimens.space10),
              Expanded(child: _buildContent(colors)),
            ],
          ),
          const SizedBox(height: AppDimens.space8),
          _buildActions(colors),
          const SizedBox(height: AppDimens.space10),
          Divider(color: colors.divider, height: 1),
        ],
      ),
    );
  }

  Widget _buildAvatar(AbstractThemeColors colors) {
    final nickname = widget.review.nickname;
    final initial = nicknameInitial(nickname);
    return CircleAvatar(
      radius: ResponsiveSize(context).w(19),
      backgroundColor: colors.surface,
      child: Text(
        initial,
        style: TextStyle(
          fontSize: AppDimens.fontSizeMd,
          fontWeight: FontWeight.w700,
          color: colors.activate,
        ),
      ),
    );
  }

  Widget _buildContent(AbstractThemeColors colors) {
    final review = widget.review;
    final hasReviewText =
        review.userReview != null && review.userReview!.isNotEmpty;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Expanded(
              child: Text(
                review.nickname,
                style: TextStyle(
                  fontSize: AppDimens.fontSizeSm,
                  fontWeight: FontWeight.w600,
                  color: colors.textTitle,
                ),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
            ),
            if (review.ratedAt != null) ...[
              const SizedBox(width: AppDimens.space8),
              Text(
                review.ratedAt!,
                style: TextStyle(
                  fontSize: AppDimens.fontSizeXxs,
                  color: colors.textSecondary,
                ),
              ),
            ],
          ],
        ),
        const SizedBox(height: 3),
        StarRatingRow(rating: review.rating.toDouble(), size: 13),
        if (hasReviewText) ...[
          const SizedBox(height: AppDimens.space6),
          ExpandableText(
            text: review.userReview!,
            style: TextStyle(
              fontSize: AppDimens.fontSizeMd,
              color: colors.textTitle,
              height: 1.5,
            ),
            maxLines: 4,
          ),
        ],
      ],
    );
  }

  Widget _buildActions(AbstractThemeColors colors) {
    return Row(
      mainAxisAlignment: MainAxisAlignment.end,
      children: [
        if (_canReport) ...[
          Semantics(
            container: true,
            button: true,
            label: 'report_review'.tr(),
            child: GestureDetector(
              onTap: _report,
              behavior: HitTestBehavior.opaque,
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 2),
                child: Icon(
                  Icons.flag_outlined,
                  size: 14,
                  color: colors.textSecondary,
                ),
              ),
            ),
          ),
          const SizedBox(width: AppDimens.space8),
        ],
        GestureDetector(
          onTap: _toggleLike,
          behavior: HitTestBehavior.opaque,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 2),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(
                  _likedByMe
                      ? Icons.thumb_up_rounded
                      : Icons.thumb_up_outlined,
                  size: 14,
                  color: _likedByMe ? colors.activate : colors.textSecondary,
                ),
                if (_likeCount > 0) ...[
                  const SizedBox(width: AppDimens.space4),
                  Text(
                    '$_likeCount',
                    style: TextStyle(
                      fontSize: AppDimens.fontSizeXxs,
                      color: _likedByMe
                          ? colors.activate
                          : colors.textSecondary,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ],
              ],
            ),
          ),
        ),
      ],
    );
  }
}
