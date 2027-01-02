import 'package:feple/common/common.dart';
import 'package:feple/common/constant/app_dimensions.dart';
import 'package:feple/common/util/confirm_dialog.dart';
import 'package:feple/common/util/dio_error_helper.dart';
import 'package:feple/common/util/forced_refresh.dart';
import 'package:feple/common/widget/w_keyboard_dismiss.dart';
import 'package:feple/model/festival_preview.dart';
import 'package:feple/model/photo_destination.dart';
import 'package:feple/model/photo_upload_draft.dart';
import 'package:feple/service/artist_schedule_service.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:image_picker/image_picker.dart';
import 'package:feple/injection.dart';
import 'package:feple/service/artist_photo_uploadable.dart';

import 'w_festival_destination_dropdown.dart';
import 'w_image_picker_box.dart';

class ImageUpload extends StatefulWidget {
  const ImageUpload(
      {super.key, required this.artistId, required this.artistName});

  final int artistId;
  final String artistName;

  @override
  State<ImageUpload> createState() => _ImageUploadState();
}

class _ImageUploadState extends State<ImageUpload> {
  final _formKey = GlobalKey<FormState>();
  final _photoService = sl<ArtistPhotoUploadable>();
  final _scheduleService = sl<ArtistScheduleService>();

  Uint8List? imageData;
  final TextEditingController _titleCtrl = TextEditingController();
  PhotoDestination? _selectedDestination;
  late Future<List<FestivalPreview>> _festivalsFuture;
  bool isUploading = false;
  bool _isAnonymous = false;
  String? _imageError;

  bool get _isDirty => imageData != null || _titleCtrl.text.isNotEmpty;

  @override
  void initState() {
    super.initState();
    _festivalsFuture = _fetchFestivals();
  }

  Future<List<FestivalPreview>> _fetchFestivals() =>
      _scheduleService.fetchFestivals(widget.artistId);

  void _retryFestivals() {
    setState(() {
      _festivalsFuture = withForcedRefresh(_fetchFestivals);
    });
  }

  Future<void> _pickImage() async {
    try {
      final picker = ImagePicker();
      final image = await picker.pickImage(source: ImageSource.gallery);
      if (image != null) {
        imageData = await image.readAsBytes();
        if (mounted) setState(() => _imageError = null);
      }
    } on PlatformException catch (e) {
      debugPrint('image pick error: $e');
      if (mounted) context.showErrorSnackbar('photo_pick_failed'.tr());
    }
  }

  Future<void> _submit() async {
    if (imageData == null) {
      setState(() => _imageError = 'photo_select_required'.tr());
      return;
    }
    setState(() => _imageError = null);
    if (!(_formKey.currentState?.validate() ?? false)) return;

    final destination = _selectedDestination;
    if (destination == null) return;
    setState(() => isUploading = true);
    try {
      await _photoService.uploadPhoto(PhotoUploadDraft(
        artistId: widget.artistId,
        imageData: imageData!,
        title: _titleCtrl.text.trim(),
        description: destination.description,
        isAnonymous: _isAnonymous,
      ));
      if (!mounted) return;
      Navigator.pop(context, true);
    } catch (e) {
      debugPrint('photo upload error: $e');
      if (!mounted) return;
      // 오프라인/타임아웃이면 '연결 확인' 안내, 그 외엔 일반 실패 문구.
      context.showErrorSnackbar(networkAwareErrorKey(e, 'photo_upload_failed').tr());
    } finally {
      if (mounted) setState(() => isUploading = false);
    }
  }

  @override
  void dispose() {
    _titleCtrl.dispose();
    super.dispose();
  }

