import 'package:cached_network_image/cached_network_image.dart';
import 'package:feple/common/common.dart';
import 'package:feple/common/util/bottom_sheet_helper.dart';
import 'package:feple/common/util/forced_refresh.dart';
import 'package:feple/common/widget/w_empty_state.dart';
import 'package:feple/common/widget/w_error_state.dart';
import 'package:feple/common/widget/w_report_sheet.dart';
import 'package:feple/injection.dart';
import 'package:feple/provider/user_provider.dart';
import 'package:feple/service/report_service.dart';
import 'package:feple/common/constant/app_dimensions.dart';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:feple/model/artist_photo.dart';
import 'package:feple/common/util/confirm_dialog.dart';
import 'package:feple/common/util/login_gate.dart';
import 'package:feple/common/util/popup_menu_item_builder.dart';
import 'package:feple/common/util/refresh_coordinator.dart';
import 'package:feple/common/widget/w_skeleton_box.dart';
import 'package:feple/common/widget/w_surface_card.dart';
import 'artist_photo_notifier.dart';
import 'w_edit_photo_sheet.dart';
import 'w_photo_fullscreen_viewer.dart';

class ImageCollectionWidget extends StatefulWidget {
  const ImageCollectionWidget({
    super.key,
    required this.artistId,
    required this.artistName,
  });

  final int artistId;
  final String artistName;

  @override
  State<ImageCollectionWidget> createState() => ImageCollectionWidgetState();
}

