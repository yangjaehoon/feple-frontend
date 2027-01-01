import 'package:feple/common/common.dart';
import 'package:feple/common/constant/app_assets.dart';
import 'package:feple/common/util/dio_error_helper.dart';
import 'package:feple/common/util/navigation_guard.dart';
import 'package:feple/common/util/refresh_coordinator.dart';
import 'package:feple/common/util/responsive_size.dart';
import 'package:feple/common/widget/w_error_state.dart';
import 'package:feple/common/widget/w_level_badge.dart';
import 'package:feple/common/widget/w_skeleton_box.dart';
import 'package:feple/screen/main/tab/my_page/w_edit_profile.dart';
import 'package:feple/screen/main/tab/my_page/w_profile_avatar_ring.dart';
import 'package:feple/common/util/app_route.dart';
import 'package:feple/common/constant/app_dimensions.dart';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:cached_network_image/cached_network_image.dart';

import '../../../../provider/user_provider.dart';
import '../../../../model/user_model.dart';

class ProfileWidget extends StatefulWidget {
  final int userId;
  const ProfileWidget({required this.userId, super.key});

  @override
  State<ProfileWidget> createState() => ProfileWidgetState();
}

class ProfileWidgetState extends State<ProfileWidget>
    with NavigationGuard, RefreshableSection<ProfileWidget> {
  bool _fetched = false;
  bool _hasError = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (!_fetched) {
      _fetched = true;
      _fetchUser();
    }
  }

  Future<void> _fetchUser() async {
    setState(() => _hasError = false);
    try {
      await refreshSection();
    } catch (_) {
      // refreshSection이 기록하고 화면 상태에 반영했다
    }
  }

  /// 프로필이 이미 있으면 실패해도 화면을 에러로 덮지 않는다. 연결이 끊긴 동안에는
  /// 실패로 치지 않는다 — 다른 섹션은 캐시로 답하고, 끊김은 앱 전체 배너가 알린다.
  @override
  Future<void> refreshSection() async {
    final userProvider = context.read<UserProvider>();
    try {
      await userProvider.fetchUser(widget.userId);
    } catch (e) {
      debugPrint('profile fetch error: $e');
      if (mounted && userProvider.user == null) setState(() => _hasError = true);
      if (!isOffline(e)) rethrow;
    }
  }

  @override
  Widget build(BuildContext context) {
    final user = context.select<UserProvider, AppUser?>((p) => p.user);
    final colors = context.appColors;

    if (_hasError && user == null) {
      return ErrorState(message: 'load_error'.tr(), onRetry: _fetchUser);
    }

    if (user == null) {
      return _buildSkeleton();
    }

    return Container(
      padding: const EdgeInsets.symmetric(vertical: 24, horizontal: 20),
      child: Column(
        children: [
          _buildProfileImage(user, colors),
          const SizedBox(height: AppDimens.space16),
          Row(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.center,
            children: [
              Flexible(child: _buildNicknameText(user, colors)),
              const SizedBox(width: AppDimens.space6),
              LevelBadge(authorLevel: user.level, fontSize: 22),
            ],
          ),
          if (user.bio != null && user.bio!.isNotEmpty) ...[
            const SizedBox(height: AppDimens.space8),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16),
              child: Text(
                user.bio!,
                style: TextStyle(
                  fontSize: AppDimens.fontSizeSm,
                  color: colors.textSecondary,
                  height: 1.4,
                ),
                textAlign: TextAlign.center,
                maxLines: 3,
                overflow: TextOverflow.ellipsis,
              ),
            ),
          ],
          const SizedBox(height: AppDimens.space16),
          _buildActionButton(
            context,
            colors,
            label: 'edit_profile'.tr(),
            icon: Icons.edit_rounded,
            onPressed: () => guardedNavigate(() => Navigator.push(
                  context,
                  SlideRoute(builder: (_) => const EditProfileWidget()),
                )),
          ),
        ],
      ),
    );
  }

  Widget _buildSkeleton() {
    final avatarSize = ResponsiveSize(context).w(110);
    return Container(
      padding: const EdgeInsets.symmetric(vertical: 24, horizontal: 20),
      child: Column(
        children: [
          SkeletonBox(
            width: avatarSize,
            height: avatarSize,
            borderRadius: BorderRadius.circular(avatarSize / 2),
          ),
          const SizedBox(height: AppDimens.space16),
          SkeletonBox(
            width: 120,
            height: AppDimens.fontSizeDisplay + 4,
            borderRadius: BorderRadius.circular(AppDimens.radiusXs),
          ),
          const SizedBox(height: AppDimens.space16),
          SkeletonBox(
            width: 110,
            height: 38,
            borderRadius: BorderRadius.circular(AppDimens.cardRadiusSmall),
          ),
        ],
      ),
    );
  }

  Widget _buildProfileImage(AppUser user, AbstractThemeColors colors) {
    final avatarSize = ResponsiveSize(context).w(110);
    // 서버가 내려주는 기본 로고 URL은 커스텀 사진이 아니므로 기본 아바타로 대체
    final imageUrl =
        isCustomAvatarUrl(user.profileImageUrl) ? user.profileImageUrl : null;
    return ProfileAvatarRing(
      size: avatarSize,
      child: CircleAvatar(
        radius: (avatarSize - 12) / 2,
        backgroundImage: imageUrl != null
            ? CachedNetworkImageProvider(imageUrl, maxWidth: 144)
                as ImageProvider
            : const AssetImage(AppAssets.defaultAvatar),
        backgroundColor: colors.backgroundMain,
      ),
    );
  }

  Widget _buildNicknameText(AppUser user, AbstractThemeColors colors) {
    return Text(
      user.nickname,
      style: TextStyle(
        fontSize: AppDimens.fontSizeDisplay,
        fontWeight: FontWeight.w800,
        color: colors.textTitle,
        letterSpacing: -0.5,
      ),
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
    );
  }

  Widget _buildActionButton(
    BuildContext context,
    AbstractThemeColors colors, {
    required String label,
    required IconData icon,
    required VoidCallback onPressed,
  }) {
    return Container(
      decoration: BoxDecoration(
        color: colors.actionBtnPrimary,
        borderRadius: BorderRadius.circular(AppDimens.cardRadiusSmall),
        boxShadow: [
          BoxShadow(
            color: colors.cardShadow.withValues(alpha: 0.3),
            blurRadius: 12,
            offset: const Offset(0, 4),
          ),
        ],
      ),
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          onTap: onPressed,
          borderRadius: BorderRadius.circular(AppDimens.cardRadiusSmall),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(icon, size: 16, color: Theme.of(context).colorScheme.onPrimary),
                const SizedBox(width: AppDimens.space6),
                Text(
                  label,
                  style: TextStyle(
                    fontSize: AppDimens.fontSizeSm,
                    fontWeight: FontWeight.w700,
                    color: Theme.of(context).colorScheme.onPrimary,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
