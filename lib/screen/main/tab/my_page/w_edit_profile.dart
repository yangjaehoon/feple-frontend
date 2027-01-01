import 'dart:io';

import 'package:cached_network_image/cached_network_image.dart';
import 'package:feple/common/common.dart';
import 'package:feple/common/constant/app_assets.dart';
import 'package:feple/common/constant/app_dimensions.dart';
import 'package:feple/common/exception/banned_word_exception.dart';
import 'package:feple/common/util/confirm_dialog.dart';
import 'package:feple/common/util/dio_error_helper.dart';
import 'package:feple/common/widget/w_keyboard_dismiss.dart';
import 'package:feple/common/widget/w_loading_button.dart';
import 'package:feple/common/widget/w_secondary_app_bar.dart';
import 'package:feple/common/widget/w_nickname_field.dart';
import 'package:feple/injection.dart';
import 'package:feple/model/nickname_check_result.dart';
import 'package:feple/model/user_model.dart';
import 'package:feple/screen/main/tab/my_page/w_profile_avatar_ring.dart';
import 'package:feple/provider/user_provider.dart';
import 'package:feple/service/user_service.dart';
import 'package:feple/common/util/responsive_size.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:image_picker/image_picker.dart';
import 'package:provider/provider.dart';

class EditProfileWidget extends StatefulWidget {
  const EditProfileWidget({super.key});

  @override
  State<EditProfileWidget> createState() => _EditProfileWidgetState();
}

class _EditProfileWidgetState extends State<EditProfileWidget> {
  static const _nicknameChangeLockDays = 90;

  XFile? _pickedImage;
  bool _isSaving = false;
  String _originalNickname = '';
  String _originalBio = '';
  bool _isNicknameLocked = false;
  int _nicknameDaysRemaining = 0;

  final _nicknameKey = GlobalKey<NicknameFieldState>();
  final _bioController = TextEditingController();
  final _lockedNicknameController = TextEditingController();
  String? _bioError;

  bool get _isDirty {
    final currentNickname = _isNicknameLocked
        ? _originalNickname
        : (_nicknameKey.currentState?.currentNickname ?? _originalNickname);
    return _pickedImage != null ||
        currentNickname != _originalNickname ||
        _bioController.text.trim() != _originalBio;
  }

  @override
  void initState() {
    super.initState();
    final user = context.read<UserProvider>().user;
    if (user != null) {
      _originalNickname = user.nickname;
      _originalBio = user.bio ?? '';
      _bioController.text = _originalBio;
      _lockedNicknameController.text = _originalNickname;
      _initNicknameLock(user.nicknameChangedAt);
    }
  }

  void _initNicknameLock(DateTime? changedAt) {
    if (changedAt == null) return;
    final nextChange = changedAt.add(const Duration(days: _nicknameChangeLockDays));
    final now = DateTime.now();
    if (nextChange.isAfter(now)) {
      final diffHours = nextChange.difference(now).inHours;
      _isNicknameLocked = true;
      // +23은 시간을 일 단위로 올림 처리(단순 나눗셈이면 1시간 남아도 0일 표시)
      _nicknameDaysRemaining =
          ((diffHours + 23) ~/ 24).clamp(1, _nicknameChangeLockDays);
    }
  }

  @override
  void dispose() {
    _bioController.dispose();
    _lockedNicknameController.dispose();
    super.dispose();
  }

  Future<void> _pickImage() async {
    try {
      final picker = ImagePicker();
      final picked = await picker.pickImage(
        source: ImageSource.gallery,
        imageQuality: 90,
      );
      if (picked != null && mounted) setState(() => _pickedImage = picked);
    } on PlatformException catch (e) {
      debugPrint('image pick error: $e');
      if (mounted) context.showErrorSnackbar('photo_pick_failed'.tr());
    }
  }

  /// 저장할 수 없는 닉네임이면 입력칸에 이유를 표시하고 false를 돌려준다.
  bool _validateNickname(String nickname) {
    if (_isNicknameLocked) return true;
    final field = _nicknameKey.currentState;
    final errorKey = switch (nickname) {
      '' => 'enter_nickname',
      _ when !NicknameCheckResult.isValidLength(nickname) => 'nickname_length_error',
      _ when nickname == _originalNickname => null,
      // 닉네임이 변경된 경우 중복 확인 필수
      _ when field?.available == null || field?.lastCheckedNickname != nickname =>
        'nickname_check_req',
      _ when field?.available == false => 'nickname_invalid',
      _ => null,
    };
    if (errorKey != null) field?.showError(errorKey.tr());
    return errorKey == null;
  }

  Future<void> _save() async {
    final userProvider = context.read<UserProvider>();
    final user = userProvider.user;
    if (user == null) return;

    final newNickname = _isNicknameLocked
        ? user.nickname
        : (_nicknameKey.currentState?.currentNickname ?? '');
    if (!_validateNickname(newNickname)) return;

    FocusScope.of(context).unfocus();
    setState(() => _isSaving = true);
    try {
      await _submitChanges(userProvider, user, newNickname);
      if (!mounted) return;
      context.showSuccessSnackbar('profile_updated'.tr());
      Navigator.of(context).pop();
    } catch (e) {
      debugPrint('profile save error: $e');
      await _resyncAfterPartialSave(userProvider, user.id);
      if (mounted) _showSaveError(e);
    } finally {
      if (mounted) setState(() => _isSaving = false);
    }
  }

