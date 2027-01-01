import 'package:feple/common/app_events.dart';
import 'package:feple/common/common.dart';
import 'package:feple/common/widget/w_selectable_chip.dart';
import 'package:feple/common/widget/w_animated_list_item.dart';
import 'package:feple/common/widget/w_error_state.dart';
import 'package:feple/common/widget/w_skeleton_box.dart';
import 'package:feple/common/widget/w_suggestion_banner.dart';
import 'package:feple/common/widget/w_tap_scale.dart';
import 'package:feple/common/util/app_route.dart';
import 'package:feple/common/util/future_refreshable.dart';
import 'package:feple/common/util/navigation_guard.dart';
import 'package:feple/common/util/refresh_coordinator.dart';
import 'package:feple/provider/user_provider.dart';
import 'package:feple/screen/main/tab/search/artist_genre_style.dart';
import 'package:feple/screen/main/tab/search/w_artist_card.dart';
import 'package:feple/screen/main/tab/search/w_artist_suggestion_sheet.dart';
import 'package:feple/common/constant/app_dimensions.dart';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../../../../model/artist_model.dart';
import 'package:feple/injection.dart';
import '../../../../service/artist_service.dart';
import '../../../../service/artist_follow_service.dart';
import 'artist_page/s_artist_page.dart';

class ArtistDiscoverySection extends StatefulWidget {
  const ArtistDiscoverySection({super.key});

  @override
  State<ArtistDiscoverySection> createState() => ArtistDiscoverySectionState();
}

class ArtistDiscoverySectionState extends State<ArtistDiscoverySection>
    with
        FutureRefreshable<List<Artist>, ArtistDiscoverySection>,
        RefreshableSection<ArtistDiscoverySection> {
  final _artistService = sl<ArtistService>();
  final _followService = sl<ArtistFollowService>();

  int? _userId;
  Set<int> _followedIds = {};
  // 늦게 온 이전 조회가 더 최신 결과를 덮어쓰지 않도록 가드. 최신 조회가 실패하면
  // 먼저 보낸 조회의 결과라도 써야 하므로 마지막으로 반영한 번호와 비교한다.
  int _followedIdsRequestId = 0;
  int _appliedRequestId = 0;
  // 새로고침하면 FutureBuilder가 waiting으로 돌아가 스켈레톤을 그리고,
  // 그 과정에서 _ArtistContent 엘리먼트가 파괴된다 — 선택한 장르를 그 안에
  // 두면 당겨서 새로고침할 때마다 필터가 "전체"로 초기화된다.
  String? _selectedGenre;

  @override
  Future<List<Artist>> fetchData() => _artistService.fetchArtists();

  @override
  void initState() {
    super.initState();
    AppEvents.artistFollowChanged.addListener(_onArtistFollowChanged);
  }

  // 이 탭은 자동 로그인보다 먼저 만들어지고 로그인/로그아웃 뒤에도 유지되므로,
  // 계정이 바뀔 때마다 이전 표시를 지우고 다시 읽는다.
  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final userId = context.watch<UserProvider>().currentUserId;
    if (userId == _userId) return;
    _userId = userId;
    _followedIds = {};
    unawaited(_loadFollowedIds());
  }

  @override
  void dispose() {
    AppEvents.artistFollowChanged.removeListener(_onArtistFollowChanged);
    super.dispose();
  }

  void _onArtistFollowChanged() => _loadFollowedIds();

  // 목록/팔로우 상태를 함께 새로고침하고 끝날 때까지 기다린다.
  @override
  Future<void> refresh() => Future.wait([super.refresh(), _loadFollowedIds()]);

  @override
  Future<void> refreshSection() => refresh();

  Future<void> _loadFollowedIds() async {
    final requestId = ++_followedIdsRequestId;
    final userId = _userId;
    if (userId == null) return;
    try {
      final ids = await _followService.fetchFollowingIds(userId);
      if (!mounted || userId != _userId || requestId < _appliedRequestId) return;
      _appliedRequestId = requestId;
      setState(() => _followedIds = ids);
    } catch (e) {
      debugPrint('[ArtistDiscovery] follow ids load failed: $e');
    }
  }

  @override
  Widget build(BuildContext context) {
    return FutureBuilder<List<Artist>>(
      future: future,
      builder: (context, snapshot) {
        if (snapshot.connectionState != ConnectionState.done) {
          return _buildSkeleton();
        }
        if (snapshot.hasError) {
          return ErrorState.network(snapshot.error!, onRetry: refresh);
        }
        final artists = snapshot.data ?? [];
        final genres = _sortGenresByPriority(extractArtistGenres(artists));
        // 새로고침으로 그 장르의 아티스트가 모두 사라졌으면 전체로 되돌린다
        final selected =
            genres.contains(_selectedGenre) ? _selectedGenre : null;
        return _ArtistContent(
          allArtists: artists,
          genres: genres,
          selectedGenre: selected,
          onGenreChanged: (genre) => setState(() => _selectedGenre = genre),
          followedIds: _followedIds,
          onRefreshFollowedIds: _loadFollowedIds,
        );
      },
    );
  }

  Widget _buildSkeleton() {
    return Padding(
      padding: const EdgeInsets.only(top: 16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Padding(
            padding: EdgeInsets.symmetric(horizontal: 20),
            child: SkeletonBox(width: 72, height: 20),
          ),
          const SizedBox(height: AppDimens.space10),
          SizedBox(
            height: 36,
            child: ListView(
              scrollDirection: Axis.horizontal,
              padding: const EdgeInsets.symmetric(horizontal: 20),
              children: List.generate(
                4,
                (_) => const Padding(
                  padding: EdgeInsets.only(right: 8),
                  child: SkeletonBox(
                    width: 60,
                    height: 36,
                    borderRadius: BorderRadius.all(Radius.circular(20)),
                  ),
                ),
              ),
            ),
          ),
          const SizedBox(height: AppDimens.space12),
          _buildSkeletonGrid(),
        ],
      ),
    );
  }

  Widget _buildSkeletonGrid() {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 20),
      child: LayoutBuilder(
        builder: (context, constraints) {
          final colWidth = gridColumnWidth(constraints.maxWidth);
          return Wrap(
            spacing: 12,
            runSpacing: 16,
            children: List.generate(
              6,
              (_) => SizedBox(
                width: colWidth,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.center,
                  children: const [
                    AspectRatio(
                      aspectRatio: 1.0,
                      child: SkeletonBox(
                        height: double.infinity,
                        borderRadius: BorderRadius.all(Radius.circular(12)),
                      ),
                    ),
                    SizedBox(height: AppDimens.space8),
                    SkeletonBox(width: 60, height: 13),
                  ],
                ),
              ),
            ),
          );
        },
      ),
    );
  }
}

