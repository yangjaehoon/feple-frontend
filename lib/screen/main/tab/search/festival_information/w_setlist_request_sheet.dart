import 'package:feple/common/common.dart';
import 'package:feple/common/constant/app_dimensions.dart';
import 'package:feple/common/util/confirm_dialog.dart';
import 'package:feple/common/widget/w_bottom_sheet_handle.dart';
import 'package:feple/common/widget/w_loading_button.dart';
import 'package:feple/injection.dart';
import 'package:feple/model/festival_setlist_entry.dart';
import 'package:feple/service/festival_detail_service.dart';
import 'package:flutter/material.dart';

/// 셋리스트 수정·추가 요청을 보내는 바텀시트.
class SetlistRequestSheet extends StatefulWidget {
  final int festivalId;
  final FestivalSetlistEntry entry;

  const SetlistRequestSheet({
    super.key,
    required this.festivalId,
    required this.entry,
  });

  @override
  State<SetlistRequestSheet> createState() => _SetlistRequestSheetState();
}

class _SetlistRequestSheetState extends State<SetlistRequestSheet> {
  final _controller = TextEditingController();
  bool _submitting = false;
  String? _messageError;

  bool get _isDirty => _controller.text.trim().isNotEmpty;

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  Future<void> _handleClose() async {
    if (_submitting) return;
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
    if (_submitting) return;
    final message = _controller.text.trim();
    // 그냥 return하면 버튼을 눌러도 아무 일도 일어나지 않아 고장으로 보인다
    if (message.isEmpty) {
      setState(() => _messageError = 'setlist_request_required'.tr());
      return;
    }
    setState(() {
      _messageError = null;
      _submitting = true;
    });
    try {
      await sl<FestivalDetailService>().submitSetlistRequest(
        festivalId: widget.festivalId,
        artistFestivalId: widget.entry.artistFestivalId,
        message: message,
      );
      if (mounted) {
        context.showSuccessSnackbar('setlist_request_sent'.tr());
        Navigator.pop(context);
      }
    } catch (e) {
      debugPrint('[Setlist] 요청 전송 실패: $e');
      if (mounted) context.showErrorSnackbar('setlist_request_failed'.tr());
    } finally {
      if (mounted) setState(() => _submitting = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.appColors;
    final bottomInset = MediaQuery.viewInsetsOf(context).bottom;
    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) {
        if (didPop) return;
        _handleClose();
      },
      child: Material(
      color: colors.surface,
      borderRadius: const BorderRadius.vertical(
        top: Radius.circular(AppDimens.shapeSheet),
      ),
      clipBehavior: Clip.antiAlias,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          const SizedBox(height: AppDimens.space12),
          const BottomSheetHandle(),
          _buildHeader(colors),
          SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(20, 0, 20, 0),
            child: _buildTextField(colors),
          ),
          _buildFooter(colors),
          SizedBox(height: bottomInset),
        ],
      ),
      ),
    );
  }

  Widget _buildHeader(AbstractThemeColors colors) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 16, 20, 12),
      child: Row(
        children: [
          Flexible(
            child: Text(
              widget.entry.displayName(context.isEnglish),
              style: TextStyle(
                fontSize: AppDimens.fontSizeXl,
                fontWeight: FontWeight.w700,
                color: colors.textTitle,
              ),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
          ),
          const SizedBox(width: AppDimens.space6),
          Text(
            'setlist_request'.tr(),
            style: TextStyle(
              fontSize: AppDimens.fontSizeSm,
              color: colors.textSecondary,
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildTextField(AbstractThemeColors colors) {
    return TextField(
      controller: _controller,
      maxLines: 6,
      maxLength: 500,
      onChanged: (_) {
        if (_messageError != null) setState(() => _messageError = null);
      },
      decoration: InputDecoration(
        hintText: 'setlist_request_hint'.tr(),
        errorText: _messageError,
        hintStyle: TextStyle(
          color: colors.textSecondary,
          fontSize: AppDimens.fontSizeSm,
          height: 1.5,
        ),
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(AppDimens.radiusMedium),
          borderSide: BorderSide(color: colors.listDivider),
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(AppDimens.radiusMedium),
          borderSide: BorderSide(color: colors.listDivider),
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(AppDimens.radiusMedium),
          borderSide: BorderSide(color: colors.activate, width: 1.5),
        ),
        contentPadding: const EdgeInsets.all(14),
      ),
      style: TextStyle(
        fontSize: AppDimens.fontSizeSm,
        color: colors.textTitle,
        height: 1.5,
      ),
    );
  }

  Widget _buildFooter(AbstractThemeColors colors) {
    return SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 16),
        child: Row(
          children: [
            Expanded(
              child: OutlinedButton(
                onPressed: _submitting ? null : _handleClose,
                style: OutlinedButton.styleFrom(
                  side: BorderSide(color: colors.activate),
                  foregroundColor: colors.activate,
                  padding: const EdgeInsets.symmetric(vertical: 14),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(AppDimens.radiusMedium),
                  ),
                ),
                child: Text('cancel'.tr()),
              ),
            ),
            const SizedBox(width: AppDimens.space12),
            Expanded(
              child: LoadingButton(
                label: 'setlist_request_submit'.tr(),
                onPressed: _submit,
                isLoading: _submitting,
                backgroundColor: colors.activate,
              ),
            ),
          ],
        ),
      ),
    );
  }
}
