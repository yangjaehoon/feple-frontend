import 'dart:math';

import 'package:feple/common/app_events.dart';
import 'package:feple/common/common.dart';
import 'package:feple/common/widget/w_selectable_chip.dart';
import 'package:feple/common/constant/app_dimensions.dart';
import 'package:feple/common/widget/w_animated_list_item.dart';
import 'package:feple/common/widget/w_empty_state.dart';
import 'package:feple/common/widget/w_error_state.dart';
import 'package:feple/common/widget/w_refreshable_center.dart';
import 'package:feple/common/widget/w_skeleton_box.dart';
import 'package:feple/common/widget/w_tap_scale.dart';
import 'package:feple/common/util/confirm_dialog.dart';
import 'package:feple/common/util/navigate_after_fetch.dart';
import 'package:feple/common/util/popup_menu_item_builder.dart';
import 'package:feple/injection.dart';
import 'package:feple/model/notification_model.dart';
import 'package:feple/screen/notification/notification_count_notifier.dart';
import 'package:feple/screen/notification/notification_destination.dart';
import 'package:feple/screen/notification/notification_time_style.dart';
import 'package:feple/screen/notification/notification_notifier.dart';
import 'package:feple/screen/notification/w_notification_card.dart';
import 'package:feple/screen/settings/s_notification_settings.dart';
import 'package:feple/common/util/app_route.dart';
import 'package:feple/common/widget/w_scroll_to_top_button.dart';
import 'package:flutter/material.dart';
import 'package:feple/common/util/responsive_size.dart';
import 'package:feple/common/util/forced_refresh.dart';

// 섹션 헤더 또는 알림 카드를 구분하는 sealed class
sealed class _ListItem {}

class _SectionHeader extends _ListItem {
  final String label;
  _SectionHeader(this.label);
}

class _NotificationItem extends _ListItem {
  final NotificationModel model;
  _NotificationItem(this.model);
}

class NotificationScreen extends StatefulWidget {
  const NotificationScreen({super.key});

  @override
  State<NotificationScreen> createState() => _NotificationScreenState();
}

class _NotificationScreenState extends State<NotificationScreen> {
  // 삭제 취소(undo) 스낵바가 떠 있는 시간 — 이 안에 undo를 안 누르면 서버에 확정.
  static const _undoSnackbarDuration = Duration(seconds: 4);

  final _scrollController = ScrollController();
  late final NotificationNotifier _notifier;
  int? _navigatingId;
  bool _showScrollToTop = false;

  @override
  void initState() {
    super.initState();
    _notifier = NotificationNotifier();
    _scrollController.addListener(_onScroll);
    AppEvents.appResumed.addListener(_onAppResumed);
    AppEvents.pushMarkedRead.addListener(_onPushMarkedRead);
    _notifier.addListener(_onNotifierChanged);
    _notifier.load();
  }

  @override
  void dispose() {
    AppEvents.appResumed.removeListener(_onAppResumed);
    AppEvents.pushMarkedRead.removeListener(_onPushMarkedRead);
    _scrollController.removeListener(_onScroll);
    _scrollController.dispose();
    _notifier.removeListener(_onNotifierChanged);
    _notifier.dispose();
    super.dispose();
  }

  void _onNotifierChanged() {
    final deleteError = _notifier.deleteError;
    if (deleteError == null) return;
    _notifier.clearDeleteError();
    if (mounted) context.showErrorSnackbar(deleteError);
  }

  // refresh()는 실패 시 예외를 던지므로 자동 갱신 경로에서 그대로
  // 부르면 리스너 콜백 밖으로 빠져나가 unhandled async error가 된다
  void _onAppResumed() => unawaited(_notifier.refreshSilently());

  /// 읽음 처리보다 먼저 나간 조회가 옛 상태를 저장해 뒀을 수 있어 서버에서 다시 받는다.
  void _onPushMarkedRead() => unawaited(
      withForcedRefresh(() => _notifier.refreshSilently(force: true)));

