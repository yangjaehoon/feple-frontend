import 'dart:math';

import 'package:feple/common/common.dart';
import 'package:feple/common/constant/app_dimensions.dart';
import 'package:feple/common/constant/timetable_colors.dart';
import 'package:feple/common/data/preference/prefs.dart';
import 'package:feple/common/dart/extension/time_of_day_extension.dart';
import 'package:feple/model/timetable_entry.dart';
import 'package:feple/screen/main/tab/search/festival_information/timetable_style.dart';
import 'package:feple/screen/main/tab/search/festival_information/w_timetable_stage_cell.dart';
import 'package:feple/model/my_timetable_entry.dart';
import 'package:flutter/material.dart';

class TimetableFullscreenGrid extends StatefulWidget {
  final TimetableRange range;
  final List<MyTimetableEntry> userEntries;
  final Set<String> followedNames;
  final String? selectedDate;
  final void Function(String stage, String startTime) onTapGrid;
  final void Function(MyTimetableEntry entry) onTapMyTimetableEntry;

  const TimetableFullscreenGrid({
    super.key,
    required this.range,
    required this.userEntries,
    required this.followedNames,
    required this.selectedDate,
    required this.onTapGrid,
    required this.onTapMyTimetableEntry,
  });

  @override
  State<TimetableFullscreenGrid> createState() => _TimetableFullscreenGridState();
}

class _TimetableFullscreenGridState extends State<TimetableFullscreenGrid> {
  static const double _topPad = 16.0;
  static const double _bottomPad = 16.0;
  static const double _timeColW = 48.0;
  static const double _stageHeaderH = 28.0;

  TimetableRange get _range => widget.range;
  List<String> get _stages => _range.stages;
  int get _startHour => _range.startHour;
  int get _endHour => _range.endHour;

  Offset? _tapPos;

  double _toY(String time, double pxPerMin) => timetableMinutesToY(time, _startHour, pxPerMin);

  Color _stageColor(String stage) => timetableStageColor(stage, _stages);

  // "페스티벌 하루" 기준 분(0시가 아니라 startHour 이후로 이어짐) — 자정 넘김
  // 항목이 겹침 판정에서 어긋나지 않도록 _toY와 같은 환산을 쓴다.
  int _minutesOf(String time) => minutesInFestivalDay(time, _startHour);

  // 선택된 날짜 탭이 지금 진행 중이고 현재 시각이 그리드 범위 안에 있을 때만
  // "지금" 라인 위치를 계산 — 타이머로 갱신하지 않고 build 시점 값만 사용
  // (화면을 오래 띄워두고 지켜보는 사용성이 아니라서 dispose 관리 부담을
  // 늘리지 않는 쪽을 택함)
  double? _currentTimeTop(double pxPerMin) {
    if (!Prefs.showCurrentTimeLine.get()) return null;
    final now = DateTime.now();
    final nowHour = hourInFestivalDay(now.hour, _startHour);
    // 오늘 날짜 탭이거나, (그리드가 자정을 넘겨 이어지고 지금이 그 새벽 시간대라)
    // 어제 날짜 탭이 아직 진행 중인 경우.
    final matchesToday = widget.selectedDate == now.toYMD;
    final matchesYesterdayStillRunning = _endHour > 24 &&
        nowHour >= 24 &&
        widget.selectedDate ==
            now.subtract(const Duration(days: 1)).toYMD;
    if (!matchesToday && !matchesYesterdayStillRunning) return null;
    final nowMinutes = nowHour * 60 + now.minute;
    final startMinutes = _startHour * 60;
    final endMinutes = _endHour * 60;
    if (nowMinutes < startMinutes || nowMinutes > endMinutes) return null;
    return _topPad + (nowMinutes - startMinutes) * pxPerMin;
  }

