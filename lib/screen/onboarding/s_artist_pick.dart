import 'package:feple/common/app_events.dart';
import 'package:feple/common/common.dart';
import 'package:feple/common/widget/w_selectable_chip.dart';
import 'package:feple/common/util/forced_refresh.dart';
import 'package:feple/common/util/future_refreshable.dart';
import 'package:feple/common/widget/w_async_content_builder.dart';
import 'package:feple/common/widget/w_error_state.dart';
import 'package:feple/injection.dart';
import 'package:feple/model/artist_model.dart';
import 'package:feple/screen/main/tab/search/artist_genre_style.dart';
import 'package:feple/screen/onboarding/pick_submission.dart';
import 'package:feple/screen/onboarding/w_pick_card.dart';
import 'package:feple/screen/onboarding/w_pick_grid.dart';
import 'package:feple/screen/onboarding/w_pick_scaffold.dart';
import 'package:feple/service/artist_follow_service.dart';
import 'package:feple/service/artist_service.dart';
import 'package:flutter/material.dart';

/// 아티스트 팔로우 선택 화면 — 온보딩 흐름(뒤이어 페스티벌 선택 단계로 진행,
/// [progressDotIndex]로 5단계 중 자신의 위치를 표시)과 홈 화면 빈 상태에서의
/// 독립 재진입(완료 시 그냥 화면을 닫음, [progressDotIndex]는 null) 양쪽에서
/// 재사용된다. 진행 도트를 몇 번째에 표시할지는 호출하는 쪽(온보딩 흐름의
/// 구성)만 아는 정보라 여기서 기본값을 두지 않고 매번 명시적으로 받는다.
///
/// [onComplete]는 실제로 하나 이상 팔로우에 성공했는지(didFollow)를 넘겨준다 —
/// FestivalPickScreen.onComplete(didLike)와 대칭을 맞춘 것으로, 이 화면을 부모
/// 스냅샷 위에 띄운 화면이 있다면 뭔가 새로 팔로우됐을 때만 자신도 함께 닫고
/// 데이터가 최신인 화면으로 보내는 식으로 활용할 수 있다.
class ArtistPickScreen extends StatefulWidget {
  final Future<void> Function(bool didFollow) onComplete;
  final int? progressDotIndex;

  const ArtistPickScreen({
    super.key,
    required this.onComplete,
    required this.progressDotIndex,
  });

  @override
  State<ArtistPickScreen> createState() => _ArtistPickScreenState();
}

class _ArtistPickScreenState extends State<ArtistPickScreen>
    with
        FutureRefreshable<List<Artist>, ArtistPickScreen>,
        PickSubmission<ArtistPickScreen> {
  static const _gridLayout = PickGridLayout(
    columns: 3,
    cardAspectRatio: 0.72,
    imageAspectRatio: 1,
  );

  String? _selectedGenre;

  @override
  Future<List<Artist>> fetchData() => sl<ArtistService>().fetchArtists();

  // 팔로우 목록은 다른 기기에서도 바뀌므로 저장된 응답이 아니라 서버 기준으로 읽는다.
  @override
  Future<Set<int>> fetchAddedIds(int userId) => withForcedRefresh(
        () => sl<ArtistFollowService>().fetchFollowingIds(userId),
      );

  // 이미 팔로우한 아티스트를 다시 팔로우해도 서버는 그대로 둔다.
  @override
  Future<void> addItem(int id) => sl<ArtistFollowService>().follow(id);

  @override
  void notifyAdded() => AppEvents.artistFollowChanged.value++;

  @override
  String get addFailedMessageKey => 'onboarding_follow_failed';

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
      title: 'onboarding_pick_title'.tr(),
      subtitle: 'onboarding_pick_subtitle'.tr(),
      progressDotIndex: widget.progressDotIndex,
      selectedCount: count,
      selectedLabel: 'onboarding_pick_selected'.tr(args: ['$count']),
      isSubmitting: isSubmitting,
      onSubmit: submit,
      child: _buildGrid(context.appColors),
    );
  }

  Widget _buildGrid(AbstractThemeColors colors) {
    return AsyncContentBuilder<List<Artist>>(
      future: future,
      loadingBuilder: (_) => const PickGridSkeleton(layout: _gridLayout),
      errorBuilder: (error) => Center(
        child: ErrorState.network(
          error ?? Exception('unknown'),
          operationErrorKey: 'onboarding_pick_load_failed',
          onRetry: _retry,
        ),
      ),
      isEmpty: (_) => false,
      builder: (_, artists) {
        final genres = extractArtistGenres(artists);
        final filtered = _selectedGenre == null
            ? artists
            : artists.where((a) => a.genres.contains(_selectedGenre)).toList();
        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (genres.isNotEmpty) _buildGenreChips(genres, colors),
            Expanded(
              child: PickGrid(
                key: ValueKey(_selectedGenre),
                layout: _gridLayout,
                itemCount: filtered.length,
                itemBuilder: (_, index) => _buildCard(filtered[index]),
              ),
            ),
          ],
        );
      },
    );
  }

  Widget _buildCard(Artist artist) {
    return PickCard(
      imageUrl: artist.profileImageUrl,
      name: artist.displayName(context.isEnglish),
      imageAspectRatio: _gridLayout.imageAspectRatio,
      memCacheWidth: 200,
      fallbackIcon: Icons.person_rounded,
      selected: selectedIds.contains(artist.id),
      added: addedIds.contains(artist.id),
      addedLabel: 'onboarding_already_following'.tr(),
      onTap: toggleCallbackFor(artist.id),
    );
  }

  Widget _buildGenreChips(List<String> genres, AbstractThemeColors colors) {
    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      padding: const EdgeInsets.fromLTRB(20, 8, 20, 4),
      child: Row(
        children: [
          SelectableChip(
            label: 'genre_all'.tr(),
            selected: _selectedGenre == null,
            unselectedTextColor: colors.textTitle,
            onTap: () => setState(() => _selectedGenre = null),
          ),
          ...genres.map(
            (genre) => SelectableChip(
              label: artistGenreLabel(genre),
              selected: _selectedGenre == genre,
              unselectedTextColor: colors.textTitle,
              onTap: () => setState(() => _selectedGenre = genre),
            ),
          ),
        ],
      ),
    );
  }
}
