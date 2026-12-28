import 'package:feple/common/common.dart';
import 'package:feple/common/widget/w_app_network_image.dart';
import 'package:feple/common/widget/w_day_badge.dart';
import 'package:feple/common/widget/w_surface_card.dart';
import 'package:feple/common/constant/app_dimensions.dart';
import 'package:feple/common/util/responsive_size.dart';
import 'package:flutter/material.dart';

import 'package:feple/screen/main/tab/search/festival_information/festival_poster_style.dart';
import 'package:feple/model/festival_preview.dart';

/// 카드에 노출할 장르 태그 최대 개수 — 카드가 작아 3개 이상이면 줄바꿈으로 높이가 넘칠 수 있음.
const int _maxGenreTags = 2;

/// 제목 최대 줄 수 — 긴 페스티벌 이름이 1줄에서 잘려 구분이 안 되는 문제로 2줄까지 허용.
const int _titleMaxLines = 2;

class FestivalPreviewCard extends StatelessWidget {
  final FestivalPreview festival;
  final String? heroTag;

  const FestivalPreviewCard({super.key, required this.festival, this.heroTag});

  /// 기준 390px: 카드 높이 140, 포스터 높이 120. 로딩 스켈레톤이 같은 값을 써야
  /// 전환 시 높이가 튀지 않으므로 static으로 노출한다. MediaQuery 폭에 직접
  /// 비례시키지 않는 이유는 ResponsiveSize의 대화면 상한 클램프를 그대로 따르기 위함.
  static double cardHeightOf(BuildContext context) =>
      ResponsiveSize(context).w(140);
  static double posterHeightOf(BuildContext context) =>
      ResponsiveSize(context).w(120);

  /// 포스터 가로세로 비율(2:3) — 너비는 높이로부터 계산된다.
  static const double posterAspectRatio = 2 / 3;

