import 'dart:async';

import 'package:dio/dio.dart';
import 'package:easy_localization/easy_localization.dart';
import 'package:feple/common/data/preference/app_preferences.dart';
import 'package:feple/common/data/preference/prefs.dart';
import 'package:feple/injection.dart';
import 'package:feple/model/festival_model.dart';
import 'package:feple/model/followed_artist.dart';
import 'package:feple/screen/main/tab/home/home_state_notifier.dart';
import 'package:feple/service/cache_prefetch_service.dart';
import 'package:feple/service/festival_cache_service.dart';
import 'package:feple/service/user_service.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';
import 'package:shared_preferences/shared_preferences.dart';

class MockUserService extends Mock implements UserService {}
class MockFestivalCacheService extends Mock implements FestivalCacheService {}
class MockCachePrefetchService extends Mock implements CachePrefetchService {}

FollowedArtist _artist({int id = 1, String name = '아티스트'}) =>
    FollowedArtist(id: id, name: name);

DioException _offline() => DioException(
      requestOptions: RequestOptions(path: '/users/1/following'),
      type: DioExceptionType.connectionError,
    );

FestivalModel _festival({int id = 1, String title = '축제', bool ended = false}) {
  final now = DateTime.now();
  final end = ended
      ? now.subtract(const Duration(days: 5))
      : now.add(const Duration(days: 5));
  return FestivalModel(
    id: id,
    title: title,
    description: '',
    location: '',
    startDate: now.toIso8601String(),
    endDate: end.toIso8601String(),
    posterUrl: '',
  );
}

