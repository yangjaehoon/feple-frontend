import 'dart:io';

import 'package:feple/common/common.dart';
import 'package:feple/common/constant/app_dimensions.dart';
import 'package:feple/common/constant/festival_constants.dart';
import 'package:feple/common/widget/w_suggestion_banner.dart';
import 'package:feple/common/widget/w_surface_card.dart';
import 'package:feple/screen/main/tab/festival_list/w_festival_list.dart';
import 'package:feple/screen/main/tab/festival_list/w_festival_suggestion_sheet.dart';
import 'package:feple/screen/main/tab/search/w_feple_app_bar.dart';
import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import 'package:feple/common/app_events.dart';
import '../../../../provider/festival_preview_provider.dart';

class FestivalListFragment extends StatefulWidget {
  const FestivalListFragment({super.key});

  @override
  State<FestivalListFragment> createState() => _FestivalListFragmentState();
}

class _FestivalListFragmentState extends State<FestivalListFragment> {
  bool _filterExpanded = false;
  bool _showScrollToTop = false;
  late final ScrollController _scrollController = ScrollController();
  FestivalPreviewProvider? _festivalPreviewProvider;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    // dispose()에서 context.read()로 다시 조회하면, 트리 해체(예: 로그아웃) 중
    // 이미 deactivate된 ancestor를 조회하려다 예외가 발생할 수 있어 미리 저장해둠.
    // 리스너 등록도 여기서 — initState에선 아직 이 값이 없어 post-frame으로
    // 미뤘었지만, provider 인스턴스가 바뀔 때 재구독하는 게 더 정확하다.
    final provider = context.read<FestivalPreviewProvider>();
    if (!identical(provider, _festivalPreviewProvider)) {
      _festivalPreviewProvider?.removeListener(_onProviderChange);
      _festivalPreviewProvider = provider;
      _festivalPreviewProvider!.addListener(_onProviderChange);
    }
  }

  @override
  void initState() {
    super.initState();
    _scrollController.addListener(_onScroll);
    AppEvents.appResumed.addListener(_onAppResumed);
  }

  void _onProviderChange() {
    if (!mounted) return;
    final provider = _festivalPreviewProvider;
    final err = provider?.refreshError;
    if (err == null) return;
    provider!.clearRefreshError();
    context.showErrorSnackbar(err);
  }

  @override
  void dispose() {
    _festivalPreviewProvider?.removeListener(_onProviderChange);
    AppEvents.appResumed.removeListener(_onAppResumed);
    _scrollController.removeListener(_onScroll);
    _scrollController.dispose();
    super.dispose();
  }

  void _onAppResumed() {
    if (!mounted) return;
    _festivalPreviewProvider?.refresh();
  }

  void _onScroll() {
    if (!mounted) return;
    final pixels = _scrollController.position.pixels;
    final show = pixels > AppDimens.scrollToTopThreshold;
    if (show != _showScrollToTop) setState(() => _showScrollToTop = show);
    // 스크롤 콜백은 프레임마다 불리므로 didChangeDependencies에서 잡아둔
    // 인스턴스를 쓴다 — 매번 context.read로 InheritedWidget을 훑지 않도록.
    final provider = _festivalPreviewProvider;
    if (provider == null) return;
    if (!provider.canAutoLoadMore) return;
    if (pixels >= _scrollController.position.maxScrollExtent - AppDimens.loadMoreTriggerDistance) {
      provider.fetchNext();
    }
  }

  @override
  Widget build(BuildContext context) {
    context.locale; // Subscribe to locale changes so AppBar title re-translates immediately
    final colors = context.appColors;
    // 각 필터 Set을 개별 구독 — 로딩·목록 변경 시 재빌드 없음
    final selectedGenres = context.select<FestivalPreviewProvider, Set<String>>(
      (p) => p.selectedGenres,
    );
    final selectedRegions = context.select<FestivalPreviewProvider, Set<String>>(
      (p) => p.selectedRegions,
    );
    final selectedAgeRestrictions = context.select<FestivalPreviewProvider, Set<String>>(
      (p) => p.selectedAgeRestrictions,
    );

    return Stack(
      children: [
        _buildScaffoldBody(
          colors,
          selectedGenres,
          selectedRegions,
          selectedAgeRestrictions,
        ),
        if (_showScrollToTop) _buildScrollToTopButton(colors),
      ],
    );
  }

  Widget _buildScaffoldBody(
    AbstractThemeColors colors,
    Set<String> selectedGenres,
    Set<String> selectedRegions,
    Set<String> selectedAgeRestrictions,
  ) {
    return ColoredBox(
      color: colors.backgroundMain,
      child: Column(
        children: [
          FepleAppBar('festival_schedule'.tr()),
          Expanded(
            child: _buildRefreshableScroll(
              colors,
              selectedGenres,
              selectedRegions,
              selectedAgeRestrictions,
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildRefreshableScroll(
    AbstractThemeColors colors,
    Set<String> selectedGenres,
    Set<String> selectedRegions,
    Set<String> selectedAgeRestrictions,
  ) {
    Future<void> onRefresh() =>
        context.read<FestivalPreviewProvider>().refresh(force: true);

    final scrollView = CustomScrollView(
      controller: _scrollController,
      slivers: [
        if (Platform.isIOS) CupertinoSliverRefreshControl(onRefresh: onRefresh),
        SliverPadding(
          padding: const EdgeInsets.only(bottom: AppDimens.scrollPaddingBottom),
          // FestivalListWidget이 SliverList.builder를 반환해 카드가 화면에
          // 보일 때만 지연 빌드되도록 함 — SliverMainAxisGroup으로 필터 패널·
          // 로드모어 표시기와 하나의 스크롤 흐름으로 묶음
          sliver: SliverMainAxisGroup(
            slivers: [
              SliverToBoxAdapter(
                child: _FilterPanel(
                  expanded: _filterExpanded,
                  onToggle: () => setState(() => _filterExpanded = !_filterExpanded),
                  selectedGenres: selectedGenres,
                  selectedRegions: selectedRegions,
                  selectedAgeRestrictions: selectedAgeRestrictions,
                ),
              ),
              const FestivalListWidget(),
              const SliverToBoxAdapter(child: _LoadMoreFooter()),
              const SliverToBoxAdapter(child: _FestivalSuggestionBanner()),
            ],
          ),
        ),
      ],
    );

    if (Platform.isIOS) return scrollView;
    return RefreshIndicator(onRefresh: onRefresh, color: colors.activate, child: scrollView);
  }

  Widget _buildScrollToTopButton(AbstractThemeColors colors) {
    return Positioned(
      bottom: 20,
      right: 16,
      child: FloatingActionButton.small(
        heroTag: 'festivalScrollTop',
        onPressed: () => _scrollController.animateTo(
          0,
          duration: AppDimens.animNormal,
          curve: Curves.easeOut,
        ),
        backgroundColor: colors.surface,
        foregroundColor: colors.textTitle,
        elevation: 6,
        child: const Icon(Icons.arrow_upward_rounded, size: 20),
      ),
    );
  }
}

class _FilterPanel extends StatelessWidget {
  final bool expanded;
  final VoidCallback onToggle;
  final Set<String> selectedGenres;
  final Set<String> selectedRegions;
  final Set<String> selectedAgeRestrictions;

  const _FilterPanel({
    required this.expanded,
    required this.onToggle,
    required this.selectedGenres,
    required this.selectedRegions,
    required this.selectedAgeRestrictions,
  });

  int get _activeFilterCount =>
      selectedGenres.length + selectedRegions.length + selectedAgeRestrictions.length;

  @override
  Widget build(BuildContext context) {
    final colors = context.appColors;
    // context.read: 콜백 전용 (반응형 상태 아님)
    final p = context.read<FestivalPreviewProvider>();

    return Container(
      margin: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
      decoration: BoxDecoration(
        color: colors.surface,
        borderRadius: BorderRadius.circular(AppDimens.cardRadiusSmall),
        boxShadow: CardShadows.subtle(colors),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _buildHeader(context, colors, p.clearFilters),
          if (expanded) ...[
            Divider(height: 1, color: colors.listDivider),
            _buildBody(colors, p),
          ],
        ],
      ),
    );
  }

  Widget _buildHeader(BuildContext context, AbstractThemeColors colors, VoidCallback onClearFilters) {
    return InkWell(
      onTap: onToggle,
      borderRadius: BorderRadius.circular(AppDimens.cardRadiusSmall),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
        child: Row(
          children: [
            Icon(Icons.tune_rounded, size: 18, color: colors.activate),
            const SizedBox(width: AppDimens.space8),
            Text(
              'btn_filter'.tr(),
              style: TextStyle(
                fontSize: AppDimens.fontSizeMd,
                fontWeight: FontWeight.w700,
                color: colors.textTitle,
              ),
            ),
            if (_activeFilterCount > 0) ...[
              const SizedBox(width: AppDimens.space6),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
                decoration: BoxDecoration(
                  color: colors.activate,
                  borderRadius: BorderRadius.circular(AppDimens.cardRadiusTiny),
                ),
                child: Text(
                  '$_activeFilterCount',
                  style: TextStyle(
                      color: Theme.of(context).colorScheme.onPrimary, fontSize: AppDimens.fontSizeXxs, fontWeight: FontWeight.w700),
                ),
              ),
            ],
            const Spacer(),
            if (_activeFilterCount > 0)
              GestureDetector(
                onTap: onClearFilters,
                child: Text(
                  'btn_reset'.tr(),
                  style: TextStyle(fontSize: AppDimens.fontSizeXs, color: colors.textSecondary),
                ),
              ),
            const SizedBox(width: AppDimens.space8),
            Icon(
              expanded
                  ? Icons.keyboard_arrow_up_rounded
                  : Icons.keyboard_arrow_down_rounded,
              color: colors.textSecondary,
              size: 20,
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildBody(AbstractThemeColors colors, FestivalPreviewProvider p) {
    return Padding(
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _FilterSection(
            label: 'filter_genre'.tr(),
            items: kGenreOptions,
            selected: selectedGenres,
            onToggle: p.toggleGenre,
          ),
          const SizedBox(height: AppDimens.space12),
          _FilterSection(
            label: 'filter_region'.tr(),
            items: kRegionOptions,
            selected: selectedRegions,
            onToggle: p.toggleRegion,
          ),
          const SizedBox(height: AppDimens.space12),
          _FilterSection(
            label: 'filter_age_restriction'.tr(),
            items: kAgeRestrictionOptions,
            selected: selectedAgeRestrictions,
            onToggle: p.toggleAgeRestriction,
          ),
        ],
      ),
    );
  }
}

class _FilterSection extends StatelessWidget {
  final String label;
  final List<(String, String)> items;
  final Set<String> selected;
  final void Function(String) onToggle;

  const _FilterSection({
    required this.label,
    required this.items,
    required this.selected,
    required this.onToggle,
  });

  @override
  Widget build(BuildContext context) {
    final colors = context.appColors;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          label,
          style: TextStyle(fontSize: AppDimens.fontSizeXs, fontWeight: FontWeight.w700, color: colors.textSecondary),
        ),
        const SizedBox(height: AppDimens.space8),
        _buildChips(context, colors),
      ],
    );
  }

  Widget _buildChips(BuildContext context, AbstractThemeColors colors) {
    return Wrap(
      spacing: 8,
      runSpacing: 6,
      children: items.map((item) {
        final (value, displayName) = item;
        return _buildChip(context, colors, value, displayName, selected.contains(value));
      }).toList(),
    );
  }

  Widget _buildChip(BuildContext context, AbstractThemeColors colors, String value, String displayName, bool isSelected) {
    return GestureDetector(
      onTap: () => onToggle(value),
      child: AnimatedContainer(
        duration: AppDimens.animXFast,
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
        decoration: BoxDecoration(
          color: isSelected ? colors.activate : colors.backgroundMain,
          borderRadius: BorderRadius.circular(AppDimens.cardRadius),
          border: Border.all(color: isSelected ? colors.activate : colors.listDivider),
        ),
        child: Text(
          displayName.tr(),
          style: TextStyle(
            fontSize: AppDimens.fontSizeSm,
            fontWeight: FontWeight.w600,
            color: isSelected ? Theme.of(context).colorScheme.onPrimary : colors.textTitle,
          ),
        ),
      ),
    );
  }
}

/// 목록 끝의 추가 로딩 표시. 실패하면 다시 시도 버튼으로 바뀐다.
class _LoadMoreFooter extends StatelessWidget {
  const _LoadMoreFooter();

  @override
  Widget build(BuildContext context) {
    // 필요한 값만 구독 — 목록·필터 변경으로는 리빌드되지 않게 한다
    final isLoadingMore = context.select<FestivalPreviewProvider, bool>(
      (p) => p.isLoadingMore,
    );
    final hasFailed = context.select<FestivalPreviewProvider, bool>(
      (p) => p.loadMoreError != null,
    );
    if (hasFailed) return _buildRetry(context);
    if (!isLoadingMore) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 20),
      child: Center(
        child: CircularProgressIndicator(color: context.appColors.activate),
      ),
    );
  }

  Widget _buildRetry(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 12),
      child: Center(
        child: TextButton.icon(
          onPressed: context.read<FestivalPreviewProvider>().fetchNext,
          icon: const Icon(Icons.refresh_rounded, size: 18),
          label: Text('retry'.tr()),
          style: TextButton.styleFrom(
            foregroundColor: context.appColors.activate,
          ),
        ),
      ),
    );
  }
}

class _FestivalSuggestionBanner extends StatelessWidget {
  const _FestivalSuggestionBanner();

  @override
  Widget build(BuildContext context) {
    return SuggestionBanner(
      icon: Icons.add_location_alt_rounded,
      titleKey: 'festival_suggestion_banner',
      subtitleKey: 'festival_suggestion_banner_sub',
      margin: const EdgeInsets.fromLTRB(20, 8, 20, 20),
      sheetBuilder: (_) => const FestivalSuggestionSheet(),
    );
  }
}
