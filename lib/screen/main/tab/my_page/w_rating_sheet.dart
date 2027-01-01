import 'package:feple/common/common.dart';
import 'package:feple/common/constant/app_dimensions.dart';
import 'package:feple/common/exception/banned_word_exception.dart';
import 'package:feple/common/util/bottom_sheet_helper.dart';
import 'package:feple/common/util/confirm_dialog.dart';
import 'package:feple/common/util/dio_error_helper.dart';
import 'package:feple/common/widget/w_bottom_sheet_handle.dart';
import 'package:feple/common/widget/w_loading_button.dart';
import 'package:flutter/material.dart';

typedef RatingResult = ({int rating, String? review});

/// 별점·한줄평 입력 시트를 열고, 저장에 성공하면 저장한 값을 돌려준다.
///
/// 끌어내리기는 작성 중 확인(PopScope)을 거치지 않고 시트를 닫으므로 막는다.
Future<RatingResult?> showRatingSheet(
  BuildContext context, {
  required String festivalTitle,
  required int? initialRating,
  required String? initialReview,
  required Future<void> Function(RatingResult result) onSubmit,
}) =>
    showAppBottomSheet<RatingResult>(
      context,
      useRootNavigator: true,
      isDismissible: false,
      enableDrag: false,
      builder: (_) => RatingSheet(
        festivalTitle: festivalTitle,
        initialRating: initialRating,
        initialReview: initialReview,
        onSubmit: onSubmit,
      ),
    );

/// 별점·한줄평 입력 바텀시트. 저장이 끝날 때까지 열려 있어, 실패해도 쓴 내용이 남는다.
/// 성공하면 Navigator.pop으로 [RatingResult]를 반환한다.
class RatingSheet extends StatefulWidget {
  final String festivalTitle;
  final int? initialRating;
  final String? initialReview;
  final Future<void> Function(RatingResult result) onSubmit;

  const RatingSheet({
    super.key,
    required this.festivalTitle,
    this.initialRating,
    this.initialReview,
    required this.onSubmit,
  });

  @override
  State<RatingSheet> createState() => _RatingSheetState();
}

class _RatingSheetState extends State<RatingSheet> {
  int _selectedRating = 0;
  bool _isSubmitting = false;
  String? _reviewError;
  String? _submitError;
  late final TextEditingController _reviewController;

  @override
  void initState() {
    super.initState();
    _selectedRating = widget.initialRating ?? 0;
    _reviewController = TextEditingController(text: widget.initialReview ?? '');
  }

  @override
  void dispose() {
    _reviewController.dispose();
    super.dispose();
  }

  bool get _isDirty {
    final review = _reviewController.text.trim();
    return _selectedRating != (widget.initialRating ?? 0) ||
        review != (widget.initialReview ?? '');
  }

  Future<void> _handleClose() async {
    if (_isSubmitting) return;
    if (!_isDirty) {
      Navigator.pop(context);
      return;
    }
    final ctx = context;
    final confirmed = await showConfirmDialog(
      ctx,
      title: 'discard_changes'.tr(),
      content: 'discard_changes_msg'.tr(),
      confirmLabel: 'discard'.tr(),
    );
    if (confirmed && ctx.mounted) Navigator.pop(ctx);
  }

  Future<void> _submit() async {
    if (_selectedRating == 0 || _isSubmitting) return;
    final review = _reviewController.text.trim();
    final result = (
      rating: _selectedRating,
      review: review.isEmpty ? null : review,
    );
    setState(() {
      _isSubmitting = true;
      _reviewError = null;
      _submitError = null;
    });
    try {
      await widget.onSubmit(result);
      if (mounted) Navigator.pop(context, result);
    } catch (e) {
      debugPrint('[RatingSheet] 별점 저장 실패: $e');
      if (mounted) _showSubmitError(e);
    }
  }

