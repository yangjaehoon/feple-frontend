import 'package:cached_network_image/cached_network_image.dart';

import 'package:card_swiper/card_swiper.dart';
import 'package:feple/common/common.dart';
import 'package:feple/common/constant/app_dimensions.dart';
import 'package:feple/common/widget/w_error_state.dart';
import 'package:feple/common/widget/w_skeleton_box.dart';
import 'package:feple/common/widget/w_surface_card.dart';
import 'package:feple/screen/main/tab/search/festival_information/f_festival_information.dart';
import 'package:feple/common/util/app_route.dart';
import 'package:feple/common/util/navigation_guard.dart';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../../../provider/festival_preview_provider.dart';
import '../../../../model/festival_preview.dart';

class FestivalListSwiperWidget extends StatefulWidget {
  const FestivalListSwiperWidget({super.key});

  @override
  State<FestivalListSwiperWidget> createState() =>
      _FestivalListSwiperWidgetState();
}

class _FestivalListSwiperWidgetState extends State<FestivalListSwiperWidget>
    with NavigationGuard {
  int _currentPage = 0;

  // 오류·빈 목록 안내 자리의 높이
  static const double _placeholderHeight = 160;

  void _onPageChanged(int newPage) {
    setState(() => _currentPage = newPage);
  }

  Widget _buildBlurBackground(
    AbstractThemeColors colors,
    String posterUrl,
    double swiperHeight,
  ) {
    // 100px ResizeImage는 늘릴 때 자연스럽게 흐려짐 — BackdropFilter GPU offscreen 불필요
    return ClipRect(
      child: SizedBox(
        height: swiperHeight,
        child: Stack(
          fit: StackFit.expand,
          children: [
            Image(
              image: ResizeImage(
                CachedNetworkImageProvider(posterUrl),
                width: 100,
              ),
              fit: BoxFit.cover,
            ),
            ColoredBox(color: colors.swiperOverlay.withValues(alpha: 0.55)),
          ],
        ),
      ),
    );
  }

  Widget _buildSwiperContent(
    AbstractThemeColors colors,
    List<FestivalPreview> items,
    double swiperHeight,
    double itemWidth,
    double itemHeight,
    double translateOffset,
  ) {
    return SizedBox(
      height: swiperHeight,
      child: Swiper(
        onIndexChanged: _onPageChanged,
        viewportFraction: 0.8,
        scale: 0.6,
        autoplay: true,
        duration: 300,
        itemCount: items.length,
        pagination: const SwiperPagination(
          margin: EdgeInsets.only(bottom: 0),
          builder: FractionPaginationBuilder(
            color: Colors.white54,
            activeColor: Colors.white,
            fontSize: AppDimens.fontSizeSm,
            activeFontSize: 15,
          ),
        ),
        itemBuilder: (BuildContext context, int index) {
          final item = items[index];
          return GestureDetector(
            onTap: () => guardedNavigate(() => Navigator.push(
              context,
              SlideRoute(
                builder: (context) => FestivalInformationFragment(
                  poster: item.toModel(),
                  heroTag: 'swiper_fp_${item.id}',
                ),
              ),
            )),
            child: Hero(
              tag: 'swiper_fp_${item.id}',
              child: Container(
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(AppDimens.cardRadius),
                  boxShadow: CardShadows.elevated(colors),
                ),
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(AppDimens.cardRadius),
                  child: CachedNetworkImage(
                    imageUrl: item.posterUrl,
                    memCacheWidth: 360,
                    fit: BoxFit.cover,
                    fadeInDuration: AppDimens.animXFast,
                    fadeOutDuration: AppDimens.animTapFeedback,
                    placeholder: (context, url) =>
                        const SkeletonBox(height: double.infinity),
                    errorWidget: (context, url, error) {
                      final colors = context.appColors;
                      return Container(
                        color: colors.surface,
                        child: Icon(
                          Icons.broken_image_rounded,
                          size: 36,
                          color: colors.textSecondary.withValues(alpha: 0.4),
                        ),
                      );
                    },
                  ),
                ),
              ),
            ),
          );
        },
        layout: SwiperLayout.CUSTOM,
        customLayoutOption: CustomLayoutOption(startIndex: -1, stateCount: 3)
          ..addRotate([-45.0 / 180, 0.0, 45.0 / 180])
          ..addTranslate([
            Offset(-translateOffset, -20.0),
            const Offset(0.0, 0.0),
            Offset(translateOffset, -20.0),
          ]),
        itemWidth: itemWidth,
        itemHeight: itemHeight,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final isLoadingEmpty = context.select<FestivalPreviewProvider, bool>(
      (p) => p.isLoading && p.items.isEmpty,
    );
    final isErrorEmpty = context.select<FestivalPreviewProvider, bool>(
      (p) => p.error != null && p.items.isEmpty,
    );
    final allItems = context
        .select<FestivalPreviewProvider, List<FestivalPreview>>((p) => p.items);
    final hasMore = context.select<FestivalPreviewProvider, bool>((p) => p.hasMore);
    final loadMoreError =
        context.select<FestivalPreviewProvider, Object?>((p) => p.loadMoreError);
    final canAutoLoadMore =
        context.select<FestivalPreviewProvider, bool>((p) => p.canAutoLoadMore);
    final colors = context.appColors;

    if (isLoadingEmpty) return _buildSkeleton(context);
    if (isErrorEmpty) {
      final provider = context.read<FestivalPreviewProvider>();
      return _buildError(provider.error!, onRetry: provider.refresh);
    }

    final items = allItems.where((f) => !f.isEnded).toList();
    if (items.isEmpty) {
      // 지금까지 불러온 페이지가 전부 종료된 축제뿐이어도, 서버에 더 있으면(hasMore) 이어서
      // 가져온다 — 그렇지 않으면 정렬이 조금만 어긋나도 캐러셀이 통째로 비어 보일 수 있다.
      if (hasMore) {
        if (loadMoreError != null) {
          return _buildError(
            loadMoreError,
            onRetry: context.read<FestivalPreviewProvider>().fetchNext,
          );
        }
        if (canAutoLoadMore) _loadMoreAfterFrame();
        return _buildSkeleton(context);
      }
      return _buildEmpty(colors);
    }

    final size = MediaQuery.sizeOf(context);
    final (:swiperHeight, :itemWidth, :itemHeight) = _swiperSizes(size);
    // 카드 옆에 숨은 카드 위치: 화면 너비만큼 밀어냄
    final translateOffset = size.width * 0.95;

    final safeCurrentPage = _currentPage.clamp(0, items.length - 1);

    return Stack(
      clipBehavior: Clip.none,
      children: [
        _buildBlurBackground(
          colors,
          items[safeCurrentPage].posterUrl,
          swiperHeight,
        ),
        _buildSwiperContent(
          colors,
          items,
          swiperHeight,
          itemWidth,
          itemHeight,
          translateOffset,
        ),
      ],
    );
  }

  // 화면 높이의 39% — iPhone SE(667px)→260, 기준(844px)→330, Pro Max(932px)→364
  ({double swiperHeight, double itemWidth, double itemHeight}) _swiperSizes(Size size) {
    final swiperHeight = size.height * 0.39;
    return (
      swiperHeight: swiperHeight,
      itemWidth: size.width * 0.46,
      itemHeight: swiperHeight * 0.818,
    );
  }

  Widget _buildSkeleton(BuildContext context) {
    final size = MediaQuery.sizeOf(context);
    final (:swiperHeight, :itemWidth, :itemHeight) = _swiperSizes(size);
    return SizedBox(
      height: swiperHeight,
      child: Stack(
        children: [
          SkeletonBox(height: swiperHeight, borderRadius: BorderRadius.zero),
          Center(
            child: SkeletonBox(
              width: itemWidth,
              height: itemHeight,
              borderRadius: BorderRadius.circular(AppDimens.cardRadius),
            ),
          ),
          Positioned(
            bottom: 12,
            left: 0,
            right: 0,
            child: Center(
              child: SkeletonBox(
                width: 48,
                height: 14,
                borderRadius: BorderRadius.circular(AppDimens.radiusSmall),
              ),
            ),
          ),
        ],
      ),
    );
  }

  void _loadMoreAfterFrame() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      final provider = context.read<FestivalPreviewProvider>();
      if (provider.canAutoLoadMore) provider.fetchNext();
    });
  }

  Widget _buildError(Object error, {required VoidCallback onRetry}) {
    // 고정 높이로 감싸면 다시 시도 버튼이 잘려 안 보인다 — 최소 높이만 둔다
    return ConstrainedBox(
      constraints: const BoxConstraints(minHeight: _placeholderHeight),
      child: ErrorState.network(error, onRetry: onRetry),
    );
  }

  Widget _buildEmpty(AbstractThemeColors colors) {
    return Container(
      height: _placeholderHeight,
      alignment: Alignment.center,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(
            Icons.festival_rounded,
            size: 40,
            color: colors.textSecondary.withValues(alpha: 0.3),
          ),
          const SizedBox(height: AppDimens.space10),
          Text(
            'no_upcoming_festivals'.tr(),
            style: TextStyle(
              fontSize: AppDimens.fontSizeMd,
              color: colors.textSecondary.withValues(alpha: 0.6),
            ),
          ),
        ],
      ),
    );
  }
}