  // 내 일정 카드가 같은 스테이지·시간대의 공식 라인업 카드를 가리지 않도록,
  // 겹치는 경우에만 칸 오른쪽 절반으로 좁혀서 둘 다 보이게 함
  bool _overlapsOfficial(MyTimetableEntry entry) {
    // 종료 시각은 시작 + 소요 시간으로 구한다(자정 넘김 시 endTime을 그대로
    // 환산하면 시작보다 작아져 구간이 뒤집히므로).
    final start = myScheduleStartMinutes(entry.startTime, _range);
    final end = start + entry.durationMinutes;
    return _range.filtered.any((official) {
      if (!official.isOps && official.stageName != entry.stageName) return false;
      final officialStart = _minutesOf(official.startTime);
      final officialEnd = officialStart + official.durationMinutes;
      return start < officialEnd && officialStart < end;
    });
  }

  void _handleTap(double pxPerMin, double stageW) {
    // 공연 없이 운영 항목만 있는 날은 일정을 넣을 스테이지가 없다
    if (_tapPos == null || _stages.isEmpty) return;
    final pos = _tapPos!;
    _tapPos = null;

    final totalMins = (_endHour - _startHour) * 60;
    final rawMins = ((pos.dy - _topPad) / pxPerMin).round();
    final clampedMins = rawMins.clamp(0, totalMins);
    // 자정 넘김 그리드에선 startHour + offset이 24를 넘을 수 있으므로 24로 나눔
    // (예: startHour 18 + 9h = 27시 → 03:00).
    final hour = (_startHour + (clampedMins ~/ 60)) % 24;
    // 그리드 눈금이 10분 단위로 그려지므로 탭 위치도 10분 단위로 스냅 —
    // 눈금 간격을 바꾸면 이 값도 함께 바꿀 것
    final minute = (clampedMins % 60 ~/ 10) * 10;
    final timeStr = TimeOfDay(hour: hour, minute: minute).toHHmm;

    final stageIndex = (pos.dx / stageW).floor().clamp(0, _stages.length - 1);
    widget.onTapGrid(_stages[stageIndex], timeStr);
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.appColors;
    return clampTimetableTextScale(
      context,
      child: LayoutBuilder(builder: (_, constraints) {
        final gridH = constraints.maxHeight - _stageHeaderH;
        final totalMins = (_endHour - _startHour) * 60;
        final pxPerMin = (gridH - _topPad - _bottomPad) / totalMins.clamp(1, 99999);
        final stageW = _stages.isEmpty
            ? constraints.maxWidth - _timeColW
            : (constraints.maxWidth - _timeColW) / _stages.length;

        return Column(
          children: [
            _buildStageHeader(stageW),
            SizedBox(
              height: gridH,
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  _buildTimeColumn(gridH, pxPerMin, colors),
                  _buildGridContent(gridH, pxPerMin, stageW, colors),
                ],
              ),
            ),
          ],
        );
      }),
    );
  }

  Widget _buildStageHeader(double stageW) {
    return SizedBox(
      height: _stageHeaderH,
      child: Row(
        children: [
          TimetableCornerCell(width: _timeColW),
          ..._stages.map((stage) => TimetableStageCell(
                stage: stage,
                color: _stageColor(stage),
                width: stageW,
              )),
        ],
      ),
    );
  }

  Widget _buildTimeColumn(double gridH, double pxPerMin, AbstractThemeColors colors) {
    return SizedBox(
      width: _timeColW,
      height: gridH,
      child: Stack(
        clipBehavior: Clip.none,
        children: List.generate(_endHour - _startHour + 1, (i) {
          final hour = _startHour + i;
          return Positioned(
            top: _topPad + i * 60.0 * pxPerMin - 8,
            left: 0,
            right: 0,
            child: Text(
              TimeOfDay(hour: hour, minute: 0).toHHmm,
              textAlign: TextAlign.center,
              style: TextStyle(
                  fontSize: AppDimens.fontSizeTiny,
                  fontWeight: FontWeight.w600,
                  color: colors.textSecondary),
            ),
          );
        }),
      ),
    );
  }

  Widget _buildGridContent(
      double gridH, double pxPerMin, double stageW, AbstractThemeColors colors) {
    final currentTimeTop = _currentTimeTop(pxPerMin);
    return SizedBox(
      width: opsColumnCount(_stages) * stageW,
      height: gridH,
      child: GestureDetector(
        // 기본값(deferToChild)이면 카드와 눈금선 위에서만 탭이 잡혀 빈 칸을 누를 수 없다
        behavior: HitTestBehavior.opaque,
        onTapDown: (d) => _tapPos = d.localPosition,
        onTap: () => _handleTap(pxPerMin, stageW),
        child: Stack(
          clipBehavior: Clip.hardEdge,
          children: [
            ..._buildStageDividers(stageW, colors),
            ..._buildHourLines(pxPerMin, colors),
            ..._buildOfficialEntries(pxPerMin, stageW),
            ..._buildUserEntries(pxPerMin, stageW),
            if (currentTimeTop != null) _buildCurrentTimeLine(currentTimeTop),
          ],
        ),
      ),
    );
  }

  List<Widget> _buildStageDividers(double stageW, AbstractThemeColors colors) {
    return List.generate(
      _stages.length,
      (i) => Positioned(
        left: (i + 1) * stageW - 0.5,
        top: 0,
        bottom: 0,
        width: 0.5,
        child: Container(color: colors.listDivider),
      ),
    );
  }

  List<Widget> _buildHourLines(double pxPerMin, AbstractThemeColors colors) {
    return List.generate(
      (_endHour - _startHour) * 6 + 1,
      (i) {
        final mins = i * 10;
        final isHour = mins % 60 == 0;
        final isHalf = mins % 30 == 0;
        return Positioned(
          top: _topPad + mins * pxPerMin,
          left: 0,
          right: 0,
          height: 0.5,
          child: Container(
            color: isHour
                ? colors.listDivider.withValues(alpha: 0.9)
                : isHalf
                    ? colors.listDivider.withValues(alpha: 0.5)
                    : colors.listDivider.withValues(alpha: 0.2),
          ),
        );
      },
    );
  }

  List<Widget> _buildOfficialEntries(double pxPerMin, double stageW) {
    return _range.filtered.expand<Widget>((entry) {
      final rawTop = _toY(entry.startTime, pxPerMin);
      // 자정을 넘기는 공연은 _toY 차이가 음수가 될 수 있으므로
      // 랩어라운드를 이미 보정한 durationMinutes로 계산
      final cardH = entry.durationMinutes * pxPerMin;
      final clampedH = (cardH - 4).clamp(4.0, double.infinity);
      if (entry.isOps) {
        final columnCount = opsColumnCount(_stages);
        return List.generate(columnCount, (i) {
          final rect = timetableCardRect(
            columnIndex: i,
            stageW: stageW,
            topPad: _topPad,
            rawTop: rawTop,
            height: clampedH,
          );
          return Positioned(
            left: rect.left,
            top: rect.top,
            width: rect.width,
            height: rect.height,
            child: _OfficialCard(
              entry: entry,
              color: kOpsColor,
              followed: false,
              cardH: cardH - 4,
            ),
          );
        });
      }
      final stageIndex = _stages.indexOf(entry.stageName);
      if (stageIndex < 0) return const <Widget>[];
      final rect = timetableCardRect(
        columnIndex: stageIndex,
        stageW: stageW,
        topPad: _topPad,
        rawTop: rawTop,
        height: clampedH,
      );
      return [Positioned(
        left: rect.left,
        top: rect.top,
        width: rect.width,
        height: rect.height,
        child: _OfficialCard(
          entry: entry,
          color: _stageColor(entry.stageName),
          followed: entry.isFollowedBy(widget.followedNames),
          cardH: cardH - 4,
        ),
      )];
    }).toList();
  }

  List<Widget> _buildUserEntries(double pxPerMin, double stageW) {
    return widget.userEntries.map((entry) {
      final stageIndex = _stages.indexOf(entry.stageName);
      if (stageIndex < 0) return const SizedBox.shrink();
      // 종료는 시작 + 소요 시간으로 구한다(자정을 넘기면 endTime이 시작보다 작다).
      // 그리드 시작보다 이른 일정은 상단에 고정하고 그 앞부분은 높이에서 뺀다.
      final startMinutes =
          myScheduleStartMinutes(entry.startTime, _range) - _startHour * 60;
      final rawTop = max(0, startMinutes) * pxPerMin;
      final cardH =
          (startMinutes + entry.durationMinutes) * pxPerMin - rawTop;
      final colLeft = stageIndex * stageW;
      final overlaps = _overlapsOfficial(entry);
      final left = overlaps ? colLeft + stageW * 0.55 : colLeft + 3;
      final width = overlaps ? stageW * 0.45 - 3 : stageW - 6;
      return Positioned(
        left: left,
        top: _topPad + rawTop + 2,
        width: width,
        height: (cardH - 4).clamp(4.0, double.infinity),
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: () => widget.onTapMyTimetableEntry(entry),
          child: _UserCard(entry: entry, cardH: cardH - 4),
        ),
      );
    }).toList();
  }

  Widget _buildCurrentTimeLine(double top) {
    return Positioned(
      left: 0,
      right: 0,
      top: top - 4,
      child: IgnorePointer(child: _CurrentTimeLine()),
    );
  }
}

