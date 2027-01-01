import 'package:feple/common/common.dart';
import 'package:feple/common/language/language.dart';
import 'package:feple/common/theme/theme_util.dart';
import 'package:feple/common/theme/custom_theme.dart';
import 'package:feple/common/util/app_route.dart';
import 'package:feple/common/util/confirm_dialog.dart';
import 'package:feple/common/util/dio_error_helper.dart';
import 'package:feple/common/util/navigation_guard.dart';
import 'package:feple/common/util/quick_action_handler.dart';
import 'package:feple/common/widget/w_secondary_app_bar.dart';
import 'package:feple/common/widget/w_settings_item.dart';
import 'package:feple/network/api_cache_store.dart';
import 'package:feple/provider/user_provider.dart';
import 'package:feple/screen/main/tab/my_page/w_edit_profile.dart';
import 'package:feple/screen/notice/s_notice_list.dart';
import 'package:feple/screen/opensource/s_opensource.dart';
import 'package:feple/screen/settings/s_notification_settings.dart';
import 'package:feple/screen/settings/s_blocked_users.dart';
import 'package:feple/screen/settings/w_withdrawal_reason_sheet.dart';
import 'package:feple/common/data/preference/prefs.dart';
import 'package:feple/screen/onboarding/s_onboarding.dart';
import 'package:flutter/foundation.dart';
import 'package:feple/common/constant/app_dimensions.dart';
import 'package:flutter/material.dart';
import 'package:feple/injection.dart';
import 'package:feple/service/fcm_service.dart';
import 'package:feple/service/festival_cache_service.dart';
import 'package:flutter_cache_manager/flutter_cache_manager.dart';
import 'package:provider/provider.dart';

class SettingsScreen extends StatefulWidget {
  const SettingsScreen({super.key});

  @override
  State<SettingsScreen> createState() => _SettingsScreenState();
}

class _SettingsScreenState extends State<SettingsScreen> with NavigationGuard {
  bool _clearingCache = false;
  bool _loggingOut = false;
  bool _deletingAccount = false;

  /// 세션을 끝내는 중에는 화면을 잠근다 — 수 초 걸리는 동안 다시 누르거나 계정이
  /// 필요한 다른 화면으로 들어가지 않게 한다.
  bool get _isEndingSession => _loggingOut || _deletingAccount;
  bool _showCurrentTimeLine = true;

  @override
  void initState() {
    super.initState();
    _showCurrentTimeLine = Prefs.showCurrentTimeLine.get();
  }

  Future<void> _toggleShowCurrentTimeLine(bool value) async {
    setState(() => _showCurrentTimeLine = value);
    try {
      await Prefs.showCurrentTimeLine.set(value);
    } catch (e) {
      // 화면만 새 값으로 두면 저장된 값을 읽는 타임테이블과 어긋난 채 세션이
      // 유지되고, 재실행 시 설명 없이 되돌아간다 — 스위치도 함께 복원한다
      debugPrint('[Settings] 현재 시각선 설정 저장 실패: $e');
      if (!mounted) return;
      setState(() => _showCurrentTimeLine = !value);
      context.showErrorSnackbar('save_failed'.tr());
    }
  }

  Future<void> _logout() async {
    final confirmed = await showConfirmDialog(
      context,
      title: 'logout'.tr(),
      content: 'logout_confirm'.tr(),
      confirmLabel: 'logout'.tr(),
    );
    if (!confirmed || !mounted) return;
    // rootNavigator를 await 전에 캡처 — logout 후 위젯이 unmount되어 context 사용 불가
    final rootNav = Navigator.of(context, rootNavigator: true);
    final userProvider = context.read<UserProvider>();
    // logout()은 각 정리 단계를 내부에서 개별적으로 try/catch하므로 예외를 던지지 않는다.
    setState(() => _loggingOut = true);
    await userProvider.logout();
    if (mounted) setState(() => _loggingOut = false);
    // logout() → MainScreen이 각 탭의 중첩 Navigator 스택을 비워 게스트 화면
    // (홈은 RequireLoginGate 유도 화면, 커뮤니티는 읽기 전용 게시판, 마이페이지는
    // 게스트 뷰)을 노출한다. 여기서는 rootNavigator에 남은 extra 라우트
    // (rootNavigator:true로 push된 것들)만 정리한다.
    rootNav.popUntil((route) => route.isFirst);
  }

