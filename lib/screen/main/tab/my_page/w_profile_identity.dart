import 'package:feple/common/common.dart';
import 'package:feple/common/constant/app_dimensions.dart';
import 'package:feple/common/widget/w_level_badge.dart';
import 'package:feple/model/user_model.dart';
import 'package:flutter/material.dart';

/// 프로필 상단의 닉네임 + 레벨 배지 + 소개글. 내 프로필과 다른 사용자 프로필에서 공용으로 쓴다.
class ProfileIdentity extends StatelessWidget {
  final AppUser user;

  const ProfileIdentity({super.key, required this.user});

  @override
  Widget build(BuildContext context) {
    final colors = context.appColors;
    final bio = user.bio;
    return Column(
      children: [
        Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Flexible(child: _buildNickname(colors)),
            const SizedBox(width: AppDimens.space6),
            LevelBadge(authorLevel: user.level, fontSize: 22),
          ],
        ),
        if (bio != null && bio.isNotEmpty) ...[
          const SizedBox(height: AppDimens.space8),
          _buildBio(bio, colors),
        ],
      ],
    );
  }

  Widget _buildNickname(AbstractThemeColors colors) {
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

  Widget _buildBio(String bio, AbstractThemeColors colors) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16),
      child: Text(
        bio,
        style: TextStyle(
          fontSize: AppDimens.fontSizeSm,
          color: colors.textSecondary,
          height: 1.4,
        ),
        textAlign: TextAlign.center,
        maxLines: 3,
        overflow: TextOverflow.ellipsis,
      ),
    );
  }
}