/// 현재 글자 확대 배율 — 카드 높이가 고정이라 줄 수를 정할 때 함께 계산한다.
double _textScaleOf(BuildContext context) =>
    MediaQuery.textScalerOf(context).scale(10) / 10;

class _OfficialCard extends StatelessWidget {
  /// 시각·소요 시간을 빼고도 이름이 들어갈 만큼 넓은 칸의 최소 폭(좌우 여백 제외).
  static const double _oneLineMinWidth = 145;
  static const double _lineHeight = 1.25;
  static const double _subFontRatio = 9 / 11;

  final TimetableEntry entry;
  final Color color;
  final bool followed;
  final double cardH;

  const _OfficialCard({
    required this.entry,
    required this.color,
    required this.followed,
    required this.cardH,
  });

  @override
  Widget build(BuildContext context) {
    // border(1.5×2=3px) reduces content height for non-followed cards; no vertical padding
    final availH = (cardH - (followed ? 0.0 : 3.0)).clamp(0.0, double.infinity);
    final textScale = _textScaleOf(context);
    // fontSize × lineHeight × 글자 확대 배율이 availH 안에 들어와야 한다
    final nameFontSize = (availH / (_lineHeight * textScale)).clamp(0.0, 11.0);

    final nameColor = followed ? Colors.white : color;
    final subColor = followed ? Colors.white70 : color.withValues(alpha: 0.7);

    return Container(
      clipBehavior: Clip.hardEdge,
      decoration: BoxDecoration(
        color: followed ? color.withValues(alpha: 0.88) : Colors.transparent,
        borderRadius: BorderRadius.circular(AppDimens.radiusSmall),
        border: followed
            ? null
            : Border.all(color: color.withValues(alpha: 0.6), width: 1.5),
        boxShadow: followed
            ? [BoxShadow(color: color.withValues(alpha: 0.3), blurRadius: 4, offset: const Offset(0, 2))]
            : null,
      ),
      padding: const EdgeInsets.symmetric(horizontal: 6),
      child: nameFontSize < 5.0
          ? const SizedBox.shrink()
          : LayoutBuilder(
              builder: (context, constraints) =>
                  constraints.maxWidth >= _oneLineMinWidth * textScale
                      ? _buildOneLine(context, availH, nameFontSize, nameColor, subColor)
                      : _buildNameFirst(context, availH, nameFontSize, nameColor, subColor),
            ),
    );
  }