  Future<void> _deleteAccount() async {
    // 탈퇴 사유를 먼저 받고(선택 안 하면 취소), 그 다음 파괴적 확인 다이얼로그로
    // 한 번 더 확인 — 되돌릴 수 없는 작업이라 2단계로 나눔.
    final reasonResult = await showWithdrawalReasonSheet(context);
    if (reasonResult == null || !mounted) return;
    final (reason, detail) = reasonResult;

    final confirmed = await showConfirmDialog(
      context,
      title: 'delete_account'.tr(),
      content: 'delete_account_confirm'.tr(),
      confirmLabel: 'delete_account'.tr(),
    );
    if (!confirmed || !mounted) return;
    final rootNav = Navigator.of(context, rootNavigator: true);
    final userProvider = context.read<UserProvider>();
    setState(() => _deletingAccount = true);
    try {
      await userProvider.deleteAccount(reason, detail: detail);
    } catch (e) {
      debugPrint('[Settings] 회원탈퇴 실패: $e');
      if (mounted) {
        context.showErrorSnackbar(
            networkAwareErrorKey(e, 'delete_account_error').tr());
      }
      return;
    } finally {
      if (mounted) setState(() => _deletingAccount = false);
    }
    rootNav.popUntil((route) => route.isFirst);
  }

  Future<void> _resetOnboarding() async {
    final userId = context.read<UserProvider>().currentUserId;
    if (userId == null) return;
    await Prefs.onboardingCompletedFor(userId).set(false);
    if (!mounted) return;
    final rootNav = Navigator.of(context, rootNavigator: true);
    unawaited(rootNav.push(
      SlideRoute(
        builder: (_) => OnboardingScreen(
          userId: userId,
          onComplete: () => rootNav.popUntil((route) => route.isFirst),
        ),
      ),
    ));
  }

