import 'package:feple/common/common.dart';
import 'package:feple/common/constant/app_dimensions.dart';
import 'package:feple/common/util/certification_submit_helper.dart';
import 'package:feple/common/widget/w_bottom_sheet_handle.dart';
import 'package:feple/common/widget/w_loading_button.dart';
import 'package:feple/model/festival_model.dart';
import 'package:feple/screen/main/tab/my_page/w_festival_picker_field.dart';
import 'package:feple/service/certification_service.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:image_picker/image_picker.dart';

class SubmitCertificationSheet extends StatefulWidget {
  final CertificationService certService;

  const SubmitCertificationSheet({super.key, required this.certService});

  @override
  State<SubmitCertificationSheet> createState() =>
      _SubmitCertificationSheetState();
}

class _SubmitCertificationSheetState extends State<SubmitCertificationSheet> {
  FestivalModel? _selectedFestival;
  bool _submitting = false;
  bool _submitSuccess = false;

  Future<void> _submit() async {
    if (_submitting) return;
    final festival = _selectedFestival;
    if (festival == null) {
      context.showInfoSnackbar('select_festival_required_msg'.tr());
      return;
    }

    // 사진 선택 전에 잠가야 빠르게 두 번 눌러도 선택 창이 한 번만 열린다
    setState(() => _submitting = true);
    final success = await _pickAndUpload(festival.id);
    if (!mounted) return;
    if (!success) {
      setState(() => _submitting = false);
      return;
    }
    setState(() => _submitSuccess = true);
    await Future.delayed(AppDimens.animSuccessDelay);
    if (!mounted) return;
    Navigator.pop(context, true);
  }

  Future<bool> _pickAndUpload(int festivalId) async {
    final Uint8List imageData;
    try {
      final picked = await ImagePicker().pickImage(
        source: ImageSource.gallery,
        maxWidth: 1920,
        maxHeight: 1920,
      );
      if (picked == null) return false;
      imageData = await picked.readAsBytes();
    } catch (e) {
      debugPrint('image pick error: $e');
      if (mounted) context.showErrorSnackbar('photo_pick_failed'.tr());
      return false;
    }
    if (!mounted) return false;
    return submitCertification(
      context,
      certService: widget.certService,
      festivalId: festivalId,
      imageData: imageData,
    );
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.appColors;

    // 올리는 중에 닫으면 신청은 접수되는데 목록에는 반영되지 않는다
    return PopScope(
      canPop: !_submitting,
      child: Material(
        color: colors.backgroundMain,
        borderRadius: const BorderRadius.vertical(
          top: Radius.circular(AppDimens.shapeSheet),
        ),
        clipBehavior: Clip.antiAlias,
        child: Padding(
          padding: EdgeInsets.only(
            bottom:
                MediaQuery.viewInsetsOf(context).bottom +
                kBottomNavigationBarHeight +
                MediaQuery.paddingOf(context).bottom +
                24,
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const SizedBox(height: AppDimens.space12),
              const BottomSheetHandle(),
              _buildSheetHeader(colors),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 20),
                child: FestivalPickerField(
                  selected: _selectedFestival,
                  onChanged: (festival) =>
                      setState(() => _selectedFestival = festival),
                  enabled: !_submitting,
                ),
              ),
              const SizedBox(height: AppDimens.space16),
              _buildSubmitButton(colors),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildSheetHeader(AbstractThemeColors colors) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(20, 16, 20, 4),
          child: Text(
            'cert_submit_title'.tr(),
            style: TextStyle(
              fontSize: AppDimens.fontSizeXxl,
              fontWeight: FontWeight.w800,
              color: colors.textTitle,
            ),
          ),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(20, 4, 20, 12),
          child: Text(
            'cert_photo_guide'.tr(),
            style: TextStyle(
              fontSize: AppDimens.fontSizeSm,
              color: colors.textSecondary,
              height: 1.5,
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildSubmitButton(AbstractThemeColors colors) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 20),
      child: LoadingButton(
        label: 'cert_select_photo'.tr(),
        icon: Icons.add_photo_alternate_rounded,
        isLoading: _submitting,
        isSuccess: _submitSuccess,
        onPressed: _submit,
        backgroundColor: colors.certRingColor,
        height: 50,
        borderRadius: 12,
      ),
    );
  }
}