class _ArtistContent extends StatefulWidget {
  final List<Artist> allArtists;
  final List<String> genres;
  final String? selectedGenre;
  final ValueChanged<String?> onGenreChanged;
  final Set<int> followedIds;
  final VoidCallback onRefreshFollowedIds;

  const _ArtistContent({
    required this.allArtists,
    required this.genres,
    required this.selectedGenre,
    required this.onGenreChanged,
    required this.followedIds,
    required this.onRefreshFollowedIds,
  });

  @override
  State<_ArtistContent> createState() => _ArtistContentState();
}

// 전체 다음에 노출할 우선순위 — 나머지 장르는 그 뒤에 기존 정렬 순서대로 붙는다.
const List<String> _genrePriorityOrder = ['Band', 'Indie', 'Hip-hop', 'R&B', 'Ballad'];

List<String> _sortGenresByPriority(List<String> genres) {
  final prioritized = _genrePriorityOrder.where(genres.contains);
  final rest = genres.where((g) => !_genrePriorityOrder.contains(g));
  return [...prioritized, ...rest];
}

class _ArtistContentState extends State<_ArtistContent> with NavigationGuard {
  @override
  Widget build(BuildContext context) {
    final colors = context.appColors;
    final selected = widget.selectedGenre;
    final artists = selected == null
        ? widget.allArtists
        : widget.allArtists.where((a) => a.genres.contains(selected)).toList();
    return _buildContent(artists, widget.genres, colors);
  }

  Future<void> _navigateToArtist(Artist artist) => guardedNavigate(
        () => Navigator.push(
          context,
          SlideRoute(builder: (context) => ArtistScreen.fromArtist(artist)),
        ).then((_) {
          if (mounted) widget.onRefreshFollowedIds();
        }),
      );

  Widget _buildTitle(AbstractThemeColors colors) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 20),
      child: Text(
        'artist'.tr(),
        style: TextStyle(
          fontSize: AppDimens.fontSizeTitle,
          fontWeight: FontWeight.w800,
          color: colors.textTitle,
          letterSpacing: -0.3,
        ),
      ),
    );
  }

  Widget _buildGenreChips(List<String> genres) {
    return SelectableChipRow<String>(
      values: genres,
      selected: widget.selectedGenre,
      allLabel: 'filter_all'.tr(),
      labelOf: artistGenreLabel,
      onChanged: widget.onGenreChanged,
    );
  }

  Widget _buildArtistGrid(List<Artist> artists) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 20),
      child: LayoutBuilder(
        builder: (context, constraints) {
          final colWidth = gridColumnWidth(constraints.maxWidth);
          return Wrap(
            spacing: 12,
            runSpacing: 16,
            children: [
              for (int index = 0; index < artists.length; index++)
                SizedBox(
                  width: colWidth,
                  child: AnimatedListItem(
                    index: index,
                    child: TapScale(
                      onTap: () => _navigateToArtist(artists[index]),
                      child: ArtistCard(
                        profileImageUrl: artists[index].profileImageUrl,
                        name: artists[index].displayName(context.isEnglish),
                        isFollowed: widget.followedIds.contains(
                          artists[index].id,
                        ),
                      ),
                    ),
                  ),
                ),
            ],
          );
        },
      ),
    );
  }

  Widget _buildContent(
    List<Artist> artists,
    List<String> genres,
    AbstractThemeColors colors,
  ) {
    return Padding(
      padding: const EdgeInsets.only(top: 16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _buildTitle(colors),
          const SizedBox(height: AppDimens.space10),
          _buildGenreChips(genres),
          const SizedBox(height: AppDimens.space12),
          _buildArtistGrid(artists),
          const SizedBox(height: AppDimens.space20),
          const _ArtistSuggestionBanner(),
          const SizedBox(height: AppDimens.space8),
        ],
      ),
    );
  }
}

/// 3열 아티스트 그리드의 컬럼 폭 — 스켈레톤과 실제 그리드가 동일하게 사용.
double gridColumnWidth(double maxWidth) => (maxWidth - 24) / 3;

class _ArtistSuggestionBanner extends StatelessWidget {
  const _ArtistSuggestionBanner();

  @override
  Widget build(BuildContext context) {
    return SuggestionBanner(
      icon: Icons.person_add_rounded,
      titleKey: 'artist_suggestion_banner',
      subtitleKey: 'artist_suggestion_banner_sub',
      sheetBuilder: (_) => const ArtistSuggestionSheet(),
    );
  }
}
