import 'package:feple/common/common.dart';
import 'package:feple/common/constant/app_dimensions.dart';
import 'package:feple/common/widget/w_empty_state.dart';
import 'package:feple/common/widget/w_surface_card.dart';
import 'package:feple/common/widget/w_tap_scale.dart';
import 'package:feple/screen/main/tab/home/s_all_favorite_boards.dart';
import 'package:feple/screen/main/tab/home/w_favorite_boards_section_skeleton.dart';
import 'package:feple/screen/main/tab/home/w_home_section_header.dart';
import 'package:feple/model/favorite_board.dart';
import 'package:feple/screen/main/tab/home/favorite_board_navigation.dart';
import 'package:feple/screen/main/tab/home/favorite_boards_prefs_manager.dart';
import 'package:feple/common/util/app_route.dart';
import 'package:feple/common/util/navigation_guard.dart';
import 'package:feple/common/util/responsive_size.dart';
import 'package:flutter/material.dart';
import 'package:cached_network_image/cached_network_image.dart';

class FavoriteBoardsSection extends StatefulWidget {
  final List<FavoriteBoard> allBoards;
  final int userId;

  const FavoriteBoardsSection({
    super.key,
    required this.allBoards,
    required this.userId,
  });

  @override
  State<FavoriteBoardsSection> createState() => _FavoriteBoardsSectionState();
}

