import 'package:feple/common/common.dart';
import 'package:feple/common/constant/app_dimensions.dart';
import 'package:feple/screen/main/tab/search/artist_page/artist_follow_notifier.dart';
import 'package:feple/common/util/app_route.dart';
import 'package:feple/common/util/login_gate.dart';
import 'package:feple/common/util/navigation_guard.dart';
import 'package:feple/provider/user_provider.dart';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'image_collection/s_image_collection.dart';

class ArtistFollowHeader extends StatefulWidget {
  const ArtistFollowHeader({
    super.key,
    required this.artistName,
    required this.artistId,
    required this.followNotifier,
    this.onGalleryClosed,
  });

  final String artistName;
  final int artistId;
  final ArtistFollowNotifier followNotifier;

  /// 갤러리에서 사진을 올리거나 지웠을 수 있으므로 돌아왔을 때 알린다.
  final VoidCallback? onGalleryClosed;

  @override
  State<ArtistFollowHeader> createState() => _ArtistFollowHeaderState();
}

class _ArtistFollowHeaderState extends State<ArtistFollowHeader>
    with SingleTickerProviderStateMixin, NavigationGuard {
  late AnimationController _heartController;

  @override
  void initState() {
    super.initState();
    _heartController = AnimationController(
      vsync: this,
      duration: AppDimens.animNormal,
      lowerBound: 1.0,
      upperBound: 1.3,
    );
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    widget.followNotifier.updateUser(context.watch<UserProvider>().currentUserId);
  }

  @override
  void dispose() {
    _heartController.dispose();
    super.dispose();
  }

  Future<void> _toggleFollow() async {
    // 로그인을 거치는 사이 실제 값이 도착할 수 있어 누른 순간의 의도를 먼저 잡아둔다
    final wanted = !widget.followNotifier.isFollowed;
    if (!await ensureLoggedIn(context)) return;
    if (!mounted) return;
    // 방금 로그인했으면 다음 프레임의 didChangeDependencies를 기다리지 않고 바로 알린다
    widget.followNotifier.updateUser(context.read<UserProvider>().currentUserId);
    try {
      await widget.followNotifier.setFollowed(wanted);
      if (!mounted) return;
      // 성공 + 팔로우된 결과일 때만 축하 애니메이션 재생 — 실패 시 재생하면
      // 곧바로 뜨는 에러 스낵바와 모순되고, 언팔로우는 축하할 동작이 아님
      if (widget.followNotifier.isFollowed) {
        unawaited(_heartController.forward().whenComplete(() {
          if (mounted) _heartController.reverse();
        }));
      }
      context.showSuccessSnackbar(widget.followNotifier.followStatusKey.tr());
    } catch (_) {
      if (!mounted) return;
      context.showErrorSnackbar('follow_failed'.tr());
    }
  }

  Future<void> _openGallery() async {
    await Navigator.of(context, rootNavigator: true).push(
      SlideRoute(
        builder: (_) => ImageCollectionScreen(
          artistName: widget.artistName,
          artistId: widget.artistId,
        ),
      ),
    );
    if (mounted) widget.onGalleryClosed?.call();
  }

  Widget _buildNameRow() {
    return Text(
      widget.artistName,
      style: const TextStyle(
        fontSize: AppDimens.fontSizeHero,
        fontWeight: FontWeight.w800,
        color: Colors.white,
        letterSpacing: -0.5,
        shadows: [Shadow(offset: Offset(0, 1), blurRadius: 6, color: Colors.black26)],
      ),
      maxLines: 2,
      overflow: TextOverflow.ellipsis,
    );
  }

  Widget _buildInteractionRow(AbstractThemeColors colors, String lang) {
    return Row(
      children: [
        _buildFollowButton(
          isFollowed: widget.followNotifier.isFollowed,
          isLoading: widget.followNotifier.isLoading,
          colors: colors,
        ),
        const SizedBox(width: AppDimens.space12),
        ScaleTransition(
          scale: _heartController,
          child: Icon(Icons.favorite_rounded, color: colors.likeActiveColor, size: 18),
        ),
        const SizedBox(width: AppDimens.space4),
        AnimatedSwitcher(
          duration: AppDimens.animNormal,
          transitionBuilder: (child, animation) => SlideTransition(
            position: Tween<Offset>(
              begin: const Offset(0, 0.5),
              end: Offset.zero,
            ).animate(CurvedAnimation(parent: animation, curve: Curves.easeOutCubic)),
            child: FadeTransition(opacity: animation, child: child),
          ),
          child: Text(
            widget.followNotifier.followCount.toDisplayCount(lang),
            key: ValueKey(widget.followNotifier.followCount),
            style: const TextStyle(fontSize: AppDimens.fontSizeMd, fontWeight: FontWeight.w600, color: Colors.white70),
          ),
        ),
        const Spacer(),
        _buildActionIcon(
          icon: Icons.photo_library_rounded,
          label: 'action_gallery'.tr(),
          onTap: () => guardedNavigate(_openGallery),
        ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.appColors;
    final lang = context.locale.languageCode;
    return ListenableBuilder(
      listenable: widget.followNotifier,
      builder: (context, _) => Positioned(
        left: 0,
        right: 0,
        bottom: 0,
        child: Container(
          padding: const EdgeInsets.fromLTRB(20, 16, 20, 14),
          decoration: BoxDecoration(
            gradient: LinearGradient(
              begin: Alignment.bottomCenter,
              end: Alignment.topCenter,
              colors: [
                Colors.black.withValues(alpha: 0.65),
                Colors.black.withValues(alpha: 0.0),
              ],
            ),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              _buildNameRow(),
              const SizedBox(height: AppDimens.space10),
              _buildInteractionRow(colors, lang),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildFollowButton({
    required bool isFollowed,
    required bool isLoading,
    required AbstractThemeColors colors,
  }) {
    return GestureDetector(
      onTap: isLoading ? null : _toggleFollow,
      child: AnimatedContainer(
        duration: AppDimens.animNormal,
        curve: Curves.easeInOut,
        padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 8),
        decoration: BoxDecoration(
          gradient: isFollowed
              ? null
              : LinearGradient(
                  colors: [colors.activate, colors.activate.withValues(alpha: 0.75)],
                ),
          color: isFollowed ? Colors.white.withValues(alpha: 0.2) : null,
          borderRadius: BorderRadius.circular(AppDimens.cardRadius),
          border: isFollowed
              ? Border.all(color: Colors.white.withValues(alpha: 0.4), width: 1)
              : null,
        ),
        child: _buildFollowButtonContent(isFollowed: isFollowed, isLoading: isLoading),
      ),
    );
  }

  Widget _buildFollowButtonContent({required bool isFollowed, required bool isLoading}) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        isLoading
            ? const SizedBox(
                width: 16,
                height: 16,
                child: CircularProgressIndicator(
                  strokeWidth: 2,
                  valueColor: AlwaysStoppedAnimation(Colors.white),
                ),
              )
            : Icon(
                isFollowed ? Icons.check_rounded : Icons.favorite_rounded,
                color: Colors.white,
                size: 16,
              ),
        const SizedBox(width: AppDimens.space6),
        Visibility(
          visible: !isLoading,
          maintainSize: true,
          maintainAnimation: true,
          maintainState: true,
          child: Text(
            isFollowed ? 'following'.tr() : 'follow'.tr(),
            style: const TextStyle(
              color: Colors.white,
              fontWeight: FontWeight.w700,
              fontSize: AppDimens.fontSizeSm,
              letterSpacing: 0.3,
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildActionIcon({
    required IconData icon,
    required String label,
    required VoidCallback onTap,
  }) {
    return Tooltip(
      message: label,
      child: Semantics(
        label: label,
        button: true,
        child: SizedBox(
          width: 48,
          height: 48,
          child: GestureDetector(
            onTap: onTap,
            behavior: HitTestBehavior.opaque,
            child: Center(
              child: Container(
                width: 40,
                height: 40,
                decoration: BoxDecoration(
                  color: Colors.white.withValues(alpha: 0.15),
                  shape: BoxShape.circle,
                  border: Border.all(
                    color: Colors.white.withValues(alpha: 0.25),
                    width: 1,
                  ),
                ),
                child: Icon(icon, color: Colors.white, size: 20),
              ),
            ),
          ),
        ),
      ),
    );
  }

}