  void _onScroll() {
    final pixels = _scrollController.position.pixels;
    final show = pixels > AppDimens.scrollToTopThreshold;
    if (show != _showScrollToTop) setState(() => _showScrollToTop = show);
    if (pixels >=
        _scrollController.position.maxScrollExtent -
            AppDimens.loadMoreTriggerDistance) {
      _notifier.loadMore();
    }
  }

  Future<void> _onTap(NotificationModel item) async {
    if (_navigatingId != null) return;
    // 응답을 기다리면 그동안 아무 표시가 없고, 다시 눌러 화면이 두 번 열릴 수 있다
    unawaited(_markRead(item));
    await navigateAfterFetch<Widget?>(
      context,
      fetch: () =>
          resolveNotificationDestination(item.type, item.referenceId),
      builder: (screen) => screen!, // null이면 navigateAfterFetch가 진입 전 반환
      setLoading: (v) => _setNavigatingId(v, item.id),
      errorTag: 'Notification',
    );
  }

  Future<void> _markRead(NotificationModel item) async {
    await _notifier.markRead(item);
    _reloadCountIfClosed();
  }

  /// 서버에 반영되기 전에 알림함을 나갔으면 앱바가 이미 옛 개수를 조회했을 수 있다.
  void _reloadCountIfClosed() {
    if (mounted) return;
    unawaited(sl<NotificationCountNotifier>().load(force: true));
  }

  void _setNavigatingId(bool loading, int id) {
    if (mounted) setState(() => _navigatingId = loading ? id : null);
  }

  Future<void> _onMarkAllRead() async {
    final success = await _notifier.markAllRead();
    if (!mounted || _notifier.hasUndoableDelete) return;
    if (!success) {
      context.showErrorSnackbar('save_failed'.tr());
    } else if (_notifier.filter != NotificationFilter.all) {
      // 지금 안 보이는 종류까지 함께 바뀐 것을 알린다
      context.showSuccessSnackbar('notif_mark_all_read_done'.tr());
    }
  }

  Future<void> _onDeleteAll() async {
    final confirmed = await showConfirmDialog(
      context,
      title: 'notif_delete_all_title'.tr(),
      content: 'notif_delete_all_content'.tr(),
      confirmLabel: 'notif_delete_all_confirm'.tr(),
    );
    if (!confirmed || !mounted) return;

    _notifier.removeAllLocally();
    final messenger = ScaffoldMessenger.of(context);
    messenger.hideCurrentSnackBar();
    unawaited(messenger
        .showSnackBar(
          SnackBar(
            content: Text('notif_delete_all_dismissed'.tr()),
            duration: _undoSnackbarDuration,
            persist: false,
            action: SnackBarAction(
              label: 'undo'.tr(),
              onPressed: _notifier.undoDeleteAll,
            ),
          ),
        )
        .closed
        .then((reason) async {
          if (reason != SnackBarClosedReason.action) {
            await _notifier.confirmDeleteAll();
            _reloadCountIfClosed();
          }
        }));
  }

  void _onMenuSelected(String value) {
    switch (value) {
      case 'settings':
        Navigator.push(
          context,
          SlideRoute(builder: (_) => const NotificationSettingsScreen()),
        );
      case 'delete_all':
        _onDeleteAll();
    }
  }