  /// 시각 · 이름 · 소요 시간을 한 줄에 — 칸이 넓을 때.
  Widget _buildOneLine(BuildContext context, double availH, double nameFontSize,
      Color nameColor, Color subColor) {
    final subFontSize = nameFontSize * _subFontRatio;
    final gap = SizedBox(width: nameFontSize > 8 ? 4 : 2);
    return Column(
      mainAxisAlignment: MainAxisAlignment.center,
      children: [
        Row(
          children: [
            _buildSubText(entry.timeRange, subFontSize, subColor),
            gap,
            Expanded(child: _buildName(context, nameFontSize, nameColor)),
            gap,
            _buildSubText('duration_minutes'.tr(args: ['${entry.durationMinutes}']),
                subFontSize, subColor),
          ],
        ),
        if (entry.memberArtistNames.isNotEmpty &&
            availH > (nameFontSize * _lineHeight + 10) * _textScaleOf(context))
          _buildMemberNames(context, subFontSize, subColor),
      ],
    );
  }

  /// 칸이 좁으면 한 줄에 다 넣을 때 이름 자리가 없어진다 — 이름 아래에 시각을 두고,
  /// 두 줄이 안 들어가는 짧은 공연은 시작 시각만 이름 앞에 적는다.
  Widget _buildNameFirst(BuildContext context, double availH, double nameFontSize,
      Color nameColor, Color subColor) {
    final subFontSize = nameFontSize * _subFontRatio;
    final textScale = _textScaleOf(context);
    final twoLinesH = (nameFontSize + subFontSize) * _lineHeight * textScale;
    if (availH < twoLinesH) {
      return Center(
        child: Row(
          children: [
            _buildSubText(entry.startTime, subFontSize, subColor),
            const SizedBox(width: 3),
            Expanded(child: _buildName(context, nameFontSize, nameColor)),
          ],
        ),
      );
    }
    return Column(
      mainAxisAlignment: MainAxisAlignment.center,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _buildName(context, nameFontSize, nameColor),
        _buildSubText(entry.timeRange, subFontSize, subColor),
        if (entry.memberArtistNames.isNotEmpty && availH > twoLinesH + 10 * textScale)
          _buildMemberNames(context, subFontSize, subColor),
      ],
    );
  }

  Widget _buildName(BuildContext context, double fontSize, Color color) => Text(
        entry.displayName(context.isEnglish),
        textAlign: TextAlign.center,
        style: TextStyle(
          color: color,
          fontSize: fontSize,
          fontWeight: FontWeight.w700,
          height: _lineHeight,
        ),
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
      );

  Widget _buildSubText(String text, double fontSize, Color color) => Text(
        text,
        textAlign: TextAlign.center,
        style: TextStyle(color: color, fontSize: fontSize, height: _lineHeight),
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
      );

  Widget _buildMemberNames(BuildContext context, double subFontSize, Color color) =>
      Text(
        entry.memberDisplayNames(context.isEnglish).join(' · '),
        textAlign: TextAlign.center,
        style: TextStyle(color: color, fontSize: subFontSize * 0.9, height: 1.2),
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
      );
}

