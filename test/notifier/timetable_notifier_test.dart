import 'package:dio/dio.dart';
import 'package:feple/common/app_events.dart';
import 'package:feple/common/util/dio_error_helper.dart';
import 'package:feple/model/timetable_entry.dart';
import 'package:feple/screen/main/tab/search/festival_information/timetable_notifier.dart';
import 'package:feple/service/artist_follow_service.dart';
import 'package:feple/service/festival_timetable_fetcher.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';

class MockFestivalTimetableFetcher extends Mock implements FestivalTimetableFetcher {}
class MockArtistFollowService extends Mock implements ArtistFollowService {}

TimetableEntry _entry({
  int id = 1,
  String stageName = 'Main',
  int stageOrder = 1,
  String artistName = 'Artist',
  String festivalDate = '2025-08-01',
  String startTime = '15:00',
  String endTime = '16:00',
}) =>
    TimetableEntry(
      id: id,
      stageName: stageName,
      stageOrder: stageOrder,
      artistName: artistName,
      festivalDate: festivalDate,
      startTime: startTime,
      endTime: endTime,
    );

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late MockFestivalTimetableFetcher mockDetailService;
  late MockArtistFollowService mockFollowService;

  setUp(() {
    mockDetailService = MockFestivalTimetableFetcher();
    mockFollowService = MockArtistFollowService();
  });

  TimetableNotifier make({
    int festivalId = 1,
    int? userId,
    String startDate = '2025-08-01',
    String endDate = '2025-08-03',
  }) =>
      TimetableNotifier(
        festivalId: festivalId,
        userId: userId,
        startDate: startDate,
        endDate: endDate,
        festivalService: mockDetailService,
        followService: mockFollowService,
      );

  group('_buildDates (생성자)', () {
    test('startDate~endDate 범위의 날짜 목록 생성, selectedDate는 첫 번째', () {
      final notifier = make(startDate: '2025-08-01', endDate: '2025-08-03');

      expect(notifier.dates, ['2025-08-01', '2025-08-02', '2025-08-03']);
      expect(notifier.selectedDate, '2025-08-01');
    });

    test('startDate == endDate이면 날짜 1개', () {
      final notifier = make(startDate: '2025-08-01', endDate: '2025-08-01');

      expect(notifier.dates, ['2025-08-01']);
    });

    test('startDate 빈 문자열이면 dates 비어있고 selectedDate null', () {
      final notifier = make(startDate: '', endDate: '');

      expect(notifier.dates, isEmpty);
      expect(notifier.selectedDate, isNull);
    });

    test('잘못된 날짜 형식이면 dates 비어있고 error 설정 (fetch 실패와 구분 가능)', () {
      final notifier = make(startDate: 'not-a-date', endDate: '2025-08-03');

      expect(notifier.dates, isEmpty);
      expect(notifier.error, isNotNull);
    });
  });

  test('게스트로 연 뒤 로그인하면 팔로우 하이라이트가 채워진다', () async {
    when(() => mockDetailService.fetchTimetable(1))
        .thenAnswer((_) async => [_entry()]);
    when(() => mockFollowService.fetchFollowedArtistNames(42))
        .thenAnswer((_) async => {'Artist A'});

    final notifier = make(userId: null);
    await notifier.fetch();
    await notifier.updateUser(42);

    expect(notifier.followedNames, {'Artist A'});
  });

  test('계정이 바뀌면 새 목록을 못 불러와도 이전 계정의 하이라이트를 지운다', () async {
    when(() => mockDetailService.fetchTimetable(1))
        .thenAnswer((_) async => [_entry()]);
    when(() => mockFollowService.fetchFollowedArtistNames(42))
        .thenAnswer((_) async => {'Artist'});
    when(() => mockFollowService.fetchFollowedArtistNames(43))
        .thenThrow(Exception('network'));
    final notifier = make(userId: 42);
    await notifier.fetch();

    await notifier.updateUser(43);

    expect(notifier.followedNames, isEmpty);
  });

  group('fetch', () {
    test('성공 시 entries·followedNames 채워지고 isLoading false, error null', () async {
      when(() => mockDetailService.fetchTimetable(1))
          .thenAnswer((_) async => [_entry(id: 1), _entry(id: 2)]);
      when(() => mockFollowService.fetchFollowedArtistNames(42))
          .thenAnswer((_) async => {'Artist A', 'Artist B'});

      final notifier = make(userId: 42);
      await notifier.fetch();

      expect(notifier.entries.length, 2);
      expect(notifier.followedNames, {'Artist A', 'Artist B'});
      expect(notifier.isLoading, false);
      expect(notifier.error, isNull);
    });

    test('userId null이면 followService 미호출, entries 정상 로드', () async {
      when(() => mockDetailService.fetchTimetable(1))
          .thenAnswer((_) async => [_entry()]);

      final notifier = make(userId: null);
      await notifier.fetch();

      verifyNever(() => mockFollowService.fetchFollowedArtistNames(any()));
      expect(notifier.entries.length, 1);
      expect(notifier.followedNames, isEmpty);
    });

    test('followedArtistNames 실패해도 entries 정상 로드, error null', () async {
      when(() => mockDetailService.fetchTimetable(1))
          .thenAnswer((_) async => [_entry()]);
      when(() => mockFollowService.fetchFollowedArtistNames(42))
          .thenThrow(Exception('network'));

      final notifier = make(userId: 42);
      await notifier.fetch();

      expect(notifier.entries.length, 1);
      expect(notifier.followedNames, isEmpty);
      expect(notifier.isLoading, false);
      expect(notifier.error, isNull);
    });

    test('생성자의 날짜 파싱 실패로 남은 error도 fetch 성공 시 정리된다', () async {
      when(() => mockDetailService.fetchTimetable(1))
          .thenAnswer((_) async => [_entry()]);

      final notifier = make(startDate: 'not-a-date', endDate: '2025-08-03');
      expect(notifier.error, isNotNull);

      await notifier.fetch();

      expect(notifier.error, isNull);
      expect(notifier.entries.length, 1);
    });

    test('timetable fetch 실패 시 error 설정, isLoading false, entries 비어있음', () async {
      when(() => mockDetailService.fetchTimetable(1))
          .thenThrow(Exception('timeout'));

      final notifier = make(userId: null);
      await notifier.fetch();

      expect(notifier.error, isNotNull);
      expect(notifier.isLoading, false);
      expect(notifier.entries, isEmpty);
    });
  });

  group('refresh', () {
    test('실패하면 보던 일정과 하이라이트는 유지하고 refreshError만 설정한다', () async {
      when(() => mockDetailService.fetchTimetable(1))
          .thenAnswer((_) async => [_entry()]);
      when(() => mockFollowService.fetchFollowedArtistNames(42))
          .thenAnswer((_) async => {'Artist'});
      final notifier = make(userId: 42);
      await notifier.fetch();
      when(() => mockDetailService.fetchTimetable(1))
          .thenThrow(Exception('network'));
      when(() => mockFollowService.fetchFollowedArtistNames(42))
          .thenThrow(Exception('network'));

      await notifier.refresh();

      expect(notifier.entries.length, 1);
      expect(notifier.followedNames, {'Artist'});
      expect(notifier.error, isNull);
      expect(notifier.refreshError, isNotNull);
    });

    test('한 번도 불러오지 못했으면 연결 오류를 원본 예외 그대로 남긴다', () async {
      when(() => mockDetailService.fetchTimetable(1)).thenAnswer(
        (_) async => throw DioException.connectionError(
            requestOptions: RequestOptions(), reason: 'offline'),
      );
      final notifier = make();

      await notifier.refresh();

      expect(isOffline(notifier.error!), true);
      expect(notifier.isLoading, false);
    });
  });

  group('selectDate', () {
    test('selectedDate 변경', () {
      final notifier = make(startDate: '2025-08-01', endDate: '2025-08-02');

      notifier.selectDate('2025-08-02');

      expect(notifier.selectedDate, '2025-08-02');
    });

    test('null 전달 시 selectedDate null', () {
      final notifier = make();

      notifier.selectDate(null);

      expect(notifier.selectedDate, isNull);
    });
  });

  group('updateDateRange', () {
    test('새 범위로 날짜 목록을 다시 만든다', () {
      final notifier = make(startDate: '2025-08-01', endDate: '2025-08-01');
      expect(notifier.dates, ['2025-08-01']);

      notifier.updateDateRange('2025-09-10', '2025-09-12');

      expect(notifier.dates, ['2025-09-10', '2025-09-11', '2025-09-12']);
    });

    test('기존 선택 날짜가 새 범위에도 있으면 유지', () {
      final notifier = make(startDate: '2025-08-01', endDate: '2025-08-03');
      notifier.selectDate('2025-08-02');

      notifier.updateDateRange('2025-08-01', '2025-08-05');

      expect(notifier.selectedDate, '2025-08-02');
    });

    test('기존 선택 날짜가 새 범위에 없으면 새 범위의 기본값으로 대체', () {
      final notifier = make(startDate: '2025-08-01', endDate: '2025-08-03');
      notifier.selectDate('2025-08-03');

      notifier.updateDateRange('2025-09-10', '2025-09-12');

      expect(notifier.selectedDate, '2025-09-10');
    });

    test('이전 날짜 파싱 실패로 남아있던 error를 새 범위 성공 시 정리', () {
      final notifier = make(startDate: 'not-a-date', endDate: '2025-08-03');
      expect(notifier.error, isNotNull);

      notifier.updateDateRange('2025-09-10', '2025-09-12');

      expect(notifier.error, isNull);
      expect(notifier.dates, ['2025-09-10', '2025-09-11', '2025-09-12']);
    });
  });

  group('retry', () {
    test('error 초기화 후 재요청, 성공 시 정상 상태 복구', () async {
      when(() => mockDetailService.fetchTimetable(1))
          .thenThrow(Exception('first'));

      final notifier = make(userId: null);
      await notifier.fetch();
      expect(notifier.error, isNotNull);

      when(() => mockDetailService.fetchTimetable(1))
          .thenAnswer((_) async => [_entry()]);

      await notifier.retry();

      expect(notifier.error, isNull);
      expect(notifier.entries.length, 1);
      expect(notifier.isLoading, false);
    });
  });

  group('artistFollowChanged 이벤트', () {
    test('다른 화면에서 팔로우 상태가 바뀌면 followedNames 재조회', () async {
      when(() => mockDetailService.fetchTimetable(1))
          .thenAnswer((_) async => [_entry()]);
      when(() => mockFollowService.fetchFollowedArtistNames(42))
          .thenAnswer((_) async => {});

      final notifier = make(userId: 42);
      await notifier.fetch();
      expect(notifier.followedNames, isEmpty);

      when(() => mockFollowService.fetchFollowedArtistNames(42))
          .thenAnswer((_) async => {'Artist'});
      AppEvents.artistFollowChanged.value++;
      await Future<void>.delayed(Duration.zero);

      expect(notifier.followedNames, {'Artist'});
      notifier.dispose();
    });

    test('dispose 후에는 이벤트가 와도 리스너가 반응하지 않음', () async {
      when(() => mockDetailService.fetchTimetable(1))
          .thenAnswer((_) async => [_entry()]);
      when(() => mockFollowService.fetchFollowedArtistNames(42))
          .thenAnswer((_) async => {});

      final notifier = make(userId: 42);
      await notifier.fetch();
      notifier.dispose();

      AppEvents.artistFollowChanged.value++;
      await Future<void>.delayed(Duration.zero);

      verify(() => mockFollowService.fetchFollowedArtistNames(42)).called(1);
    });
  });
}