  Future<void> _onPopInvoked(bool didPop) async {
    if (didPop) return;
    if (isUploading) return;
    if (!_isDirty) { Navigator.of(context).pop(); return; }
    final ctx = context;
    final confirmed = await showConfirmDialog(
      ctx,
      title: 'discard_changes'.tr(),
      content: 'discard_changes_msg'.tr(),
      confirmLabel: 'discard'.tr(),
    );
    if (confirmed && ctx.mounted) Navigator.of(ctx).pop();
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.appColors;
    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) => _onPopInvoked(didPop),
      child: Scaffold(
        backgroundColor: colors.backgroundMain,
        body: KeyboardDismiss(
          child: Column(
            children: [
              _buildCustomAppBar(colors),
              _buildScrollContent(colors),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildCustomAppBar(AbstractThemeColors colors) {
    return SafeArea(
      bottom: false,
      child: Container(
        height: AppDimens.appBarHeight,
        color: colors.appBarColor,
        child: Row(
          children: [
            IconButton(
              tooltip: 'back'.tr(),
              icon: Icon(Icons.arrow_back_ios_rounded, color: colors.appBarIconColor),
              onPressed: () => _onPopInvoked(false),
            ),
            Expanded(
              child: Text(
                'photo_upload_title'.tr(),
                style: TextStyle(
                  color: colors.appBarIconColor,
                  fontSize: AppDimens.fontSizeTitle,
                  fontWeight: FontWeight.w500,
                ),
                overflow: TextOverflow.ellipsis,
              ),
            ),
            IconButton(
              tooltip: 'submit'.tr(),
              onPressed: isUploading ? null : _submit,
              icon: isUploading
                  ? SizedBox(
                      width: 20,
                      height: 20,
                      child: CircularProgressIndicator(strokeWidth: 2, color: colors.appBarIconColor))
                  : Icon(Icons.send_rounded, color: colors.appBarIconColor),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildTitleField(AbstractThemeColors colors) {
    return TextFormField(
      controller: _titleCtrl,
      maxLength: PhotoUploadDraft.maxTitleLength,
      decoration: InputDecoration(
        counterText: '',
        border: OutlineInputBorder(borderRadius: BorderRadius.circular(AppDimens.cardRadiusTiny)),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(AppDimens.cardRadiusTiny),
          borderSide: BorderSide(color: colors.activate, width: 2),
        ),
        labelText: 'photo_artwork_label'.tr(),
        hintText: 'photo_artwork_hint'.tr(),
        labelStyle: TextStyle(color: colors.textSecondary),
      ),
      validator: (v) => (v == null || v.trim().isEmpty) ? 'required_field'.tr() : null,
    );
  }

  Widget _buildFestivalDropdown() {
    return FutureBuilder<List<FestivalPreview>>(
      future: _festivalsFuture,
      builder: (context, snapshot) {
        final isLoading = snapshot.connectionState != ConnectionState.done;
        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            FestivalDestinationDropdown(
              festivals: snapshot.data ?? [],
              value: _selectedDestination,
              isLoading: isLoading,
              onChanged: (d) => setState(() => _selectedDestination = d),
              validator: (_) => _selectedDestination == null
                  ? 'select_festival_required'.tr()
                  : null,
            ),
            // 알리지 않으면 이 아티스트의 페스티벌이 원래 없는 것처럼 보인다
            if (!isLoading && snapshot.hasError)
              _buildFestivalsError(snapshot.error!),
          ],
        );
      },
    );
  }

  Widget _buildFestivalsError(Object error) {
    final colors = context.appColors;
    return Row(
      children: [
        Expanded(
          child: Text(
            fetchFailureText(error),
            style: TextStyle(fontSize: AppDimens.fontSizeXs, color: colors.error),
          ),
        ),
        TextButton(
          onPressed: _retryFestivals,
          style: TextButton.styleFrom(foregroundColor: colors.activate),
          child: Text('retry'.tr()),
        ),
      ],
    );
  }

  Widget _buildAnonymousToggle(AbstractThemeColors colors) {
    return SwitchListTile(
      contentPadding: EdgeInsets.zero,
      value: _isAnonymous,
      onChanged: (v) => setState(() => _isAnonymous = v),
      activeThumbColor: colors.activate,
      title: Text(
        'post_anonymous'.tr(),
        style: TextStyle(fontSize: AppDimens.fontSizeMd, color: colors.textTitle),
      ),
    );
  }

  Widget _buildScrollContent(AbstractThemeColors colors) {
    return Expanded(
      child: SingleChildScrollView(
        child: Padding(
          padding: const EdgeInsets.all(18.0),
          child: Column(
            children: [
              _buildImagePicker(colors),
              _buildForm(colors),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildImagePicker(AbstractThemeColors colors) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        ImagePickerBox(
          imageData: imageData,
          onTap: _pickImage,
          label: 'artist_photo_add_label'.tr(),
        ),
        if (_imageError != null)
          Padding(
            padding: const EdgeInsets.only(top: 6, left: 4),
            child: Align(
              alignment: Alignment.centerLeft,
              child: Text(
                _imageError!,
                style: TextStyle(
                  fontSize: AppDimens.fontSizeXs,
                  color: colors.error,
                  fontWeight: FontWeight.w500,
                ),
              ),
            ),
          ),
      ],
    );
  }

  Widget _buildForm(AbstractThemeColors colors) {
    return Form(
      key: _formKey,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 16.0),
            child: Text(
              widget.artistName,
              style: TextStyle(
                fontSize: 22,
                fontWeight: FontWeight.w700,
                color: colors.textTitle,
              ),
            ),
          ),
          _buildTitleField(colors),
          const SizedBox(height: AppDimens.space12),
          _buildFestivalDropdown(),
          const SizedBox(height: AppDimens.space4),
          _buildAnonymousToggle(colors),
        ],
      ),
    );
  }
}
