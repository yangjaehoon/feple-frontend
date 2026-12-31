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

/// 마지막 공연보다 늦게 끝나는 내 일정이 잘리지 않도록 그리드 끝을 늘린다.
/// 하루(24시간)를 넘겨 늘리지는 않는다.
TimetableRange extendRangeForMySchedule(
  TimetableRange range,
  List<MyTimetableEntry> entries,
) {
  final limit = range.startHour + 24;
  var endHour = range.endHour;
  for (final e in entries) {
    final needed = endHourCovering(e.startTime, e.durationMinutes, range.startHour);
    final capped = needed > limit ? limit : needed;
    if (capped > endHour) endHour = capped;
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
