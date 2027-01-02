import 'package:feple/common/app_events.dart';
import 'package:feple/common/common.dart';
import 'package:feple/common/util/forced_refresh.dart';
import 'package:feple/common/util/future_refreshable.dart';
import 'package:feple/common/widget/w_async_content_builder.dart';
import 'package:feple/common/widget/w_empty_state.dart';
import 'package:feple/common/widget/w_error_state.dart';
import 'package:feple/injection.dart';
import 'package:feple/model/festival_preview.dart';
import 'package:feple/screen/onboarding/pick_submission.dart';
import 'package:feple/screen/onboarding/w_pick_card.dart';
import 'package:feple/screen/onboarding/w_pick_grid.dart';
import 'package:feple/screen/onboarding/w_pick_scaffold.dart';
import 'package:feple/service/festival_interaction_service.dart';
import 'package:feple/service/festival_service.dart';
import 'package:feple/service/user_service.dart';
import 'package:flutter/material.dart';

// 페스티벌 선택 화면(온보딩 진입/홈에서의 독립 진입 모두)이 한 번에 조회하는
// 다가오는 페스티벌 개수 상한. "고를 만한 페스티벌을 빠르게 보여주는" 화면의
// 목적상 목록 화면(FestivalPreviewProvider)처럼 스크롤 무한 로드를 붙이기보다
// 상한을 넉넉히 잡는 쪽을 택했다 — "다가오는 페스티벌"은 시간상 자연히 개수가
// 제한되는 데이터라 이 상한을 넘길 가능성이 낮다는 전제.
const upcomingFestivalsFetchSize = 100;

/// 페스티벌 좋아요 선택 화면 — 온보딩 흐름에서는 부모(OnboardingScreen)가
/// 개수를 확인하려고 미리 받아온 목록을 [initialFestivals]로 그대로 넘겨받아
/// 중복 조회 없이 표시하고(뒤이어 [progressDotIndex]로 5단계 중 자신의 위치를
/// 표시), 홈 화면 빈 상태에서의 독립 재진입에서는 [initialFestivals]가 없으므로
/// 직접 조회한다([progressDotIndex]는 null, 완료 시 화면을 닫음).
///
/// [onComplete]는 실제로 하나 이상 좋아요에 성공했는지(didLike)를 넘겨준다 —
/// 이 화면을 부모 스냅샷 위에 띄운 화면(예: LikedFestivalsScreen)이라면, 뭔가
/// 새로 좋아요됐을 때만 자신도 함께 닫고 데이터가 최신인 홈으로 보내는 식으로
/// 활용할 수 있다.
class FestivalPickScreen extends StatefulWidget {
  final Future<void> Function(bool didLike) onComplete;
  final List<FestivalPreview>? initialFestivals;
  final int? progressDotIndex;

  const FestivalPickScreen({
    super.key,
    required this.onComplete,
    this.initialFestivals,
    required this.progressDotIndex,
  });

  @override
  State<FestivalPickScreen> createState() => _FestivalPickScreenState();
}

class _FestivalPickScreenState extends State<FestivalPickScreen>
    with
        FutureRefreshable<List<FestivalPreview>, FestivalPickScreen>,
        PickSubmission<FestivalPickScreen> {
  static const _gridLayout = PickGridLayout(
    columns: 2,
    cardAspectRatio: 0.56,
    imageAspectRatio: 2 / 3,
  );

  bool _initialFestivalsConsumed = false;

  @override
  Future<List<FestivalPreview>> fetchData() {
    if (widget.initialFestivals != null && !_initialFestivalsConsumed) {
      _initialFestivalsConsumed = true;
      return Future.value(widget.initialFestivals!);
    }
    return sl<FestivalService>()
        .fetchPreviews(page: 0, size: upcomingFestivalsFetchSize, includeEnded: false)
        .then((page) => page.items);
  }

  // 찜한 목록은 다른 기기에서도 바뀌므로 저장된 응답이 아니라 서버 기준으로 읽는다.
  @override
  Future<Set<int>> fetchAddedIds(int userId) async {
    final liked = await withForcedRefresh(
      () => sl<UserService>().fetchLikedFestivals(userId),
    );
    return liked.map((f) => f.id).toSet();
  }

  @override
  Future<void> addItem(int id) => sl<FestivalInteractionService>().like(id);

  @override
  void notifyAdded() => AppEvents.festivalLikeChanged.value++;

  @override
  String get addFailedMessageKey => 'onboarding_festival_like_failed';

  @override
  Future<void> completePick(bool hasAdded) => widget.onComplete(hasAdded);

  void _retry() {
    refresh();
    loadAddedIds();
  }

  @override
  Widget build(BuildContext context) {
    final count = selectedIds.length;
    return PickScaffold(
      title: 'onboarding_festival_pick_title'.tr(),
      subtitle: 'onboarding_festival_pick_subtitle'.tr(),
      progressDotIndex: widget.progressDotIndex,
      selectedCount: count,
      selectedLabel: 'onboarding_festival_pick_selected'.tr(args: ['$count']),
      isSubmitting: isSubmitting,
      onSubmit: submit,
      child: _buildGrid(),
    );
  }

  Widget _buildGrid() {
    return AsyncContentBuilder<List<FestivalPreview>>(
      future: future,
      loadingBuilder: (_) => const PickGridSkeleton(layout: _gridLayout),
      errorBuilder: (error) => Center(
        child: ErrorState.network(
          error ?? Exception('unknown'),
          operationErrorKey: 'onboarding_festival_pick_load_failed',
          onRetry: _retry,
        ),
      ),
      emptyBuilder: (_) => Center(
        child: EmptyState(
          icon: Icons.event_busy_rounded,
          title: 'no_upcoming_festivals'.tr(),
        ),
      ),
      builder: (_, festivals) => PickGrid(
        layout: _gridLayout,
        itemCount: festivals.length,
        itemBuilder: (_, index) => _buildCard(festivals[index]),
      ),
    );
  }

  Widget _buildCard(FestivalPreview festival) {
    return PickCard(
      imageUrl: festival.posterUrl,
      name: festival.displayTitle(context.isEnglish),
      imageAspectRatio: _gridLayout.imageAspectRatio,
      memCacheWidth: 260,
      fallbackIcon: Icons.festival_rounded,
      selected: selectedIds.contains(festival.id),
      added: addedIds.contains(festival.id),
      addedLabel: 'onboarding_already_liked'.tr(),
      onTap: toggleCallbackFor(festival.id),
    );
  }
}
