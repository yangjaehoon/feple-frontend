import 'package:feple/common/common.dart';
import 'package:feple/common/constant/app_dimensions.dart';
import 'package:feple/model/festival_preview.dart';
import 'package:feple/model/photo_destination.dart';
import 'package:feple/screen/main/tab/search/artist_page/image_collection/photo_category_style.dart';
import 'package:flutter/material.dart';

/// 사진 업로드/수정 시 페스티벌 또는 프로필·배경 카테고리를 고르는 공용 드롭다운.
/// [w_image_upload.dart]/[w_edit_photo_sheet.dart]가 festivals 로딩 방식만
/// 다르고(FutureBuilder vs 사전 로드) 나머지 구성이 동일했던 것을 공유한다.
class FestivalDestinationDropdown extends StatelessWidget {
  final List<FestivalPreview> festivals;
  final PhotoDestination? value;
  final bool isLoading;
  final ValueChanged<PhotoDestination?> onChanged;
  final FormFieldValidator<PhotoDestination>? validator;

  /// 아무것도 고르지 않았을 때 보여줄 문구. 없으면 선택 안내를 보여준다.
  final String? unselectedLabel;

  const FestivalDestinationDropdown({
    super.key,
    required this.festivals,
    required this.value,
    required this.isLoading,
    required this.onChanged,
    this.validator,
    this.unselectedLabel,
  });

  @override
  Widget build(BuildContext context) {
    final colors = context.appColors;
    return DropdownButtonFormField<PhotoDestination>(
      initialValue: value,
      decoration: InputDecoration(
        labelText: 'festival_label'.tr(),
        labelStyle: TextStyle(color: colors.textSecondary),
        border: OutlineInputBorder(borderRadius: BorderRadius.circular(AppDimens.cardRadiusTiny)),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(AppDimens.cardRadiusTiny),
          borderSide: BorderSide(color: colors.activate, width: 2),
        ),
      ),
      isExpanded: true,
      hint: Text(
        isLoading
            ? 'loading'.tr()
            : unselectedLabel ?? 'select_festival_hint'.tr(),
        overflow: TextOverflow.ellipsis,
      ),
      items: [
        ...festivals.map((f) => DropdownMenuItem(
              value: FestivalDestination(f),
              child: Text(f.displayTitle(context.isEnglish), overflow: TextOverflow.ellipsis),
            )),
        ...PhotoDestination.categories.map((c) => DropdownMenuItem(
              value: c,
              child: Text(c.labelKey.tr()),
            )),
      ],
      onChanged: onChanged,
      validator: validator,
    );
  }
}