class ImageCollectionWidgetState extends State<ImageCollectionWidget>
    with RefreshableSection<ImageCollectionWidget> {
  late final ArtistPhotoNotifier _notifier;
  final _reportService = sl<ReportService>();
  bool _isSheetOpen = false;

  @override
  void initState() {
    super.initState();
    _notifier = ArtistPhotoNotifier(artistId: widget.artistId);
    _notifier.addListener(_onNotifierChange);
    _notifier.loadPhotos();
  }

  void _onNotifierChange() {
    final key = _notifier.errorKey;
    if (key != null && mounted) {
      context.showErrorSnackbar(key.tr());
      _notifier.clearError();
    }
  }

  @override
  void dispose() {
    _notifier.removeListener(_onNotifierChange);
    _notifier.dispose();
    super.dispose();
  }

  Future<void> refresh() => _notifier.loadPhotos();

  @override
  Future<void> refreshSection() => refresh();

  Future<void> _confirmAndDelete(int photoId) async {
    final confirmed = await showConfirmDialog(
      context,
      title: 'photo_delete_title'.tr(),
      content: 'photo_delete_confirm'.tr(),
      confirmLabel: 'msg_delete'.tr(),
    );
    if (confirmed) unawaited(_notifier.deletePhoto(photoId));
  }

  void _showEditBottomSheet(ArtistPhoto photo) {
    if (_isSheetOpen) return;
    _isSheetOpen = true;
    // 다른 사진의 수정 시트가 새로 열릴 수 있어 이 시트의 상태를 따로 둔다
    var isThisSheetOpen = true;
    showAppBottomSheet(
      context,
      useRootNavigator: true,
      builder: (_) => EditPhotoSheet(
        artistId: widget.artistId,
        photo: photo,
        onSave: (newTitle, newDesc) async {
          final errorKey =
              await _notifier.updatePhoto(photo.photoId, newTitle, newDesc);
          // 저장 중에 시트를 끌어내려 닫았으면 시트가 실패를 안내할 수 없다
          if (errorKey != null && mounted && !isThisSheetOpen) {
            context.showErrorSnackbar(errorKey.tr());
          }
          return errorKey;
        },
      ),
    ).whenComplete(() {
      isThisSheetOpen = false;
      if (mounted) _isSheetOpen = false;
    });
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.appColors;
    final currentUserId = Provider.of<UserProvider>(
      context,
      listen: false,
    ).currentUserId;

    return ListenableBuilder(
      listenable: _notifier,
      builder: (context, _) => _buildContent(colors, currentUserId),
    );
  }

  Widget _buildContent(AbstractThemeColors colors, int? currentUserId) {
    if (_notifier.isLoading) {
      return SliverToBoxAdapter(
        child: Center(
          child: Padding(
            padding: const EdgeInsets.only(top: 80),
            child: CircularProgressIndicator(color: colors.loadingIndicator),
          ),
        ),
      );
    }

    final loadError = _notifier.loadError;
    if (loadError != null) {
      return SliverToBoxAdapter(
        child: ErrorState.network(
          loadError,
          onRetry: () => withForcedRefresh(_notifier.loadPhotos),
        ),
      );
    }

    if (_notifier.photos.isEmpty) {
      return _buildEmptyState();
    }

    return SliverList.builder(
      itemCount: _notifier.photos.length,
      itemBuilder: (context, index) {
        final photo = _notifier.photos[index];
        final isUploader =
            currentUserId != null && photo.uploaderUserId == currentUserId;
        return Padding(
          padding: EdgeInsets.only(
            bottom: index == _notifier.photos.length - 1 ? 0 : 12.0,
          ),
          child: _buildPhotoCard(photo, isUploader, colors),
        );
      },
    );
  }

  Widget _buildEmptyState() {
    return SliverToBoxAdapter(
      child: EmptyState(
        icon: Icons.photo_library_outlined,
        title: 'photo_no_photos'.tr(),
      ),
    );
  }

  Widget _buildPhotoCard(
    ArtistPhoto photo,
    bool isUploader,
    AbstractThemeColors colors,
  ) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final imageSize = (constraints.maxWidth * 0.44).clamp(0.0, 195.0);
        return Container(
          decoration: BoxDecoration(
            color: colors.surface,
            borderRadius: BorderRadius.circular(AppDimens.cardRadiusSmall),
            boxShadow: CardShadows.subtle(colors),
          ),
          child: Row(
            children: [
              _buildPhotoImageArea(photo, colors, imageSize),
              Expanded(
                child: _buildPhotoInfoArea(
                  photo,
                  isUploader,
                  colors,
                  imageSize,
                ),
              ),
            ],
          ),
        );
      },
    );
  }

  Widget _buildPhotoImageArea(
    ArtistPhoto photo,
    AbstractThemeColors colors,
    double imageSize,
  ) {
    return Stack(
      children: [
        _buildPhoto(photo, colors, imageSize),
        _buildLikeOverlay(photo, colors),
      ],
    );
  }

  void _openFullscreen(ArtistPhoto photo) {
    // 전체화면 뷰어는 화면 전환이 아니라 모달에 가까워 SlideRoute(수평 슬라이드)
    // 대신 fullscreenDialog(아래에서 위로)를 쓴다 — 의도된 예외.
    Navigator.push(
      context,
      MaterialPageRoute(
        builder: (_) =>
            PhotoFullscreenViewer(photoId: photo.photoId, notifier: _notifier),
        fullscreenDialog: true,
      ),
    );
  }

  Future<void> _likePhoto(int photoId) async {
    if (!await ensureLoggedIn(context)) return;
    if (!mounted) return;
    unawaited(_notifier.toggleLike(photoId));
  }

  Widget _buildPhoto(
    ArtistPhoto photo,
    AbstractThemeColors colors,
    double imageSize,
  ) {
    return GestureDetector(
      onTap: () => _openFullscreen(photo),
      onDoubleTap: () => _likePhoto(photo.photoId),
      child: ClipRRect(
        borderRadius: const BorderRadius.only(
          topLeft: Radius.circular(16),
          bottomLeft: Radius.circular(16),
        ),
        child: CachedNetworkImage(
          imageUrl: photo.url,
          cacheKey: 'artist-photo-${photo.photoId}',
          width: imageSize,
          height: imageSize,
          memCacheWidth: (imageSize * 2).round(),
          fit: BoxFit.cover,
          fadeInDuration: AppDimens.animXFast,
          fadeOutDuration: AppDimens.animTapFeedback,
          // CircularProgressIndicator는 매 프레임 repaint — 리스트에서 스피너가
          // 여러 개 동시에 애니메이션되면 GPU 부담 증가 → SkeletonBox로 교체
          placeholder: (context, url) =>
              SkeletonBox(width: imageSize, height: imageSize),
          errorWidget: (context, url, error) => Container(
            width: imageSize,
            height: imageSize,
            color: colors.listDivider,
            child: Icon(
              Icons.broken_image_rounded,
              color: colors.textSecondary,
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildLikeOverlay(ArtistPhoto photo, AbstractThemeColors colors) {
    return Positioned(
      left: 6,
      bottom: 6,
      child: GestureDetector(
        onTap: () => _likePhoto(photo.photoId),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 12),
          decoration: BoxDecoration(
            color: Colors.black.withValues(alpha: 0.45),
            borderRadius: BorderRadius.circular(AppDimens.cardRadiusSmall),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(
                photo.isLiked
                    ? Icons.favorite_rounded
                    : Icons.favorite_border_rounded,
                color: photo.isLiked ? colors.likeActiveColor : Colors.white,
                size: 18,
              ),
              const SizedBox(width: AppDimens.space4),
              Text(
                '${photo.likeCount}',
                style: const TextStyle(
                  fontSize: AppDimens.fontSizeSm,
                  fontWeight: FontWeight.w600,
                  color: Colors.white,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildPhotoInfoArea(
    ArtistPhoto photo,
    bool isUploader,
    AbstractThemeColors colors,
    double imageSize,
  ) {
    return SizedBox(
      height: imageSize,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(14, 12, 4, 12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            _buildPhotoHeader(photo, isUploader, colors),
            _buildPhotoMeta(photo, colors),
          ],
        ),
      ),
    );
  }

  Widget _buildPhotoHeader(
    ArtistPhoto photo,
    bool isUploader,
    AbstractThemeColors colors,
  ) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Expanded(
          child: Text(
            photo.title,
            style: TextStyle(
              fontWeight: FontWeight.w700,
              fontSize: AppDimens.fontSizeXl,
              color: colors.textTitle,
            ),
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
          ),
        ),
        _buildPhotoMenu(photo, isUploader, colors),
      ],
    );
  }

  Widget _buildPhotoMeta(ArtistPhoto photo, AbstractThemeColors colors) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        Row(
          children: [
            if (photo.isAnonymous)
              _buildBadge(
                Icons.visibility_off_rounded,
                'post_anonymous'.tr(),
                colors,
              ),
            if (photo.isAnonymous && photo.description.isNotEmpty)
              const SizedBox(width: AppDimens.space6),
            if (photo.description.isNotEmpty)
              Flexible(child: _buildDescriptionBadge(photo, colors)),
          ],
        ),
        if (photo.uploaderNickname.isNotEmpty)
          Padding(
            padding: const EdgeInsets.only(top: 4),
            child: Row(
              children: [
                Icon(
                  Icons.person_rounded,
                  size: 12,
                  color: colors.textSecondary,
                ),
                const SizedBox(width: 3),
                Flexible(
                  child: Text(
                    photo.uploaderNickname,
                    style: TextStyle(
                      fontSize: AppDimens.fontSizeXxs,
                      color: colors.textSecondary,
                    ),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
              ],
            ),
          ),
      ],
    );
  }

  Widget _buildPhotoMenu(
    ArtistPhoto photo,
    bool isUploader,
    AbstractThemeColors colors,
  ) {
    return PopupMenuButton<String>(
      icon: Icon(
        Icons.more_vert_rounded,
        color: colors.textSecondary,
        size: 20,
      ),
      color: colors.surface,
      elevation: 3,
      shadowColor: colors.cardShadow.withValues(alpha: 0.18),
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.all(Radius.circular(AppDimens.shapeDialog)),
      ),
      position: PopupMenuPosition.under,
      onSelected: (value) async {
        if (value == 'edit') {
          _showEditBottomSheet(photo);
        } else if (value == 'delete') {
          unawaited(_confirmAndDelete(photo.photoId));
        } else if (value == 'report') {
          if (!await ensureLoggedIn(context)) return;
          if (!mounted) return;
          unawaited(showReportSheet(
            context,
            titleKey: 'report_photo',
            onSubmit: (reason, detail) => _reportService.submitPhotoReport(
              widget.artistId,
              photo.photoId,
              reason,
              detail: detail,
            ),
            duplicateErrorKey: 'report_photo_duplicate',
          ));
        }
      },
      itemBuilder: (_) => [
        if (isUploader) ...[
          buildPopupMenuItem(
            value: 'edit',
            icon: Icons.edit_rounded,
            label: 'photo_edit_action'.tr(),
            colors: colors,
          ),
          const PopupMenuDivider(height: 1),
          buildPopupMenuItem(
            value: 'delete',
            icon: Icons.delete_rounded,
            label: 'msg_delete'.tr(),
            colors: colors,
            danger: true,
          ),
        ] else
          buildPopupMenuItem(
            value: 'report',
            icon: Icons.flag_rounded,
            label: 'report_photo'.tr(),
            colors: colors,
            danger: true,
          ),
      ],
    );
  }

  Widget _buildBadge(IconData icon, String label, AbstractThemeColors colors) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 3),
      decoration: BoxDecoration(
        color: colors.textSecondary.withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(AppDimens.cardRadius),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 10, color: colors.textSecondary),
          const SizedBox(width: 3),
          Text(
            label,
            style: TextStyle(
              fontSize: AppDimens.fontSizeXxs,
              fontWeight: FontWeight.w600,
              color: colors.textSecondary,
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildDescriptionBadge(ArtistPhoto photo, AbstractThemeColors colors) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
      decoration: BoxDecoration(
        color: colors.activate.withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(AppDimens.cardRadius),
      ),
      child: Text(
        photo.description,
        style: TextStyle(
          fontSize: AppDimens.fontSizeXxs,
          fontWeight: FontWeight.w600,
          color: colors.activate,
        ),
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
      ),
    );
  }
}