  // 스낵바는 이 시트 뒤에 가려지므로 시트 안에 표시한다
  void _showSubmitError(Object error) {
    setState(() {
      _isSubmitting = false;
      if (error is BannedWordException) {
        _reviewError = 'post_banned_word'.tr();
      } else {
        _submitError = networkAwareErrorKey(error, 'rating_submit_failed').tr();
      }
    });
  }

  void _onReviewChanged(String _) {
    if (_reviewError != null) setState(() => _reviewError = null);
  }

  Widget _buildHeader(AbstractThemeColors colors) {
    return Row(
      children: [
        Expanded(
          child: Text(
            'rating_title'.tr(),
            style: TextStyle(
              fontSize: AppDimens.fontSizeXxl,
              fontWeight: FontWeight.w700,
              color: colors.textTitle,
            ),
          ),
        ),
        IconButton(
          tooltip: 'close'.tr(),
          onPressed: _handleClose,
          icon: Icon(Icons.close_rounded, color: colors.textSecondary),
        ),
      ],
    );
  }

  Widget _buildStarRow() {
    return Row(
      mainAxisAlignment: MainAxisAlignment.center,
      children: List.generate(5, (i) {
        return Semantics(
          button: true,
          label: 'rating_star_label'.tr(args: ['${i + 1}']),
          selected: i < _selectedRating,
          child: GestureDetector(
            onTap: _isSubmitting
                ? null
                : () => setState(() => _selectedRating = i + 1),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 6),
              child: Icon(
                i < _selectedRating
                    ? Icons.star_rounded
                    : Icons.star_outline_rounded,
                color: Colors.amber,
                size: 40,
              ),
            ),
          ),
        );
      }),
    );
  }

  Widget _buildReviewField(AbstractThemeColors colors) {
    return TextField(
      controller: _reviewController,
      enabled: !_isSubmitting,
      onChanged: _onReviewChanged,
      maxLength: 100,
      maxLines: 2,
      style: TextStyle(fontSize: AppDimens.fontSizeMd, color: colors.textTitle),
      decoration: InputDecoration(
        errorText: _reviewError,
        hintText: 'rating_review_hint'.tr(),
        hintStyle: TextStyle(color: colors.textSecondary),
        counterStyle: TextStyle(
          color: colors.textSecondary,
          fontSize: AppDimens.fontSizeXxs,
        ),
        filled: true,
        fillColor: colors.surface,
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(AppDimens.radiusSmall),
          borderSide: BorderSide.none,
        ),
        contentPadding: const EdgeInsets.symmetric(
          horizontal: 14,
          vertical: 12,
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.appColors;
    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) {
        if (didPop) return;
        _handleClose();
      },
      child: Container(
        decoration: BoxDecoration(
          color: colors.backgroundMain,
          borderRadius: const BorderRadius.vertical(
            top: Radius.circular(AppDimens.shapeSheet),
          ),
        ),
        padding: EdgeInsets.only(
          bottom:
              MediaQuery.viewInsetsOf(context).bottom +
              MediaQuery.paddingOf(context).bottom,
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const BottomSheetHandle(),
            const SizedBox(height: AppDimens.space12),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 20),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  _buildHeader(colors),
                  const SizedBox(height: AppDimens.space4),
                  Text(
                    widget.festivalTitle,
                    style: TextStyle(
                      fontSize: AppDimens.fontSizeSm,
                      color: colors.textSecondary,
                    ),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                  const SizedBox(height: AppDimens.space20),
                  _buildStarRow(),
                  const SizedBox(height: AppDimens.space20),
                  _buildReviewField(colors),
                  if (_submitError case final message?) ...[
                    const SizedBox(height: AppDimens.space4),
                    Text(
                      message,
                      style: TextStyle(
                        fontSize: AppDimens.fontSizeSm,
                        color: colors.error,
                      ),
                    ),
                  ],
                  const SizedBox(height: AppDimens.space12),
                  LoadingButton(
                    label: 'done'.tr(),
                    onPressed: _selectedRating > 0 ? _submit : null,
                    isLoading: _isSubmitting,
                    backgroundColor: colors.activate,
                  ),
                  const SizedBox(height: AppDimens.space16),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
