import 'package:feple/common/app_events.dart';
import 'package:feple/common/common.dart';
import 'package:feple/common/constant/app_dimensions.dart';
import 'package:feple/common/util/app_route.dart';
import 'package:feple/common/util/navigation_guard.dart';
import 'package:feple/common/util/refresh_coordinator.dart';
import 'package:feple/common/widget/w_adaptive_refresh_view.dart';
import 'package:feple/screen/main/tab/my_page/w_festival_certification.dart';
import 'package:feple/screen/main/tab/my_page/w_festival_diary.dart';
import 'package:feple/screen/main/tab/my_page/w_guest_my_page.dart';
import 'package:feple/screen/main/tab/my_page/w_my_post_comment.dart';
import 'package:feple/screen/main/tab/my_page/w_my_song_requests.dart';
import 'package:feple/screen/main/tab/my_page/w_profile.dart';
import 'package:feple/screen/main/tab/search/w_feple_app_bar.dart';
import 'package:feple/screen/settings/s_settings.dart';
import 'package:feple/provider/user_provider.dart';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

class MyPageFragment extends StatefulWidget {
  const MyPageFragment({super.key});

  @override
  State<MyPageFragment> createState() => _MyPageFragmentState();
}

class _MyPageFragmentState extends State<MyPageFragment> with NavigationGuard {
  final _refresh = RefreshCoordinator();

  @override
  void initState() {
    super.initState();
    AppEvents.appResumed.addListener(_refreshQuietly);
    AppEvents.myPageOpened.addListener(_refreshQuietly);
  }

  @override
  void dispose() {
    AppEvents.appResumed.removeListener(_refreshQuietly);
    AppEvents.myPageOpened.removeListener(_refreshQuietly);
    super.dispose();
  }

  /// 사용자가 요청하지 않은 새로고침이라 실패해도 알리지 않는다 — 다른 탭을 보는
  /// 중일 수도 있다.
  void _refreshQuietly() => unawaited(_refresh.refreshAll());

  Future<void> _onRefresh() async {
    final succeeded = await _refresh.refreshAll();
    if (!succeeded && mounted) {
      context.showErrorSnackbar('refresh_failed'.tr());
    }
  }

  @override
  Widget build(BuildContext context) {
    context.locale; // Subscribe to locale changes so labels re-translate immediately
    // userId만 구독 — 프로필 사진·닉네임 변경 시 이 위젯은 재빌드하지 않음
    final userId = context.select<UserProvider, int?>((p) => p.currentUserId);
    final colors = context.appColors;

    return ColoredBox(
      color: colors.backgroundMain,
      child: Column(
        children: [
          FepleAppBar(
            'Feple',
            // 게스트에겐 설정(계정 전용)을 숨긴다 — 상단바에 이미 로그인 CTA가
            // 있고, 문의·약관·방침은 아래 GuestMyPageView가 보여준다.
            extraTrailingActions:
                userId == null ? const [] : [_buildSettingsButton(context)],
          ),
          if (userId == null)
            const Expanded(child: GuestMyPageView())
          else
            Expanded(
              child: AdaptiveRefreshView(
                indicatorColor: colors.activate,
                onRefresh: _onRefresh,
                padding: const EdgeInsets.only(bottom: AppDimens.scrollPaddingBottom),
                child: RefreshScope(
                  // 계정이 바뀌면 섹션이 보관하던 이전 계정의 내용을 버린다
                  key: ValueKey(userId),
                  coordinator: _refresh,
                  child: Column(
                    children: [
                      ProfileWidget(userId: userId),
                      MyPostCommentView(userId: userId),
                      const FestivalCertificationWidget(),
                      const FestivalDiaryWidget(),
                      const MySongRequestsView(),
                    ],
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }

  Widget _buildSettingsButton(BuildContext context) {
    return IconButton(
      tooltip: 'settings'.tr(),
      icon: Icon(Icons.settings_rounded, color: context.appColors.appBarIconColor),
      onPressed: () => guardedNavigate(() =>
          Navigator.push(context, SlideRoute(builder: (_) => const SettingsScreen()))),
    );
  }
}