  Future<void> _clearCache() async {
    setState(() => _clearingCache = true);
    try {
      await Future.wait([
        DefaultCacheManager().emptyCache(),
        sl<FestivalCacheService>().clearAll(),
        ApiCacheStore.clearAll(),
      ]);
      if (!mounted) return;
      context.showSuccessSnackbar('clear_cache_done'.tr());
    } catch (e) {
      debugPrint('clear cache error: $e');
      if (mounted) context.showErrorSnackbar('clear_cache_failed'.tr());
    } finally {
      if (mounted) setState(() => _clearingCache = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    context.locale; // Subscribe to locale changes so labels re-translate immediately
    final colors = context.appColors;
    final isDark = context.themeType == CustomTheme.dark;
    return PopScope(
      canPop: !_isEndingSession,
      child: Scaffold(
        backgroundColor: colors.backgroundMain,
        body: AbsorbPointer(
          absorbing: _isEndingSession,
          child: Column(
            children: [
              SecondaryAppBar(title: 'settings'.tr()),
              Expanded(
                child: ListView(
                  padding: const EdgeInsets.only(bottom: 40),
                  children: [
                    ..._buildAccountSection(colors),
                    ..._buildAppSection(colors, isDark),
                    ..._buildSupportSection(colors),
                    if (kDebugMode) ..._buildDevSection(colors),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildProgress(Color color) => SizedBox(
        width: 20,
        height: 20,
        child: CircularProgressIndicator(strokeWidth: 2, color: color),
      );

  List<Widget> _buildAccountSection(AbstractThemeColors colors) {
    return [
      _SectionHeader(label: 'settings_account'.tr()),
      SettingsItem(
        icon: Icons.edit_rounded,
        label: 'edit_profile'.tr(),
        onTap: () => guardedNavigate(() =>
            Navigator.push(context, SlideRoute(builder: (_) => const EditProfileWidget()))),
      ),
      const SettingsItemDivider(),
      SettingsItem(
        icon: Icons.block_rounded,
        label: 'blocked_users'.tr(),
        onTap: () => guardedNavigate(() =>
            Navigator.push(context, SlideRoute(builder: (_) => const BlockedUsersScreen()))),
      ),
      const SettingsItemDivider(),
      // 로그아웃은 자주 쓰는 되돌릴 수 있는 행동이라 중립 스타일 유지 —
      // 회원탈퇴(영구 삭제)와 동일한 빨간색을 쓰면 위험도 구분이 안 됨
      SettingsItem(
        icon: Icons.logout_rounded,
        label: 'logout'.tr(),
        trailing: _loggingOut ? _buildProgress(colors.activate) : null,
        onTap: _logout,
      ),
    ];
  }

  List<Widget> _buildAppSection(AbstractThemeColors colors, bool isDark) {
    return [
      _SectionHeader(label: 'settings_app'.tr()),
      SettingsItem(
        icon: isDark ? Icons.dark_mode_rounded : Icons.light_mode_rounded,
        label: 'dark_mode'.tr(),
        trailing: Switch.adaptive(
          value: isDark,
          onChanged: (_) => ThemeUtil.toggleTheme(context),
          activeThumbColor: colors.activate,
        ),
      ),
      const SettingsItemDivider(),
      SettingsItem(
        icon: Icons.schedule_rounded,
        label: 'timetable_current_time_line'.tr(),
        trailing: Switch.adaptive(
          value: _showCurrentTimeLine,
          onChanged: _toggleShowCurrentTimeLine,
          activeThumbColor: colors.activate,
        ),
      ),
      const SettingsItemDivider(),
      const _LanguageItem(),
      const SettingsItemDivider(),
      SettingsItem(
        icon: Icons.cleaning_services_rounded,
        label: 'clear_cache'.tr(),
        trailing: _clearingCache
            ? _buildProgress(colors.activate)
            : null,
        onTap: _clearingCache ? null : _clearCache,
      ),
      const SettingsItemDivider(),
      SettingsItem(
        icon: Icons.notifications_rounded,
        label: 'notif_settings'.tr(),
        onTap: () => guardedNavigate(() =>
            Navigator.push(context, SlideRoute(builder: (_) => const NotificationSettingsScreen()))),
      ),
    ];
  }

  List<Widget> _buildSupportSection(AbstractThemeColors colors) {
    return [
      _SectionHeader(label: 'settings_support'.tr()),
      ...supportLinkItems(
        context,
        onNotices: () => guardedNavigate(() => Navigator.push(
            context, SlideRoute(builder: (_) => const NoticeListScreen()))),
      ),
      const SettingsItemDivider(),
      SettingsItem(
        icon: Icons.code_rounded,
        label: 'opensource'.tr(),
        onTap: () => guardedNavigate(() =>
            Navigator.push(context, SlideRoute(builder: (_) => const OpensourceScreen()))),
      ),
      const SettingsItemDivider(),
      const AppVersionRow(),
      // 되돌릴 수 없는 회원탈퇴는 실수로 위 항목들과 헷갈려 눌리지 않도록
      // 얇은 구분선 대신 여백으로 물리적으로 떼어놓는다.
      const SizedBox(height: AppDimens.space20),
      SettingsItem(
        icon: Icons.person_remove_rounded,
        label: 'delete_account'.tr(),
        trailing: _deletingAccount ? _buildProgress(colors.error) : null,
        onTap: _deleteAccount,
        isDestructive: true,
      ),
    ];
  }

  List<Widget> _buildDevSection(AbstractThemeColors colors) {
    return [
      const _SectionHeader(label: 'DEV'),
      SettingsItem(
        icon: Icons.replay_rounded,
        label: 'onboarding_replay'.tr(),
        onTap: _resetOnboarding,
      ),
    ];
  }
}

class _SectionHeader extends StatelessWidget {
  final String label;

  const _SectionHeader({required this.label});

  @override
  Widget build(BuildContext context) {
    final colors = context.appColors;
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 24, 20, 8),
      child: Text(
        label.toUpperCase(),
        style: TextStyle(
          fontSize: AppDimens.fontSizeXxs,
          fontWeight: FontWeight.w700,
          color: colors.textSecondary,
          letterSpacing: 0.8,
        ),
      ),
    );
  }
}


class _LanguageItem extends StatefulWidget {
  const _LanguageItem();

  @override
  State<_LanguageItem> createState() => _LanguageItemState();
}

class _LanguageItemState extends State<_LanguageItem> {
  late Language _selected;

  @override
  void initState() {
    super.initState();
    _selected = currentLanguage;
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.appColors;
    return Container(
      color: colors.surface,
      padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 6),
      child: Row(
        children: [
          Icon(Icons.language_rounded, size: 20, color: colors.activate),
          const SizedBox(width: 14),
          Expanded(
            child: Text(
              'language'.tr(),
              style: TextStyle(
                fontSize: AppDimens.fontSizeLg,
                fontWeight: FontWeight.w500,
                color: colors.textTitle,
              ),
            ),
          ),
          _buildLanguageDropdown(context, colors),
        ],
      ),
    );
  }

  Widget _buildLanguageDropdown(BuildContext context, AbstractThemeColors colors) {
    return DropdownMenu<Language>(
      initialSelection: _selected,
      enableFilter: false,
      requestFocusOnTap: false,
      leadingIcon: Image.asset(_selected.flagPath, width: 16, height: 16),
      textStyle: TextStyle(
        fontSize: AppDimens.fontSizeMd,
        fontWeight: FontWeight.w600,
        color: colors.textTitle,
      ),
      inputDecorationTheme: InputDecorationTheme(
        isDense: true,
        contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(AppDimens.shapeInput),
          borderSide: BorderSide(color: colors.listDivider),
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(AppDimens.shapeInput),
          borderSide: BorderSide(color: colors.listDivider),
        ),
      ),
      menuStyle: MenuStyle(
        backgroundColor: WidgetStatePropertyAll(colors.surface),
        shape: WidgetStatePropertyAll(
          RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(AppDimens.shapeDialog),
          ),
        ),
      ),
      dropdownMenuEntries: Language.values.map((l) {
        return DropdownMenuEntry<Language>(
          value: l,
          label: l.name[0].toUpperCase() + l.name.substring(1),
          leadingIcon: Image.asset(l.flagPath, width: 16, height: 16),
        );
      }).toList(),
      onSelected: (value) async {
        if (value == null || value == _selected) return;
        setState(() => _selected = value);
        await context.setLocale(value.locale);
        unawaited(sl<FcmService>().updateLanguage(value.locale.languageCode));
        // 홈 화면 바로가기 라벨은 등록 시점 언어로 고정되므로 새 언어로 다시 등록
        await sl<QuickActionHandler>().register();
      },
    );
  }
}

