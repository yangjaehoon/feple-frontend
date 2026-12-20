import 'package:feple/model/date_format.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('formatShortDate', () {
    test('ISO 8601 문자열을 yyyy.MM.dd 형식으로 변환한다', () {
      expect(formatShortDate('2026-08-01T12:00:00Z'), '2026.08.01');
    });

    test('null이면 null을 반환한다', () {
      expect(formatShortDate(null), isNull);
    });

    test('파싱에 실패하면 원본 문자열을 반환한다', () {
      expect(formatShortDate('not-a-date'), 'not-a-date');
    });

    test('월/일이 한 자리면 0으로 패딩한다', () {
      expect(formatShortDate('2026-01-05T00:00:00Z'), '2026.01.05');
    });
  });

  group('hasSeparatedDates', () {
    test('이어진 날짜면 false', () {
      expect(hasSeparatedDates(['2026-08-07', '2026-08-08', '2026-08-09']), isFalse);
    });

    test('월이 바뀌어도 이어진 날짜면 false', () {
      expect(hasSeparatedDates(['2026-07-31', '2026-08-01']), isFalse);
    });

    test('하루라도 건너뛰면 true', () {
      expect(hasSeparatedDates(['2026-08-07', '2026-08-09']), isTrue);
    });

    test('날짜가 하나거나 없으면 false', () {
      expect(hasSeparatedDates(['2026-08-07']), isFalse);
      expect(hasSeparatedDates([]), isFalse);
    });
  });

  group('formatDateList', () {
    test('같은 해면 연도를 한 번만 표시한다', () {
      expect(formatDateList(['2026-08-07', '2026-08-09']), '2026.08.07 · 08.09');
    });

    test('해가 바뀌면 연도를 다시 표시한다', () {
      expect(formatDateList(['2026-12-30', '2027-01-01']), '2026.12.30 · 2027.01.01');
    });
  });
}
