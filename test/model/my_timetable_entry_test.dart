import 'package:feple/model/my_timetable_entry.dart';
import 'package:feple/model/timetable_entry.dart';
import 'package:flutter_test/flutter_test.dart';

MyTimetableEntry _mine(String start, String end, {String stage = 'Main'}) =>
    MyTimetableEntry(
      id: '1',
      stageName: stage,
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

  group('myScheduleStartMinutes', () {
    TimetableRange rangeOf(int startHour, int endHour) => TimetableRange(
        filtered: const [],
        stages: const ['Main'],
        startHour: startHour,
        endHour: endHour);

    test('아침에 시작하는 페스티벌에서도 새벽 일정은 다음 날로 본다', () {
      expect(myScheduleStartMinutes('00:30', rangeOf(11, 25)), 24 * 60 + 30);
    });

    test('첫 공연보다 이른 낮 일정은 당일로 본다', () {
      expect(myScheduleStartMinutes('06:00', rangeOf(18, 23)), 6 * 60);
    });

    test('밤샘 페스티벌의 아침 시간대는 그리드에 있는 다음 날로 본다', () {
      expect(myScheduleStartMinutes('06:10', rangeOf(20, 31)), 30 * 60 + 10);
    });

    test('새벽 공연만 있는 날의 이른 새벽 일정은 당일로 본다', () {
      expect(myScheduleStartMinutes('00:30', rangeOf(2, 5)), 30);
    });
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

    test('범위 안의 일정, 당일 아침 일정, 없는 스테이지의 일정이면 그대로 둔다', () {
      expect(endHourWith(_mine('18:00', '19:00')), 22);
      expect(endHourWith(_mine('06:00', '07:00')), 22);
      expect(endHourWith(_mine('23:00', '03:00', stage: '없어진 무대')), 22);
    });

    test('다음 날 새벽 6시까지만 늘린다', () {
      expect(endHourWith(_mine('00:50', '18:00')), 30);
    });
  });
}