class _FavoriteBoardsSectionState extends State<FavoriteBoardsSection>
    with NavigationGuard {
  List<String> _orderedSelectedIds = [];
  bool _prefsLoaded = false;
  late final FavoriteBoardsPrefsManager _prefs;

  @override
  void initState() {
    super.initState();
    _prefs = FavoriteBoardsPrefsManager(widget.userId);
    _loadPrefs();
  }

  @override
  void didUpdateWidget(covariant FavoriteBoardsSection oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!_prefsLoaded) return;

    final oldIds = oldWidget.allBoards.map((b) => b.boardId).toSet();
    final newIds = widget.allBoards.map((b) => b.boardId).toSet();
    // Dart Set은 == 연산자가 identity 비교 → 직접 집합 동등 비교
    if (oldIds.length == newIds.length && oldIds.containsAll(newIds)) return;

    // 기존 선택 목록 중 유효한 것만 유지
    final stillSelected = _orderedSelectedIds.where(newIds.contains).toList();
    // oldIds에 없는 ID만 "진짜 신규" 게시판 — 이전에 비활성화된 게시판은 제외
    final addedIds = widget.allBoards
        .map((b) => b.boardId)
        .where((id) => !oldIds.contains(id))
        .toList();

    setState(() => _orderedSelectedIds = [...stillSelected, ...addedIds]);
  }

  Future<void> _loadPrefs() async {
    final allIds = widget.allBoards.map((b) => b.boardId).toList();
    final ordered = await _prefs.load(allIds);
    if (!mounted) return;
    setState(() {
      _orderedSelectedIds = ordered;
      _prefsLoaded = true;
    });
  }

  Future<void> _savePrefs(List<String> orderedSelected) async {
    final allIds = widget.allBoards.map((b) => b.boardId).toList();
    try {
      await _prefs.save(orderedSelected, allIds);
    } catch (e) {
      // 화면에 반영된 선택은 이미 유효하므로 재로드 전까지는 문제없음 —
      // 다음 실행 시 선택이 저장 전으로 되돌아갈 수 있음을 로그로만 남김
      debugPrint('favorite boards persist error: $e');
    }
  }

  // 홈의 다른 빈 상태 CTA(HomeArtistsSection/HomeFestivalsSection)는 내비게이션을
  // 콜백으로 주입받아 부모(f_home.dart)가 소유하지만, 이 위젯은 "더보기" 버튼도
  // 이미 자체적으로 _openAllBoards()를 호출하던 기존 구조라 CTA도 그 패턴을
  // 그대로 따른다 — 이 파일 안에서의 일관성을 우선함.
  void _openAllBoards() {
    guardedNavigate(
      () => Navigator.push(
        context,
        SlideRoute(
          builder: (_) => AllFavoriteBoardsScreen(
            allBoards: widget.allBoards,
            orderedSelectedIds: _orderedSelectedIds,
            onSave: (newIds) {
              setState(() => _orderedSelectedIds = newIds);
              _savePrefs(newIds);
            },
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.appColors;

    if (!_prefsLoaded) {
      return const FavoriteBoardsSectionSkeleton();
    }

    final selectedBoards = widget.allBoards.resolveOrdered(_orderedSelectedIds);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        HomeSectionHeader(
          title: 'favorite_boards'.tr(),
          onExpand: widget.allBoards.isNotEmpty ? _openAllBoards : null,
        ),
        _buildBoardList(selectedBoards, colors, context),
      ],
    );
  }

  Widget _buildBoardList(
      List<FavoriteBoard> selectedBoards, AbstractThemeColors colors, BuildContext context) {
    if (selectedBoards.isEmpty) {
      return EmptyState(
        icon: Icons.view_list_rounded,
        title: 'select_boards_prompt'.tr(),
        action: widget.allBoards.isEmpty
            ? null
            : FilledButton(
                onPressed: _openAllBoards,
                style: FilledButton.styleFrom(backgroundColor: colors.activate),
                child: Text('select_boards'.tr()),
              ),
      );
    }
    // 기준 390px: 리스트 높이 120(0.308) — 가로 ListView.builder라 폭(w) 기준 사용
    final listHeight = ResponsiveSize(context).w(120);
    return SizedBox(
      height: listHeight,
      child: ListView.builder(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.symmetric(horizontal: 16),
        itemCount: selectedBoards.length,
        itemBuilder: (context, index) {
          final board = selectedBoards[index];
          return _BoardTile(board: board);
        },
      ),
    );
  }
}

class _BoardTile extends StatelessWidget {
  final FavoriteBoard board;

  const _BoardTile({required this.board});

  @override
  Widget build(BuildContext context) {
    final colors = context.appColors;
    // 기준 390px: 보드 카드 110(0.282) — 가로 ListView.builder라 폭(w) 기준 사용
    final cardSize = ResponsiveSize(context).w(110);
    return TapScale(
      onTap: () {
        // 화면 전환 애니메이션 도중 재탭으로 같은 화면이 중복 push되는 것을 방지
        if (ModalRoute.of(context)?.isCurrent != true) return;
        board.navigate(context);
      },
      child: Container(
        width: cardSize,
        height: cardSize,
        margin: const EdgeInsets.only(right: 12),
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(AppDimens.cardRadiusSmall),
          boxShadow: CardShadows.medium(colors),
        ),
        child: ClipRRect(
          borderRadius: BorderRadius.circular(AppDimens.cardRadiusSmall),
          child: Stack(
            fit: StackFit.expand,
            children: [
              ..._buildImageLayers(colors),
              _buildNameOverlay(context.isEnglish),
            ],
          ),
        ),
      ),
    );
  }

  List<Widget> _buildImageLayers(AbstractThemeColors colors) => [
        if (board.imageUrl != null && board.imageUrl!.isNotEmpty)
          CachedNetworkImage(
            imageUrl: board.imageUrl!,
            fit: BoxFit.cover,
            memCacheWidth: 220,
            fadeInDuration: AppDimens.animXFast,
            fadeOutDuration: AppDimens.animTapFeedback,
            placeholder: (_, _) => _buildPlaceholder(colors),
            errorWidget: (_, _, _) => _buildPlaceholder(colors),
          )
        else
          _buildPlaceholder(colors),
      ];

  Widget _buildNameOverlay(bool isEnglish) {
    return Positioned(
      bottom: 0,
      left: 0,
      right: 0,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 6),
        decoration: BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.bottomCenter,
            end: Alignment.topCenter,
            colors: [
              Colors.black.withValues(alpha: 0.82),
              Colors.black.withValues(alpha: 0.0),
            ],
          ),
        ),
        child: FittedBox(
          fit: BoxFit.scaleDown,
          child: Text(
            'favorite_board_name'.tr(args: [board.entityDisplayName(isEnglish)]),
            style: const TextStyle(
              color: Colors.white,
              fontSize: AppDimens.fontSizeXs,
              fontWeight: FontWeight.w700,
            ),
            maxLines: 1,
            textAlign: TextAlign.center,
          ),
        ),
      ),
    );
  }

  Widget _buildPlaceholder(AbstractThemeColors colors) {
    return Container(
      color: colors.surface,
      child: Icon(Icons.forum_rounded, color: colors.textSecondary, size: 36),
    );
  }
}