  /// 바뀐 항목을 하나씩 저장한다. 서버는 항목마다 유저 정보 전체를 읽고 다시 쓰므로
  /// 동시에 보내면 나중에 끝난 저장이 다른 항목을 옛 값으로 되돌린다.
  /// 거절될 수 있는 소개·닉네임을 먼저, 오래 걸리는 사진을 마지막에 보낸다.
  Future<void> _submitChanges(
    UserProvider userProvider,
    AppUser user,
    String newNickname,
  ) async {
    final userService = sl<UserService>();
    final pickedImage = _pickedImage;
    final newBio = _bioController.text.trim();

    if (newBio != (user.bio ?? '')) {
      await userService.updateBio(user.id, newBio);
      await userProvider.applyProfileEdit(user.id, bio: newBio);
    }
    if (newNickname != user.nickname) {
      await userService.updateNickname(user.id, newNickname);
      await userProvider.applyProfileEdit(user.id, nickname: newNickname);
    }
    if (pickedImage != null) {
      await userService.updateProfileImage(user.id, pickedImage);
      await userProvider.applyProfileEdit(user.id);
    }
    await _refetchProfile(userProvider, user.id);
  }

  /// 저장은 이미 끝났으므로 재조회 실패를 저장 실패로 알리지 않는다.
  Future<void> _refetchProfile(UserProvider userProvider, int userId) async {
    try {
      await userProvider.fetchUser(userId);
    } catch (e) {
      debugPrint('profile refetch error: $e');
    }
  }

  void _showSaveError(Object error) {
    final nicknameField = _nicknameKey.currentState;
    if (error is BannedWordException) {
      setState(() => _bioError = 'bio_banned_word'.tr());
    } else if (isDioConflict(error) && nicknameField != null) {
      nicknameField.showError('nickname_already_in_use'.tr());
    } else {
      context.showErrorSnackbar(networkAwareErrorKey(error, 'save_failed').tr());
    }
  }

  /// 일부 항목만 저장된 채 실패할 수 있다. 응답을 못 받았을 뿐 서버에는 저장된 경우도
  /// 있어 서버 상태를 다시 읽고, 화면의 "원본" 기준값까지 맞춘다 — 그래야 이미 저장된
  /// 닉네임이 미저장인 것처럼 보이거나(뒤로가기 시 변경사항 삭제 확인창) 서버에서 시작된
  /// 닉네임 변경 잠금이 화면에 반영되지 않는 문제를 막을 수 있다.
  Future<void> _resyncAfterPartialSave(
    UserProvider userProvider,
    int userId,
  ) async {
    await _refetchProfile(userProvider, userId);
    final current = userProvider.user;
    if (current == null || !mounted) return;
    setState(() {
      _originalNickname = current.nickname;
      _originalBio = current.bio ?? '';
      _lockedNicknameController.text = current.nickname;
      _isNicknameLocked = false;
      _nicknameDaysRemaining = 0;
      _initNicknameLock(current.nicknameChangedAt);
    });
  }

