import 'dart:math';

import 'json_reader.dart';
import 'timetable_entry.dart';

/// 자정을 넘기는 내 일정의 최대 길이. 종료가 시작보다 이른 입력은 자정을 넘긴 일정일
/// 수도, 실수(19:00~18:00)일 수도 있다 — 이보다 길면 실수로 본다.
const int _maxOvernightMinutes = 12 * 60;

/// 내 일정으로 저장할 수 있는 시간인지. 종료가 시작보다 이르면 다음 날 끝나는 것으로 본다.
bool isValidMyScheduleTime(String startTime, String endTime) {
  final duration = hhmmDurationMinutes(startTime, endTime);
  if (duration == 0) return false;
  return !endsNextDay(startTime, endTime) || duration <= _maxOvernightMinutes;
}

/// 자정을 넘겨 다음 날 끝나는지. 00:00에 끝나는 것도 포함한다.
bool endsNextDay(String startTime, String endTime) =>
    minutesInFestivalDay(endTime, 0) < minutesInFestivalDay(startTime, 0);

/// 내 일정에서 "다음 날 새벽"으로 보는 시간대의 끝(시).
const int _dawnEndHour = 6;

/// 내 일정의 시작 시각을 [range]의 "페스티벌 하루" 기준 분으로 환산한다.
///
/// 공식 항목([hourInFestivalDay])은 첫 공연과의 간격으로 다음 날인지 추정하지만, 내
/// 일정에는 "아침 6시 출발"처럼 공연과 무관한 시각도 들어온다. 그래서 새벽이거나 그리드가
/// 이미 다음 날 그 시각까지 이어질 때만 다음 날로 보고, 나머지는 당일로 둔다.
int myScheduleStartMinutes(String startTime, TimetableRange range) {
  final minutes = minutesInFestivalDay(startTime, 0);
  final hour = minutes ~/ 60;
  if (hour >= range.startHour) return minutes;
  final isDawn = hour < _dawnEndHour && range.startHour >= _dawnEndHour;
  final isInsideNextDay = hour + 24 < range.endHour;
  return isDawn || isInsideNextDay ? minutes + 24 * 60 : minutes;
}

/// 마지막 공연보다 늦게 끝나는 내 일정이 잘리지 않도록 그리드 끝을 늘린다.
/// 전체 화면은 스크롤 없이 높이에 맞춰 그리므로, 공연 카드가 지나치게 납작해지지 않게
/// 다음 날 새벽까지만 늘린다. 그리드에 없는 스테이지의 일정은 보이지 않으므로 뺀다.
TimetableRange extendRangeForMySchedule(
  TimetableRange range,
  List<MyTimetableEntry> entries,
) {
  const limit = 24 + _dawnEndHour;
  var endHour = range.endHour;
  for (final e in entries.where((e) => range.stages.contains(e.stageName))) {
    final endMinutes =
        myScheduleStartMinutes(e.startTime, range) + e.durationMinutes;
    endHour = max(endHour, min((endMinutes / 60).ceil(), limit));
  }
  return TimetableRange(
    filtered: range.filtered,
    stages: range.stages,
    startHour: range.startHour,
    endHour: endHour,
  );
}

class MyTimetableEntry {
  final String id;
  final String stageName;
  final String label;
  final String startTime;
  final String endTime;
  final int colorValue;

  MyTimetableEntry({
    required this.id,
    required this.stageName,
    required this.label,
    required this.startTime,
    required this.endTime,
    required this.colorValue,
  });

  int get durationMinutes => hhmmDurationMinutes(startTime, endTime);

  String get timeRange => formatTimeRange(startTime, endTime);

  MyTimetableEntry copyWith({
    String? stageName,
    String? label,
    String? startTime,
    String? endTime,
    int? colorValue,
  }) =>
      MyTimetableEntry(
        id: id,
        stageName: stageName ?? this.stageName,
        label: label ?? this.label,
        startTime: startTime ?? this.startTime,
        endTime: endTime ?? this.endTime,
        colorValue: colorValue ?? this.colorValue,
      );

  Map<String, dynamic> toJson() => {
        'id': id,
        'stageName': stageName,
        'label': label,
        'startTime': startTime,
        'endTime': endTime,
        'color': colorValue,
      };

  factory MyTimetableEntry.fromJson(Map<String, dynamic> j) => MyTimetableEntry(
        id: j.str('id'),
        stageName: j.str('stageName'),
        label: j.str('label'),
        startTime: j.str('startTime'),
        endTime: j.str('endTime'),
        colorValue: j.integer('color'),
      );
}