  List<PopupMenuEntry<String>> _buildMenuItems(AbstractThemeColors colors) {
    return [
      buildPopupMenuItem(
        value: 'settings',
        icon: Icons.settings_outlined,
        label: 'notif_settings'.tr(),
        colors: colors,
      ),
      // 서버는 필터와 상관없이 모두 지운다 — 안 보이는 알림까지 모르고 지우지
      // 않도록 전체를 보고 있을 때만 보여준다
      if (_notifier.filter == NotificationFilter.all &&
          _notifier.items.isNotEmpty) ...[
        const PopupMenuDivider(height: 1),
        buildPopupMenuItem(
          value: 'delete_all',
          icon: Icons.delete_outline_rounded,
          label: 'notif_delete_all_confirm'.tr(),
          colors: colors,
          danger: true,
        ),
      ],
    ];
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.appColors;
    return Scaffold(
      backgroundColor: colors.backgroundMain,
      floatingActionButton:
          _showScrollToTop ? _buildScrollToTopButton() : null,
      // AppBar/필터 칩은 각각 hasUnread·filter가 실제로 바뀔 때만 리빌드되도록
      // 별도 ValueNotifier로 구독 — 알림 하나를 읽음 처리할 때마다(다른 안 읽은
      // 알림이 남아있으면 hasUnread는 그대로) 화면 전체가 다시 그려지는 걸 방지
      body: Column(
        children: [
          ValueListenableBuilder<bool>(
            valueListenable: _notifier.hasUnreadNotifier,
            builder: (context, _, _) => _buildAppBar(colors),
          ),
          ValueListenableBuilder<NotificationFilter>(
            valueListenable: _notifier.filterNotifier,
            builder: (context, _, _) => _buildFilterChips(colors),
          ),
          Expanded(
            child: ListenableBuilder(
              listenable: _notifier,
              builder: (context, _) => RefreshIndicator(
                onRefresh: _onRefresh,
                color: colors.activate,
                child: _buildContent(colors),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Future<void> _onRefresh() async {
    try {
      await withForcedRefresh(() => _notifier.refresh(force: true));
    } catch (_) {
      if (mounted) context.showErrorSnackbar('refresh_failed'.tr());
    }
  }

  Widget _buildContent(AbstractThemeColors colors) {
    if (_notifier.isLoading) return _buildSkeleton(colors);
    if (_notifier.hasError) {
      return _buildScrollable(
        ErrorState.network(_notifier.error!, onRetry: _notifier.load),
      );
    }
    if (_notifier.items.isEmpty) {
      return _buildScrollable(
        EmptyState(
          icon: Icons.notifications_none_rounded,
          title: 'no_notifications'.tr(),
        ),
      );
    }
    return _buildNotificationList(colors);
  }

  // 스낵바가 버튼을 덮지 않도록 floatingActionButton 자리를 쓴다. 이 자리는 시스템
  // 여백만 피하므로, 본문 뒤로 이어진 하단 탭이 보이는 동안은 그 높이만큼 더 올린다.
  Widget _buildScrollToTopButton() {
    final coveredHeight = MediaQuery.paddingOf(context).bottom -
        MediaQuery.viewPaddingOf(context).bottom;
    return Padding(
      padding: EdgeInsets.only(bottom: max(0, coveredHeight)),
      child: ScrollToTopButton(
        controller: _scrollController,
        heroTag: 'notifScrollTop',
      ),
    );
  }

  Widget _buildAppBar(AbstractThemeColors colors) {
    return SafeArea(
      bottom: false,
      child: Container(
        height: AppDimens.appBarHeight,
        color: colors.backgroundMain,
        child: Row(
          children: [
            IconButton(
              tooltip: 'back'.tr(),
              icon: Icon(Icons.arrow_back_ios_rounded, color: colors.textTitle),
              onPressed: () => Navigator.pop(context),
            ),
            Expanded(
              child: Text(
                'notifications'.tr(),
                style: TextStyle(
                  color: colors.textTitle,
                  fontSize: AppDimens.fontSizeTitle,
                  fontWeight: FontWeight.w500,
                ),
                overflow: TextOverflow.ellipsis,
              ),
            ),
            IconButton(
              tooltip: 'mark_all_read'.tr(),
              icon: Icon(
                Icons.done_all_rounded,
                color: _notifier.hasUnread
                    ? colors.activate
                    : colors.textSecondary.withValues(alpha: 0.3),
              ),
              onPressed: _notifier.hasUnread ? _onMarkAllRead : null,
            ),
            _buildMenuButton(colors),
          ],
        ),
      ),
    );
  }

  Widget _buildMenuButton(AbstractThemeColors colors) {
    return PopupMenuButton<String>(
      tooltip: 'notif_settings'.tr(),
      icon: Icon(Icons.settings_rounded, color: colors.textTitle),
      onSelected: _onMenuSelected,
      itemBuilder: (_) => _buildMenuItems(colors),
      color: colors.surface,
      shadowColor: colors.cardShadow.withValues(alpha: 0.18),
      elevation: 3,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(AppDimens.shapeDialog),
      ),
      position: PopupMenuPosition.under,
    );
  }

  Widget _buildFilterChips(AbstractThemeColors colors) {
    return SizedBox(
      height: 40,
      child: ListView(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.symmetric(horizontal: 16),
        children: [
          SelectableChip(
            margin: const EdgeInsets.only(right: 8, bottom: 4),
            label: 'filter_all'.tr(),
            selected: _notifier.filter == NotificationFilter.all,
            onTap: () => _notifier.setFilter(NotificationFilter.all),
          ),
          SelectableChip(
            margin: const EdgeInsets.only(right: 8, bottom: 4),
            label: 'notif_filter_cert'.tr(),
            selected: _notifier.filter == NotificationFilter.cert,
            onTap: () => _notifier.setFilter(NotificationFilter.cert),
          ),
          SelectableChip(
            margin: const EdgeInsets.only(right: 8, bottom: 4),
            label: 'notif_filter_comment'.tr(),
            selected: _notifier.filter == NotificationFilter.comment,
            onTap: () => _notifier.setFilter(NotificationFilter.comment),
          ),
          SelectableChip(
            margin: const EdgeInsets.only(right: 8, bottom: 4),
            label: 'notif_filter_festival'.tr(),
            selected: _notifier.filter == NotificationFilter.festival,
            onTap: () => _notifier.setFilter(NotificationFilter.festival),
          ),
        ],
      ),
    );
  }

  void _dismissWithUndo(NotificationModel item) {
    _notifier.removeLocally(item);
    final messenger = ScaffoldMessenger.of(context);
    messenger.hideCurrentSnackBar();
    messenger
        .showSnackBar(
          SnackBar(
            content: Text('notification_dismissed'.tr()),
            duration: _undoSnackbarDuration,
            // Flutter 3.x: action != null이면 persist 기본값이 true → 타이머가 실행되도
            // 스낵바를 닫지 않음. 실행취소 버튼이 있어도 4초 후 자동 닫히도록 명시
            persist: false,
            action: SnackBarAction(
              label: 'undo'.tr(),
              onPressed: () => _notifier.undoDismiss(item),
            ),
          ),
        )
        .closed
        .then((reason) async {
          // 서버 삭제(confirmDismiss)는 setState 없이 서비스 호출+자체 try-catch만 하므로
          // 스낵바가 닫히는 시점에 화면을 이미 벗어났어도(mounted=false) 안전하게 호출 가능 —
          // 여기서 mounted를 체크하면 화면 이탈 시 서버 삭제가 누락돼 항목이 되살아나는 버그가 생김
          if (reason != SnackBarClosedReason.action) {
            await _notifier.confirmDismiss(item);
            _reloadCountIfClosed();
          }
        });
  }

  Widget _buildNotificationList(AbstractThemeColors colors) {
    final sectioned = _buildSectionedItems(_notifier.items);
    // 카드 배지 크기를 화면 폭에 비례해 계산 — 스크롤로 리스트 항목이 빠르게
    // 생성/폐기되는 itemBuilder 안에서 매번 MediaQuery.sizeOf(context)를 부르면
    // 각 항목이 개별적으로 MediaQuery 의존성을 등록하게 되어, 큰 폭으로 스크롤할
    // 때 위젯이 생성과 동시에 폐기되며 타이머가 정리되지 않는 문제가 있었다
    // (위젯 테스트로 재현·확인). 화면 단위에서 한 번만 계산해 내려준다.
    final screenWidth = MediaQuery.sizeOf(context).width;

    if (sectioned.isEmpty) {
      return _buildScrollable(
        EmptyState(
          icon: Icons.notifications_none_rounded,
          title: 'no_notifications'.tr(),
        ),
      );
    }

    return ListView.builder(
      controller: _scrollController,
      physics: const AlwaysScrollableScrollPhysics(),
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
      itemCount: sectioned.length + (_notifier.isLoadingMore ? 1 : 0),
      itemBuilder: (_, index) {
        if (index == sectioned.length) return _buildLoadMoreFooter(colors);

        final listItem = sectioned[index];
        if (listItem is _SectionHeader) {
          return _buildSectionHeaderTile(listItem.label, colors);
        }

        final item = (listItem as _NotificationItem).model;
        // 애니메이션용 알림 인덱스 (헤더 제외)
        final notifIndex =
            sectioned.take(index + 1).whereType<_NotificationItem>().length - 1;
        return _buildNotificationTile(item, notifIndex, screenWidth, colors);
      },
    );
  }

  Widget _buildLoadMoreFooter(AbstractThemeColors colors) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 16),
      child: Center(child: CircularProgressIndicator(color: colors.activate)),
    );
  }

  Widget _buildSectionHeaderTile(String label, AbstractThemeColors colors) {
    return Padding(
      padding: const EdgeInsets.only(top: 16, bottom: 8),
      child: Text(
        label,
        style: TextStyle(
          fontSize: AppDimens.fontSizeSm,
          fontWeight: FontWeight.w700,
          color: colors.textSecondary,
        ),
      ),
    );
  }

  Widget _buildNotificationTile(
    NotificationModel item,
    int notifIndex,
    double screenWidth,
    AbstractThemeColors colors,
  ) {
    final card = TapScale(
      child: NotificationCard(
        item: item,
        isLoading: _navigatingId == item.id,
        onTap: () => _onTap(item),
        screenWidth: screenWidth,
      ),
    );
    // Dismissible은 child(카드)를 클리핑 없이 translate만 하므로, 카드
    // 자체의 둥근 모서리가 드래그 중간 지점에서 깎아낸 작은 틈이 생김.
    // Dismissible의 background는 실제로 드러난 영역에만 클립되어 그 틈을
    // 못 채우므로, 항상 전체를 채우는 빨간 레이어를 카드 뒤에 별도로 깔아
    // 그 틈에서도 화면 배경이 아닌 삭제 색상이 보이게 함
    final rounded = Stack(
      children: [
        Positioned.fill(child: Container(color: colors.error)),
        Dismissible(
          key: ValueKey(item.id),
          direction: DismissDirection.endToStart,
          onDismissed: (_) => _dismissWithUndo(item),
          background: Container(
            alignment: Alignment.centerRight,
            padding: const EdgeInsets.only(right: 20),
            color: colors.error,
            child: const Icon(
              Icons.delete_rounded,
              color: Colors.white,
              size: 22,
            ),
          ),
          child: card,
        ),
      ],
    );

    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: AnimatedListItem(
        index: notifIndex,
        child: ClipRRect(
          borderRadius: BorderRadius.circular(AppDimens.cardRadiusSmall),
          child: rounded,
        ),
      ),
    );
  }

  List<_ListItem> _buildSectionedItems(List<NotificationModel> items) {
    final result = <_ListItem>[];
    String? lastLabel;
    for (final item in items) {
      final label = item.sectionLabel;
      if (label != lastLabel) {
        result.add(_SectionHeader(label));
        lastLabel = label;
      }
      result.add(_NotificationItem(item));
    }
    return result;
  }

  Widget _buildScrollable(Widget child) => RefreshableCenter(child: child);

  Widget _buildSkeleton(AbstractThemeColors colors) {
    final avatarSize = ResponsiveSize(context).w(40);
    return ListView.separated(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 24),
      itemCount: 5,
      separatorBuilder: (_, _) => const SizedBox(height: AppDimens.space8),
      itemBuilder: (_, _) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
        decoration: BoxDecoration(
          color: colors.surface,
          borderRadius: BorderRadius.circular(AppDimens.cardRadiusSmall),
          border: Border.all(color: colors.listDivider),
        ),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            SkeletonBox(
              width: avatarSize,
              height: avatarSize,
              borderRadius: BorderRadius.all(Radius.circular(avatarSize / 2)),
            ),
            const SizedBox(width: AppDimens.space12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: const [
                  SkeletonBox(height: 14),
                  SizedBox(height: AppDimens.space6),
                  SkeletonBox(width: 200, height: 12),
                  SizedBox(height: AppDimens.space4),
                  SkeletonBox(width: 80, height: 10),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
