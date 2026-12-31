import 'package:feple/common/constant/timetable_colors.dart';
import 'package:feple/model/timetable_entry.dart';
import 'package:flutter/widgets.dart';

import 'timetable_style.dart';

/// 카드 한 장을 그리는 데 필요한 값.
typedef TimetableCardSpec = ({
  TimetableEntry entry,
  Color color,
  bool followed,
  double height,
});

/// 공식 라인업 카드를 그리드의 어느 열·높이에 놓을지 계산한다. 작은 그리드와 전체 화면
/// 그리드가 카드 모양은 다르게 그리지만 놓는 위치는 같다.
class TimetableCardLayout {
  const TimetableCardLayout({
    required this.stages,
    required this.followedNames,
    required this.startHour,
    required this.stageW,
    required this.topPad,
    required this.pxPerMin,
  });

  static const double _insetX = 3;
  static const double _insetY = 2;
  static const double _minCardH = 4;

  final List<String> stages;
  final Set<String> followedNames;
  final int startHour;
  final double stageW;
  final double topPad;
  final double pxPerMin;

  List<Widget> place(
    List<TimetableEntry> entries,
    Widget Function(TimetableCardSpec card) buildCard,
  ) =>
      [
        for (final entry in entries)
          for (final column in _columnsOf(entry))
            _positioned(entry, column, buildCard),
      ];

  /// 운영 항목은 모든 열에, 공연은 자기 스테이지 열에만 놓는다.
  Iterable<int> _columnsOf(TimetableEntry entry) {
    if (entry.isOps) return Iterable.generate(opsColumnCount(stages));
    final column = stages.indexOf(entry.stageName);
    return column < 0 ? const [] : [column];
  }

  Widget _positioned(
    TimetableEntry entry,
    int column,
    Widget Function(TimetableCardSpec card) buildCard,
  ) {
    // 자정을 넘기는 공연은 endTime이 startTime보다 작으므로, 이미 보정된
    // durationMinutes로 높이를 구한다
    final height = (entry.durationMinutes * pxPerMin - _insetY * 2)
        .clamp(_minCardH, double.infinity);
    return Positioned(
      left: column * stageW + _insetX,
      top: topPad +
          timetableMinutesToY(entry.startTime, startHour, pxPerMin) +
          _insetY,
      width: stageW - _insetX * 2,
      height: height,
      child: buildCard((
        entry: entry,
        color: entry.isOps
            ? kOpsColor
            : timetableStageColor(entry.stageName, stages),
        followed: !entry.isOps && entry.isFollowedBy(followedNames),
        height: height,
      )),
    );
  }
}
