import 'package:feple/model/my_timetable_entry.dart';
import 'package:feple/model/timetable_entry.dart';
import 'package:flutter_test/flutter_test.dart';

MyTimetableEntry _mine(String start, String end) => MyTimetableEntry(
      id: '1',
      stageName: 'Main',
      label: '일정',
      startTime: start,
      endTime: end,
      colorValue: 0,
    );

void main() {
  test('isValidMyScheduleTime — 자정을 넘기는 일정은 12시간까지 허용', () {
    expect(isValidMyScheduleTime('18:00', '19:00'), true);
    expect(isValidMyScheduleTime('08:00', '23:00'), true); // 같은 날이면 길이 제한 없음
    expect(isValidMyScheduleTime('23:00', '00:00'), true);
    expect(isValidMyScheduleTime('20:00', '08:00'), true);
    expect(isValidMyScheduleTime('20:00', '08:10'), false);
    expect(isValidMyScheduleTime('19:00', '18:00'), false);
    expect(isValidMyScheduleTime('19:00', '19:00'), false);
  });

  group('extendRangeForMySchedule', () {
    const range =
        TimetableRange(filtered: [], stages: ['Main'], startHour: 17, endHour: 22);

    int endHourWith(MyTimetableEntry entry) =>
        extendRangeForMySchedule(range, [entry]).endHour;

    test('마지막 공연보다 늦게 끝나는 일정까지 늘린다', () {
      expect(endHourWith(_mine('21:30', '22:30')), 23);
      expect(endHourWith(_mine('23:20', '00:20')), 25);
      expect(endHourWith(_mine('00:30', '02:00')), 26);
    });

    test('범위 안의 일정이면 그대로 두고, 하루를 넘겨 늘리지 않는다', () {
      expect(endHourWith(_mine('18:00', '19:00')), 22);
      expect(endHourWith(_mine('00:50', '18:00')), 41);
    });
  });
}