class _UserCard extends StatelessWidget {
  // 이름(11 × 1.2)과 시각(10 × 1.3) 두 줄이 들어가는 최소 높이
  static const double _twoLinesMinH = 27;
  static const double _paddingV = 4;

  final MyTimetableEntry entry;
  final double cardH;

  const _UserCard({required this.entry, required this.cardH});

  @override
  Widget build(BuildContext context) {
    final twoLinesH = _twoLinesMinH * _textScaleOf(context);
    return Container(
      clipBehavior: Clip.hardEdge,
      decoration: BoxDecoration(
        color: Color(entry.colorValue).withValues(alpha: 0.88),
        borderRadius: BorderRadius.circular(AppDimens.radiusSmall),
        boxShadow: [
          BoxShadow(color: Color(entry.colorValue).withValues(alpha: 0.4), blurRadius: 4, offset: const Offset(0, 2)),
        ],
      ),
      padding: EdgeInsets.symmetric(
        horizontal: 6,
        vertical: cardH >= twoLinesH + _paddingV * 2 ? _paddingV : 0,
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  entry.label,
                  style: const TextStyle(
                      color: Colors.white, fontSize: AppDimens.fontSizeXxs, fontWeight: FontWeight.w700, height: 1.2),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
                if (cardH >= twoLinesH)
                  Text(
                    entry.timeRange,
                    style: const TextStyle(color: Colors.white70, fontSize: AppDimens.fontSizeMini, height: 1.3),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
              ],
            ),
          ),
          Icon(Icons.edit_rounded, size: 10, color: Colors.white.withValues(alpha: 0.8)),
        ],
      ),
    );
  }
}

/// 오늘 날짜 탭에서 현재 시각 위치에 그리는 안내선 (구글 캘린더의 "지금" 라인과 동일한 패턴)
class _CurrentTimeLine extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.center,
      children: [
        Container(width: 8, height: 8, decoration: const BoxDecoration(color: Colors.red, shape: BoxShape.circle)),
        Expanded(child: Container(height: 1.5, color: Colors.red)),
      ],
    );
  }
}