void main() {
  late HomeStateNotifier notifier;
  late MockUserService mockUserService;
  late MockFestivalCacheService mockCacheService;
  late MockCachePrefetchService mockPrefetchService;

  setUpAll(() async {
    SharedPreferences.setMockInitialValues({});
    await AppPreferences.init();
  });

  setUp(() {
    if (sl.isRegistered<UserService>()) sl.unregister<UserService>();
    if (sl.isRegistered<FestivalCacheService>()) sl.unregister<FestivalCacheService>();
    if (sl.isRegistered<CachePrefetchService>()) sl.unregister<CachePrefetchService>();

    mockUserService = MockUserService();
    mockCacheService = MockFestivalCacheService();
    mockPrefetchService = MockCachePrefetchService();

    sl.registerSingleton<UserService>(mockUserService);
    sl.registerSingleton<FestivalCacheService>(mockCacheService);
    sl.registerSingleton<CachePrefetchService>(mockPrefetchService);

    // 캐시는 기본적으로 비어있음 — 개별 테스트에서 필요 시 override
    when(() => mockCacheService.loadHomeFestivals(any())).thenAnswer((_) async => null);
    when(() => mockCacheService.loadHomeArtists(any())).thenAnswer((_) async => null);
    when(() => mockCacheService.saveHomeFestivals(any(), any())).thenAnswer((_) async {});
    when(() => mockCacheService.saveHomeArtists(any(), any())).thenAnswer((_) async {});
    when(() => mockPrefetchService.prefetchForFestivals(any())).thenAnswer((_) async {});

    notifier = HomeStateNotifier();
  });

  tearDown(() {
    sl.unregister<UserService>();
    sl.unregister<FestivalCacheService>();
    sl.unregister<CachePrefetchService>();
  });

  group('HomeStateNotifier.init', () {
    test('성공하면 artists/festivals/boards가 채워진다', () async {
      when(() => mockUserService.fetchFollowingArtists(1))
          .thenAnswer((_) async => [_artist(id: 1, name: '아이유')]);
      when(() => mockUserService.fetchLikedFestivals(1))
          .thenAnswer((_) async => [_festival(id: 1, title: '서울재즈')]);

      await notifier.init(1);

      expect(notifier.artists?.length, 1);
      expect(notifier.festivals?.length, 1);
      expect(notifier.boards?.length, 2);
      expect(notifier.hasError, false);
    });

    test('실패하고 캐시도 없으면 hasError=true', () async {
      when(() => mockUserService.fetchFollowingArtists(1)).thenThrow(Exception('네트워크 오류'));
      when(() => mockUserService.fetchLikedFestivals(1)).thenThrow(Exception('네트워크 오류'));

      await notifier.init(1);

      expect(notifier.hasError, true);
      expect(notifier.artists, isNull);
    });

    test('캐시가 있으면 네트워크 실패해도 hasError=false (기존 표시 유지)', () async {
      when(() => mockCacheService.loadHomeFestivals(1))
          .thenAnswer((_) async => [_festival(title: '캐시축제')]);
      when(() => mockCacheService.loadHomeArtists(1))
          .thenAnswer((_) async => [_artist(name: '캐시아티스트')]);
      when(() => mockUserService.fetchFollowingArtists(1)).thenThrow(Exception('네트워크 오류'));
      when(() => mockUserService.fetchLikedFestivals(1)).thenThrow(Exception('네트워크 오류'));

      await notifier.init(1);

      expect(notifier.hasError, false);
      expect(notifier.artists?.first.name, '캐시아티스트');
    });
  });

  group('HomeStateNotifier.init 강제 새로고침 플래그', () {
    test('pendingHomeForceRefresh가 켜져 있으면 캐시를 건너뛰고 네트워크 결과를 쓰며 플래그를 해제한다', () async {
      await Prefs.pendingHomeForceRefreshFor(1).set(true);
      when(() => mockCacheService.loadHomeFestivals(1))
          .thenAnswer((_) async => [_festival(title: '캐시축제')]);
      when(() => mockCacheService.loadHomeArtists(1))
          .thenAnswer((_) async => [_artist(name: '캐시아티스트')]);
      when(() => mockUserService.fetchFollowingArtists(1))
          .thenAnswer((_) async => [_artist(name: '네트워크아티스트')]);
      when(() => mockUserService.fetchLikedFestivals(1))
          .thenAnswer((_) async => [_festival(title: '네트워크축제')]);

      await notifier.init(1);

      verifyNever(() => mockCacheService.loadHomeFestivals(1));
      expect(notifier.festivals?.first.title, '네트워크축제');
      expect(Prefs.pendingHomeForceRefreshFor(1).get(), false);
    });

    test('플래그가 꺼져 있으면 캐시를 우선 렌더한다 (기존 동작)', () async {
      await Prefs.pendingHomeForceRefreshFor(1).set(false);
      when(() => mockCacheService.loadHomeFestivals(1))
          .thenAnswer((_) async => [_festival(title: '캐시축제')]);
      when(() => mockCacheService.loadHomeArtists(1))
          .thenAnswer((_) async => [_artist(name: '캐시아티스트')]);
      when(() => mockUserService.fetchFollowingArtists(1))
          .thenThrow(Exception('오프라인'));
      when(() => mockUserService.fetchLikedFestivals(1))
          .thenThrow(Exception('오프라인'));

      await notifier.init(1);

      verify(() => mockCacheService.loadHomeFestivals(1)).called(1);
      expect(notifier.festivals?.first.title, '캐시축제');
      expect(notifier.hasError, false);
    });

    test('플래그 on + 네트워크 실패면 낡은 스냅샷을 숨긴 채 hasError=true로 재시도를 유도한다', () async {
      await Prefs.pendingHomeForceRefreshFor(1).set(true);
      // 스냅샷은 있지만(온보딩 이전 빈/낡은 상태) 선렌더하지 않아야 한다
      when(() => mockCacheService.loadHomeFestivals(1))
          .thenAnswer((_) async => [_festival(title: '낡은축제')]);
      when(() => mockCacheService.loadHomeArtists(1))
          .thenAnswer((_) async => [_artist(name: '낡은아티스트')]);
      when(() => mockUserService.fetchFollowingArtists(1))
          .thenThrow(Exception('오프라인'));
      when(() => mockUserService.fetchLikedFestivals(1))
          .thenThrow(Exception('오프라인'));

      await notifier.init(1);

      expect(notifier.hasError, true);
      expect(notifier.error, isNotNull);
      expect(notifier.festivals, isNull);
      expect(notifier.artists, isNull);
    });
  });

  group('HomeStateNotifier.retry', () {
    test('상태를 초기화하고 다시 로드한다', () async {
      when(() => mockUserService.fetchFollowingArtists(1)).thenThrow(Exception('오류'));
      when(() => mockUserService.fetchLikedFestivals(1)).thenThrow(Exception('오류'));
      await notifier.init(1);
      expect(notifier.hasError, true);

      when(() => mockUserService.fetchFollowingArtists(1))
          .thenAnswer((_) async => [_artist()]);
      when(() => mockUserService.fetchLikedFestivals(1))
          .thenAnswer((_) async => [_festival()]);

      await notifier.retry();

      expect(notifier.hasError, false);
      expect(notifier.artists?.length, 1);
    });

    test('재시도가 성공하면 error도 함께 초기화된다 (hasError만 초기화되고 error가 남아있으면 화면 섹션이 계속 에러로 보임)', () async {
      when(() => mockUserService.fetchFollowingArtists(1)).thenThrow(Exception('오류'));
      when(() => mockUserService.fetchLikedFestivals(1)).thenThrow(Exception('오류'));
      await notifier.init(1);
      expect(notifier.error, isNotNull);

      when(() => mockUserService.fetchFollowingArtists(1)).thenAnswer((_) async => [_artist()]);
      when(() => mockUserService.fetchLikedFestivals(1)).thenAnswer((_) async => [_festival()]);

      await notifier.retry();

      expect(notifier.error, isNull);
    });
  });

  group('HomeStateNotifier.refresh', () {
    test('force=false이고 최근 로드했으면 재요청하지 않는다', () async {
      when(() => mockUserService.fetchFollowingArtists(1)).thenAnswer((_) async => [_artist()]);
      when(() => mockUserService.fetchLikedFestivals(1)).thenAnswer((_) async => [_festival()]);
      await notifier.init(1);

      await notifier.refresh();

      verify(() => mockUserService.fetchFollowingArtists(1)).called(1);
    });

    test('force=true면 항상 재요청한다', () async {
      when(() => mockUserService.fetchFollowingArtists(1)).thenAnswer((_) async => [_artist()]);
      when(() => mockUserService.fetchLikedFestivals(1)).thenAnswer((_) async => [_festival()]);
      await notifier.init(1);

      await notifier.refresh(force: true);

      verify(() => mockUserService.fetchFollowingArtists(1)).called(2);
    });
  });

  group('HomeStateNotifier.refreshFestivals/refreshArtists', () {
    test('refreshFestivals는 festivals만 갱신하고 festivalsChanges를 알린다', () async {
      when(() => mockUserService.fetchFollowingArtists(1)).thenAnswer((_) async => [_artist()]);
      when(() => mockUserService.fetchLikedFestivals(1))
          .thenAnswer((_) async => [_festival(title: '기존축제')]);
      await notifier.init(1);

      var notified = false;
      notifier.festivalsChanges.addListener(() => notified = true);
      when(() => mockUserService.fetchLikedFestivals(1))
          .thenAnswer((_) async => [_festival(title: '갱신축제')]);

      await notifier.refreshFestivals();

      expect(notifier.festivals?.first.title, '갱신축제');
      expect(notified, true);
    });

    test('refreshArtists는 artists만 갱신하고 artistsChanges를 알린다', () async {
      when(() => mockUserService.fetchFollowingArtists(1))
          .thenAnswer((_) async => [_artist(name: '기존아티스트')]);
      when(() => mockUserService.fetchLikedFestivals(1)).thenAnswer((_) async => [_festival()]);
      await notifier.init(1);

      var notified = false;
      notifier.artistsChanges.addListener(() => notified = true);
      when(() => mockUserService.fetchFollowingArtists(1))
          .thenAnswer((_) async => [_artist(name: '갱신아티스트')]);

      await notifier.refreshArtists();

      expect(notifier.artists?.first.name, '갱신아티스트');
      expect(notified, true);
    });
  });

  group('HomeStateNotifier 오류 표시', () {
    test('재시도를 시작하면 결과를 기다리는 동안 이전 오류가 남지 않는다', () async {
      when(() => mockUserService.fetchFollowingArtists(1)).thenThrow(Exception('오류'));
      when(() => mockUserService.fetchLikedFestivals(1)).thenThrow(Exception('오류'));
      await notifier.init(1);
      expect(notifier.error, isNotNull);

      final pending = Completer<List<FollowedArtist>>();
      when(() => mockUserService.fetchFollowingArtists(1)).thenAnswer((_) => pending.future);
      when(() => mockUserService.fetchLikedFestivals(1)).thenAnswer((_) async => []);
      final retry = notifier.retry();

      expect(notifier.error, isNull);

      pending.complete([]);
      await retry;
    });

    test('오프라인이면 연결 오류로 구분할 수 있는 원본 예외를 남긴다', () async {
      when(() => mockUserService.fetchFollowingArtists(1)).thenAnswer((_) async => throw _offline());
      when(() => mockUserService.fetchLikedFestivals(1)).thenAnswer((_) async => throw _offline());

      await notifier.init(1);

      expect(notifier.error, isA<DioException>());
    });

    test('표시 중인 데이터가 있을 때 당겨서 새로고침이 오프라인으로 실패하면 연결 오류를 알린다', () async {
      when(() => mockUserService.fetchFollowingArtists(1)).thenAnswer((_) async => [_artist()]);
      when(() => mockUserService.fetchLikedFestivals(1)).thenAnswer((_) async => [_festival()]);
      await notifier.init(1);
      when(() => mockUserService.fetchFollowingArtists(1)).thenAnswer((_) async => throw _offline());

      await notifier.refresh(force: true);

      expect(notifier.refreshError, 'connection_error'.tr());
      expect(notifier.hasError, false);
    });

    test('첫 로딩 실패 뒤 두 목록을 각각 받으면 오류가 사라지고 게시판이 채워진다', () async {
      when(() => mockUserService.fetchFollowingArtists(1)).thenThrow(Exception('오류'));
      when(() => mockUserService.fetchLikedFestivals(1)).thenThrow(Exception('오류'));
      await notifier.init(1);
      when(() => mockUserService.fetchFollowingArtists(1)).thenAnswer((_) async => [_artist()]);
      when(() => mockUserService.fetchLikedFestivals(1)).thenAnswer((_) async => [_festival()]);

      await notifier.refreshArtists();
      expect(notifier.artists, hasLength(1));
      expect(notifier.boards, isNull, reason: '한쪽만으로 게시판을 만들지 않는다');

      await notifier.refreshFestivals();
      expect(notifier.error, isNull);
      expect(notifier.boards, hasLength(2));
    });
  });

  group('HomeStateNotifier 최신 목록 유지', () {
    setUp(() {
      when(() => mockUserService.fetchFollowingArtists(1))
          .thenAnswer((_) async => [_artist(id: 1)]);
      when(() => mockUserService.fetchLikedFestivals(1))
          .thenAnswer((_) async => [_festival(id: 1)]);
    });

    test('팔로우·찜 뒤 갱신한 목록을 스냅샷에도 저장한다', () async {
      await notifier.init(1);
      final artists = [_artist(id: 1), _artist(id: 2)];
      final festivals = [_festival(id: 1), _festival(id: 2)];
      when(() => mockUserService.fetchFollowingArtists(1)).thenAnswer((_) async => artists);
      when(() => mockUserService.fetchLikedFestivals(1)).thenAnswer((_) async => festivals);

      await notifier.refreshArtists();
      await notifier.refreshFestivals();

      verify(() => mockCacheService.saveHomeArtists(1, artists)).called(1);
      verify(() => mockCacheService.saveHomeFestivals(1, festivals)).called(1);
    });

    test('이미 표시 중이면 새로고침이 옛 스냅샷으로 되돌리지 않는다', () async {
      await notifier.init(1);
      when(() => mockCacheService.loadHomeArtists(1)).thenAnswer((_) async => [_artist(id: 99)]);
      when(() => mockCacheService.loadHomeFestivals(1)).thenAnswer((_) async => []);
      final shown = <int>[];
      notifier.addListener(() => shown.add(notifier.artists!.first.id));

      await notifier.refresh(force: true);

      expect(shown, isNotEmpty);
      expect(shown, everyElement(1));
    });

    test('팔로우 전에 출발한 조회가 늦게 와도 방금 추가한 아티스트를 지우지 않는다', () async {
      await notifier.init(1);
      final old = Completer<List<FollowedArtist>>();
      when(() => mockUserService.fetchFollowingArtists(1)).thenAnswer((_) => old.future);
      final refresh = notifier.refresh(force: true);
      await pumpEventQueue();

      when(() => mockUserService.fetchFollowingArtists(1))
          .thenAnswer((_) async => [_artist(id: 1), _artist(id: 2)]);
      await notifier.refreshArtists();
      old.complete([_artist(id: 1)]);
      await refresh;

      expect(notifier.artists!.map((a) => a.id), [1, 2]);
      expect(notifier.boards, hasLength(3));
    });

    test('강제 새로고침 중에는 앱 복귀 자동 갱신이 끼어들지 않는다', () async {
      // 첫 로딩이 실패한 상태 — 자동 갱신이 생략되지 않는 조건
      when(() => mockUserService.fetchLikedFestivals(1)).thenThrow(Exception('오류'));
      await notifier.init(1);
      when(() => mockUserService.fetchLikedFestivals(1)).thenAnswer((_) async => [_festival()]);
      final fresh = Completer<List<FollowedArtist>>();
      when(() => mockUserService.fetchFollowingArtists(1)).thenAnswer((_) => fresh.future);
      final pulled = notifier.refresh(force: true);
      await pumpEventQueue();

      when(() => mockUserService.fetchFollowingArtists(1))
          .thenAnswer((_) async => [_artist(id: 1, name: '옛캐시')]);
      await notifier.refresh();
      fresh.complete([_artist(id: 2, name: '서버최신')]);
      await pulled;

      expect(notifier.artists!.single.name, '서버최신');
    });

    test('재시도해도 이미 표시 중인 목록은 지우지 않는다', () async {
      when(() => mockUserService.fetchFollowingArtists(1)).thenThrow(Exception('오류'));
      await notifier.init(1);
      when(() => mockUserService.fetchFollowingArtists(1)).thenAnswer((_) async => [_artist()]);
      await notifier.refreshArtists();
      when(() => mockUserService.fetchLikedFestivals(1)).thenThrow(Exception('오류'));

      await notifier.retry();

      expect(notifier.artists, hasLength(1));
      expect(notifier.festivals, isNull);
      expect(notifier.error, isNotNull);
    });

    test('나중 조회가 실패하면 먼저 출발한 응답을 반영한다', () async {
      await notifier.init(1);
      final old = Completer<List<FollowedArtist>>();
      when(() => mockUserService.fetchFollowingArtists(1)).thenAnswer((_) => old.future);
      final refresh = notifier.refresh(force: true);
      await pumpEventQueue();

      when(() => mockUserService.fetchFollowingArtists(1)).thenThrow(Exception('오류'));
      await notifier.refreshArtists();
      old.complete([_artist(id: 7)]);
      await refresh;

      expect(notifier.artists!.single.id, 7);
    });
  });

  group('HomeStateNotifier.saveArtistOrder/saveFestivalOrder', () {
    test('saveArtistOrder는 artistOrder를 갱신하고 artistsChanges를 알린다', () async {
      var notified = false;
      notifier.artistsChanges.addListener(() => notified = true);

      await notifier.saveArtistOrder([3, 1, 2]);

      expect(notifier.artistOrder, [3, 1, 2]);
      expect(notified, true);
    });

    test('saveFestivalOrder는 festivalOrder를 갱신하고 festivalsChanges를 알린다', () async {
      var notified = false;
      notifier.festivalsChanges.addListener(() => notified = true);

      await notifier.saveFestivalOrder([2, 1]);

      expect(notifier.festivalOrder, [2, 1]);
      expect(notified, true);
    });
  });

  group('HomeStateNotifier.orderedFestivals', () {
    test('진행중 축제가 종료된 축제보다 항상 앞에 온다', () async {
      when(() => mockUserService.fetchFollowingArtists(1)).thenAnswer((_) async => []);
      when(() => mockUserService.fetchLikedFestivals(1)).thenAnswer((_) async => [
            _festival(id: 1, title: '종료축제', ended: true),
            _festival(id: 2, title: '진행중축제', ended: false),
          ]);

      await notifier.init(1);

      final ordered = notifier.orderedFestivals!;
      expect(ordered.map((f) => f.title).toList(), ['진행중축제', '종료축제']);
    });
  });

  group('HomeStateNotifier.applyOrder', () {
    int id(int item) => item;

    test('order 비어있으면 원래 순서 그대로 반환', () {
      final result = notifier.applyOrder([1, 2, 3], [], id);
      expect(result, [1, 2, 3]);
    });

    test('order가 전체 항목 포함 시 order 순으로 재배열', () {
      final result = notifier.applyOrder([1, 2, 3], [3, 1, 2], id);
      expect(result, [3, 1, 2]);
    });

    test('order가 일부 항목만 포함 시 order 항목 앞, 나머지 원래 순서대로 뒤에 추가', () {
      final result = notifier.applyOrder([1, 2, 3], [3], id);
      expect(result, [3, 1, 2]);
    });

    test('order에 items에 없는 ID 포함 시 해당 ID 스킵', () {
      final result = notifier.applyOrder([1, 2], [5, 1], id);
      expect(result, [1, 2]);
    });

    test('빈 items이면 빈 리스트 반환', () {
      final result = notifier.applyOrder(<int>[], [1, 2, 3], id);
      expect(result, isEmpty);
    });

    test('중복 없이 order 항목이 한 번씩만 나타남', () {
      final result = notifier.applyOrder([1, 2, 3], [2, 3], id);
      expect(result, [2, 3, 1]);
      expect(result.length, 3);
    });
  });
}