  @override
  Widget build(BuildContext context) {
    final colors = context.appColors;
    final cardHeight = cardHeightOf(context);
    final posterHeight = posterHeightOf(context);

    // 높이를 고정하지 않고 최소값으로만 둔다 — 제목이 2줄이거나 시스템 글자 크기를
    // 키우면 정보 영역이 카드 기본 높이를 넘길 수 있어, 넘칠 때는 카드가 늘어나게 한다.
    // 기본 글자 크기에서는 내용이 cardHeight 안에 들어가 스켈레톤과 높이가 같다.
    // 포스터(높이+상하 margin = cardHeight)와 정보 영역 모두 위에서부터 배치한다.
    return SurfaceCard(
      child: ConstrainedBox(
        constraints: BoxConstraints(minHeight: cardHeight),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            _buildPoster(posterHeight),
            Expanded(child: _buildInfo(colors, context.isEnglish)),
          ],
        ),
      ),
    );
  }

  Widget _buildPoster(double posterHeight) {
    final posterWidth = posterHeight * posterAspectRatio;
    final inner = ClipRRect(
      borderRadius: BorderRadius.circular(AppDimens.cardRadiusTiny),
      child: AspectRatio(
        aspectRatio: posterAspectRatio,
        child: Stack(
          fit: StackFit.expand,
          children: [
            AppNetworkImage(
              imageUrl: festival.posterUrl,
              fit: BoxFit.cover,
              width: posterWidth,
              excludeFromSemantics: true,
            ),
            if (festival.isEnded) ...[
              Container(color: Colors.black.withValues(alpha: 0.5)),
              Center(
                child: Text(
                  'status_ended'.tr(),
                  style: const TextStyle(
                    color: Colors.white,
                    fontSize: AppDimens.fontSizeSm,
                    fontWeight: FontWeight.w700,
                    letterSpacing: 1,
                  ),
                ),
              ),
            ],
            if (!festival.isEnded && festival.dDaysUntil != null)
              Positioned(
                top: 6,
                left: 6,
                child: DayBadge(dDays: festival.dDaysUntil!),
              ),
          ],
        ),
      ),
    );

    return Container(
      height: posterHeight,
      margin: const EdgeInsets.all(10),
      child: heroTag != null ? Hero(tag: heroTag!, child: inner) : inner,
    );
  }

  Widget _buildInfo(AbstractThemeColors colors, bool isEnglish) {
    final genreLabels = _genreLabels();
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            festival.displayTitle(isEnglish),
            style: TextStyle(
              fontWeight: FontWeight.w800,
              fontSize: AppDimens.fontSizeXl,
              color: colors.textTitle,
              letterSpacing: -0.3,
            ),
            maxLines: _titleMaxLines,
            overflow: TextOverflow.ellipsis,
          ),
          const SizedBox(height: AppDimens.space6),
          Row(
            children: [
              Icon(Icons.location_on_rounded, color: colors.activate, size: 14),
              const SizedBox(width: AppDimens.space4),
              Expanded(
                child: Text(
                  festival.location,
                  style: TextStyle(
                    fontSize: AppDimens.fontSizeXs,
                    color: colors.textSecondary,
                    fontWeight: FontWeight.w500,
                  ),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
            ],
          ),
          const SizedBox(height: AppDimens.space4),
          Row(
            children: [
              Icon(Icons.calendar_today_rounded, color: colors.activate, size: 14),
              const SizedBox(width: AppDimens.space4),
              // 장소 줄과 같이 남은 폭 안에서 말줄임 — 큰 글자 배율에서 가로로 넘치지 않게
              Expanded(
                child: Text(
                  festival.startDate,
                  style: TextStyle(
                    fontSize: AppDimens.fontSizeXs,
                    color: colors.textSecondary,
                    fontWeight: FontWeight.w500,
                  ),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
            ],
          ),
          if (genreLabels.isNotEmpty || festival.attendingCount > 0) ...[
            const SizedBox(height: AppDimens.space6),
            _buildTagsRow(colors, genreLabels),
          ],
        ],
      ),
    );
  }

  // 매핑 안 되는 장르 코드는 여기서 걸러지므로, 위 _buildInfo의 표시 여부 가드도
  // 이 필터링된 라벨 목록을 그대로 써야 한다 — 원본 genres 리스트 기준으로 판단하면
  // 전부 매핑 실패한 코드만 있을 때 빈 줄바꿈 영역만 그려지는 죽은 공간이 생긴다.
  List<String> _genreLabels() => festival.genres
      .map(genreI18nKey)
      .whereType<String>()
      .take(_maxGenreTags)
      .map((key) => key.tr())
      .toList();

  // 장르 태그 묶음과 참석 인원을 Row로 나란히 두면 참석 인원이 먼저 폭을 차지해, 남은
  // 좁은 폭에 갇힌 태그가 글자 단위로 세로 줄바꿈되고(영어 "999 going"은 기본 글자 크기의
  // 360dp 폭에서도 발생) 큰 글자 배율에서는 가로로도 넘쳤다. Wrap으로 바꿔 한 줄에 들어가면
  // 기존처럼 태그는 왼쪽·참석 인원은 오른쪽 끝(spaceBetween)에 두고, 모자라면 참석 인원만
  // 다음 줄로 내린다. 태그 묶음은 항상 전체 폭을 받는다.
  // spaceBetween이 남는 폭을 나누려면 Wrap이 내용 폭으로 줄어들지 않고 전체 폭을 차지해야 한다.
  Widget _buildTagsRow(AbstractThemeColors colors, List<String> genreLabels) {
    return SizedBox(
      width: double.infinity,
      child: Wrap(
        alignment: WrapAlignment.spaceBetween,
        crossAxisAlignment: WrapCrossAlignment.center,
        spacing: AppDimens.space8,
        runSpacing: AppDimens.space4,
        children: [
          if (genreLabels.isNotEmpty) _buildGenreTags(colors, genreLabels),
          if (festival.attendingCount > 0) _buildAttendingCount(colors),
        ],
      ),
    );
  }

  Widget _buildAttendingCount(AbstractThemeColors colors) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Icon(Icons.people_outline_rounded, color: colors.activate, size: 14),
        const SizedBox(width: AppDimens.space4),
        // 한 줄을 통째로 써도 모자라는 극단적인 경우에만 말줄임
        Flexible(
          child: Text(
            'attending_count_short'.tr(args: ['${festival.attendingCount}']),
            style: TextStyle(
              fontSize: AppDimens.fontSizeXs,
              color: colors.textSecondary,
              fontWeight: FontWeight.w500,
            ),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
          ),
        ),
      ],
    );
  }

  Widget _buildGenreTags(AbstractThemeColors colors, List<String> labels) {
    return Wrap(
      spacing: 6,
      runSpacing: 4,
      children: labels.map((label) => _GenreTag(label: label, color: colors.activate)).toList(),
    );
  }
}

class _GenreTag extends StatelessWidget {
  final String label;
  final Color color;

  const _GenreTag({required this.label, required this.color});

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(AppDimens.radiusBadge),
      ),
      child: Text(
        label,
        style: TextStyle(
          fontSize: AppDimens.fontSizeXxs,
          fontWeight: FontWeight.w600,
          color: color,
        ),
      ),
    );
  }
}