  Future<void> _onPopInvoked(bool didPop) async {
    if (didPop) return;
    if (_isSaving) return;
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
    // profileImageUrl·userId만 구독 — 다른 UserProvider 상태 변경 시 재빌드 안 함
    final (profileImageUrl, userId) = context.select<UserProvider, (String?, int?)>(
      (p) => (p.currentProfileImageUrl, p.currentUserId),
    );

    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) => _onPopInvoked(didPop),
      child: Scaffold(
        backgroundColor: colors.backgroundMain,
        body: KeyboardDismiss(
        child: Column(
        children: [
          SecondaryAppBar(
            title: 'edit_profile'.tr(),
            onBackPressed: () => _onPopInvoked(false),
          ),
          Expanded(
            child: SingleChildScrollView(
              padding: const EdgeInsets.symmetric(horizontal: 28, vertical: 32),
              child: Column(
                children: [
                  _buildProfileImage(colors, profileImageUrl),
                  const SizedBox(height: 36),
                  _buildNicknameSection(colors, userId),
                  const SizedBox(height: AppDimens.space24),
                  _buildBioSection(colors),
                  const SizedBox(height: AppDimens.space40),
                  LoadingButton(
                    label: 'save'.tr(),
                    onPressed: _save,
                    isLoading: _isSaving,
                    backgroundColor: colors.activate,
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
      ),
      ),
    );
  }

  Widget _buildProfileImage(AbstractThemeColors colors, String? profileImageUrl) {
    return Column(
      children: [
        GestureDetector(
          onTap: _pickImage,
          child: Stack(
            children: [
              _buildAvatarRing(profileImageUrl, colors),
              Positioned(bottom: 4, right: 4, child: _buildCameraOverlay(colors)),
            ],
          ),
        ),
        const SizedBox(height: AppDimens.space8),
        Text('change_photo'.tr(), style: TextStyle(fontSize: AppDimens.fontSizeSm, color: colors.textSecondary)),
      ],
    );
  }

  Widget _buildAvatarRing(String? profileImageUrl, AbstractThemeColors colors) {
    final avatarSize = ResponsiveSize(context).w(110);
    // 서버가 내려주는 기본 로고 URL은 커스텀 사진이 아니므로 기본 아바타로 대체
    final imageUrl =
        isCustomAvatarUrl(profileImageUrl) ? profileImageUrl : null;
    return ProfileAvatarRing(
      size: avatarSize,
      child: CircleAvatar(
        radius: (avatarSize - 12) / 2,
        backgroundColor: colors.backgroundMain,
        backgroundImage: _pickedImage != null
            ? FileImage(File(_pickedImage!.path)) as ImageProvider
            : imageUrl != null
                ? CachedNetworkImageProvider(imageUrl, maxWidth: 144) as ImageProvider
                : const AssetImage(AppAssets.defaultAvatar),
      ),
    );
  }

  Widget _buildCameraOverlay(AbstractThemeColors colors) {
    final size = ResponsiveSize(context).w(30);
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        color: colors.activate,
        shape: BoxShape.circle,
        border: Border.all(color: colors.surface, width: 2),
      ),
      child: Icon(Icons.camera_alt_rounded, color: Theme.of(context).colorScheme.onPrimary, size: size * 0.5),
    );
  }

  Widget _buildNicknameSection(AbstractThemeColors colors, int? userId) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          'nickname'.tr(),
          style: TextStyle(fontSize: AppDimens.fontSizeSm, fontWeight: FontWeight.w700, color: colors.textSecondary),
        ),
        const SizedBox(height: AppDimens.space8),
        if (_isNicknameLocked) ...[
          _buildLockedNicknameDisplay(colors),
        ] else ...[
          NicknameField(
            key: _nicknameKey,
            excludeUserId: userId,
            initialValue: _originalNickname,
          ),
          const SizedBox(height: AppDimens.space6),
          Row(
            children: [
              Icon(Icons.info_outline_rounded, size: 14, color: colors.textSecondary),
              const SizedBox(width: AppDimens.space4),
              Expanded(
                child: Text(
                  'nickname_cooldown_info'.tr(),
                  style: TextStyle(fontSize: AppDimens.fontSizeXs, color: colors.textSecondary),
                ),
              ),
            ],
          ),
        ],
      ],
    );
  }

  Widget _buildLockedNicknameDisplay(AbstractThemeColors colors) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        TextField(
          controller: _lockedNicknameController,
          enabled: false,
          style: TextStyle(fontSize: AppDimens.fontSizeLg, color: colors.text),
          decoration: InputDecoration(
            prefixIcon: Icon(Icons.lock_outline_rounded, color: colors.textSecondary, size: 22),
            filled: true,
            fillColor: colors.backgroundMain,
            disabledBorder: OutlineInputBorder(
              borderRadius: BorderRadius.circular(AppDimens.cardRadiusTiny),
              borderSide: BorderSide(color: colors.listDivider),
            ),
          ),
        ),
        const SizedBox(height: AppDimens.space6),
        Row(
          children: [
            Icon(Icons.info_outline_rounded, size: 14, color: colors.textSecondary),
            const SizedBox(width: AppDimens.space4),
            Text(
              'nickname_next_change'.tr(args: [_nicknameDaysRemaining.toString()]),
              style: TextStyle(fontSize: AppDimens.fontSizeXs, color: colors.textSecondary),
            ),
          ],
        ),
      ],
    );
  }

  Widget _buildBioSection(AbstractThemeColors colors) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          'bio'.tr(),
          style: TextStyle(fontSize: AppDimens.fontSizeSm, fontWeight: FontWeight.w700, color: colors.textSecondary),
        ),
        const SizedBox(height: AppDimens.space8),
        TextField(
          controller: _bioController,
          maxLength: 150,
          maxLines: 3,
          textInputAction: TextInputAction.done,
          onChanged: (_) {
            if (_bioError != null) setState(() => _bioError = null);
          },
          decoration: InputDecoration(
            hintText: 'bio_hint'.tr(),
            hintStyle: TextStyle(color: colors.textSecondary, fontSize: AppDimens.fontSizeSm),
            counterStyle: TextStyle(color: colors.textSecondary, fontSize: AppDimens.fontSizeXxs),
            errorText: _bioError,
            border: OutlineInputBorder(borderSide: BorderSide(color: colors.listDivider)),
            enabledBorder: OutlineInputBorder(borderSide: BorderSide(color: colors.listDivider)),
            focusedBorder: OutlineInputBorder(
              borderSide: BorderSide(color: colors.activate, width: 1.5),
            ),
            errorBorder: OutlineInputBorder(
              borderSide: BorderSide(color: colors.error, width: 1.5),
            ),
            focusedErrorBorder: OutlineInputBorder(
              borderSide: BorderSide(color: colors.error, width: 2),
            ),
          ),
          style: TextStyle(color: colors.textTitle, fontSize: AppDimens.fontSizeMd),
        ),
      ],
    );
  }
}
