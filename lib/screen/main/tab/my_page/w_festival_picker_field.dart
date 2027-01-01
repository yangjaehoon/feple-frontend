import 'package:feple/common/common.dart';
import 'package:feple/common/constant/app_dimensions.dart';
import 'package:feple/common/util/bottom_sheet_helper.dart';
import 'package:feple/common/util/dio_error_helper.dart';
import 'package:feple/common/widget/w_skeleton_box.dart';
import 'package:feple/injection.dart';
import 'package:feple/model/festival_model.dart';
import 'package:feple/screen/main/tab/my_page/w_festival_search_sheet.dart';
import 'package:feple/service/festival_service.dart';
import 'package:flutter/material.dart';

/// 페스티벌 하나를 고르는 입력칸. 목록을 직접 불러오고, 실패하면 재시도를 보여준다.
/// 인증 사진 제출·페스티벌 일기 작성에서 공용으로 쓴다.
class FestivalPickerField extends StatefulWidget {
  final FestivalModel? selected;
  final ValueChanged<FestivalModel> onChanged;
  final bool enabled;

  const FestivalPickerField({
    super.key,
    required this.selected,
    required this.onChanged,
    this.enabled = true,
  });

  @override
  State<FestivalPickerField> createState() => _FestivalPickerFieldState();
}

class _FestivalPickerFieldState extends State<FestivalPickerField> {
  List<FestivalModel>? _festivals;
  Object? _loadError;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final festivals = await sl<FestivalService>().fetchAll();
      if (mounted) setState(() => _festivals = festivals);
    } catch (e) {
      debugPrint('[FestivalPicker] 페스티벌 목록 로드 실패: $e');
      if (mounted) setState(() => _loadError = e);
    }
  }

  void _retry() {
    setState(() => _loadError = null);
    _load();
  }

  Future<void> _openSearchSheet(List<FestivalModel> festivals) async {
    final picked = await showAppBottomSheet<FestivalModel>(
      context,
      builder: (_) => FestivalSearchSheet(festivals: festivals),
    );
    if (mounted && picked != null) widget.onChanged(picked);
  }

  @override
  Widget build(BuildContext context) {
    final error = _loadError;
    if (error != null) return _buildError(error, context.appColors);
    final festivals = _festivals;
    if (festivals == null) {
      return const SkeletonBox(
        height: 50,
        borderRadius:
            BorderRadius.all(Radius.circular(AppDimens.cardRadiusTiny)),
      );
    }
    return _buildSelector(festivals);
  }

  Widget _buildError(Object error, AbstractThemeColors colors) {
    return Row(
      children: [
        Icon(Icons.error_outline, color: colors.error, size: 18),
        const SizedBox(width: AppDimens.space8),
        Expanded(
          child: Text(
            fetchFailureText(error),
            style: TextStyle(
              fontSize: AppDimens.fontSizeSm,
              color: colors.textSecondary,
            ),
          ),
        ),
        TextButton(
          onPressed: _retry,
          child: Text(
            'retry'.tr(),
            style: TextStyle(
              color: colors.activate,
              fontSize: AppDimens.fontSizeSm,
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildSelector(List<FestivalModel> festivals) {
    return InkWell(
      onTap: widget.enabled ? () => _openSearchSheet(festivals) : null,
      borderRadius: BorderRadius.circular(AppDimens.cardRadiusTiny),
      child: InputDecorator(
        decoration: InputDecoration(
          labelText: 'tab_concert'.tr(),
          border: OutlineInputBorder(
            borderRadius: BorderRadius.circular(AppDimens.cardRadiusTiny),
          ),
          contentPadding:
              const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
          suffixIcon: const Icon(Icons.arrow_drop_down),
        ),
        isEmpty: widget.selected == null,
        child: Text(
          widget.selected?.displayTitle(context.isEnglish) ?? '',
          style: const TextStyle(fontSize: AppDimens.fontSizeMd),
          overflow: TextOverflow.ellipsis,
        ),
      ),
    );
  }
}
