import 'dart:async';

import 'package:feple/common/util/forced_refresh.dart';
import 'package:feple/model/festival_preview.dart';
import 'package:feple/model/festival_preview_page.dart';
import 'package:feple/provider/festival_preview_provider.dart';
import 'package:feple/service/festival_service.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';

class MockFestivalService extends Mock implements FestivalService {}

FestivalPreview _preview(int id) => FestivalPreview(
      id: id,
      title: '페스티벌 $id',
      location: '서울',
      posterUrl: 'https://example.com/poster.jpg',
      startDate: '2099-07-01', // 미래 날짜 → isEnded=false
    );

List<FestivalPreview> _items(int count) =>
    List.generate(count, (i) => _preview(i + 1));

FestivalPreviewPage _page(int count, {bool hasMore = false}) =>
    FestivalPreviewPage(items: _items(count), hasMore: hasMore);

void main() {
  late MockFestivalService mockService;

  setUpAll(() => TestWidgetsFlutterBinding.ensureInitialized());

  setUp(() {
    mockService = MockFestivalService();
  });

  void stubFetch(FestivalPreviewPage result) {
    when(() => mockService.fetchPreviews(
          page: any(named: 'page'),
          size: any(named: 'size'),
          includeEnded: any(named: 'includeEnded'),
          genres: any(named: 'genres'),
          regions: any(named: 'regions'),
          ageRestrictions: any(named: 'ageRestrictions'),
        )).thenAnswer((_) async => result);
  }

  void stubFetchCallback(FestivalPreviewPage Function(int page) fn) {
    var callCount = 0;
    when(() => mockService.fetchPreviews(
          page: any(named: 'page'),
          size: any(named: 'size'),
          includeEnded: any(named: 'includeEnded'),
          genres: any(named: 'genres'),
          regions: any(named: 'regions'),
          ageRestrictions: any(named: 'ageRestrictions'),
        )).thenAnswer((_) async => fn(callCount++));
  }

  void stubFetchThrow() {
    when(() => mockService.fetchPreviews(
          page: any(named: 'page'),
          size: any(named: 'size'),
          includeEnded: any(named: 'includeEnded'),
          genres: any(named: 'genres'),
          regions: any(named: 'regions'),
          ageRestrictions: any(named: 'ageRestrictions'),
        )).thenThrow(Exception('network error'));
  }

  Future<FestivalPreviewProvider> make() async {
    final p = FestivalPreviewProvider(mockService);
    await Future.delayed(Duration.zero); // 생성자의 비동기 refresh 완료 대기
    return p;
  }

  // ───────────────────────────────────────────────────
  // A. 초기 로드
  // ───────────────────────────────────────────────────
  group('A. 초기 로드', () {
    test('생성 시 fetchPreviews 호출되고 아이템 채워짐', () async {
      stubFetch(_page(5));

      final notifier = await make();

      expect(notifier.items.length, 5);
      expect(notifier.isLoading, false);
      expect(notifier.error, isNull);
    });

    test('백엔드가 hasMore=true를 반환하면 그대로 반영', () async {
      stubFetch(_page(20, hasMore: true));

      final notifier = await make();

      expect(notifier.hasMore, true);
    });

    test('백엔드가 hasMore=false를 반환하면 그대로 반영', () async {
      stubFetch(_page(7, hasMore: false));

      final notifier = await make();

      expect(notifier.hasMore, false);
    });

    test('서비스 예외 → error 설정, items 비어있음', () async {
      stubFetchThrow();

      final notifier = await make();

      expect(notifier.items, isEmpty);
      expect(notifier.error, isNotNull);
      expect(notifier.isLoading, false);
    });
  });

  // ───────────────────────────────────────────────────
  // B. 페이지네이션
  // ───────────────────────────────────────────────────
  group('B. 페이지네이션', () {
    test('hasMore=true인 동안 fetchNext 호출 시 다음 페이지가 이어붙여짐', () async {
      stubFetchCallback((page) => page == 0
          ? _page(20, hasMore: true)
          : FestivalPreviewPage(
              items: List.generate(5, (i) => _preview(21 + i)),
              hasMore: false));

      final notifier = await make();
      expect(notifier.items.length, 20);
      expect(notifier.hasMore, true);

      await notifier.fetchNext();

      expect(notifier.items.length, 25); // 교체가 아니라 누적
      expect(notifier.hasMore, false);
    });

    test('hasMore=false이면 fetchNext 호출해도 API 재요청 안 함', () async {
      stubFetch(_page(3, hasMore: false));

      final notifier = await make();
      expect(notifier.hasMore, false);

      await notifier.fetchNext();

      verify(() => mockService.fetchPreviews(
            page: any(named: 'page'),
            size: any(named: 'size'),
            includeEnded: any(named: 'includeEnded'),
            genres: any(named: 'genres'),
            regions: any(named: 'regions'),
            ageRestrictions: any(named: 'ageRestrictions'),
          )).called(1); // 생성자의 1회만
    });

    test('page 0 재요청 시 기존 아이템 교체', () async {
      stubFetchCallback((page) => _page(5));

      final notifier = await make();
      expect(notifier.items.length, 5);

      await notifier.refresh(force: true);

      expect(notifier.items.length, 5); // 교체 (추가 아님)
    });
  });

  // ───────────────────────────────────────────────────
  // C. 에러 처리
  // ───────────────────────────────────────────────────
  group('C. 에러 처리', () {
    test('기존 아이템 있을 때 page 0 에러 → error=null, refreshError 설정', () async {
      var callCount = 0;
      when(() => mockService.fetchPreviews(
            page: any(named: 'page'),
            size: any(named: 'size'),
            includeEnded: any(named: 'includeEnded'),
            genres: any(named: 'genres'),
            regions: any(named: 'regions'),
            ageRestrictions: any(named: 'ageRestrictions'),
          )).thenAnswer((_) async {
        if (callCount++ == 0) return _page(5);
        throw Exception('network error');
      });

      final notifier = await make();
      expect(notifier.items.length, 5);

      await notifier.refresh(force: true);

      expect(notifier.error, isNull); // 전체 화면 에러 없음
      expect(notifier.refreshError, isNotNull); // snackbar용 에러 설정
      expect(notifier.isLoading, false);
    });

    // 초기 로드 실패 시 hasMore가 기본값(true)으로 유지되므로, fetchNext를
    // 다시 호출하면 재시도가 된다 — "더 불러오기"가 아니라 실패한 최초 로드의
    // 재시도라는 점만 다를 뿐 동작은 동일한 코드 경로를 탄다.
    test('초기 로드 실패 후 fetchNext 재호출 시 재시도됨', () async {
      var callCount = 0;
      when(() => mockService.fetchPreviews(
            page: any(named: 'page'),
            size: any(named: 'size'),
            includeEnded: any(named: 'includeEnded'),
            genres: any(named: 'genres'),
            regions: any(named: 'regions'),
            ageRestrictions: any(named: 'ageRestrictions'),
          )).thenAnswer((_) async {
        if (callCount++ == 0) throw Exception('network error');
        return _page(5);
      });

      final notifier = await make();
      expect(notifier.items, isEmpty);
      expect(notifier.error, isNotNull);

      await notifier.fetchNext();

      expect(notifier.items.length, 5);
      expect(notifier.hasMore, false);
    });

    test('clearRefreshError 후 refreshError=null', () async {
      var callCount = 0;
      when(() => mockService.fetchPreviews(
            page: any(named: 'page'),
            size: any(named: 'size'),
            includeEnded: any(named: 'includeEnded'),
            genres: any(named: 'genres'),
            regions: any(named: 'regions'),
            ageRestrictions: any(named: 'ageRestrictions'),
          )).thenAnswer((_) async {
        if (callCount++ == 0) return _page(5);
        throw Exception('network error');
      });

      final notifier = await make();
      await notifier.refresh(force: true);
      expect(notifier.refreshError, isNotNull);

      notifier.clearRefreshError();

      expect(notifier.refreshError, isNull);
    });

    test('성공 시 refreshError 자동 초기화', () async {
      var callCount = 0;
      when(() => mockService.fetchPreviews(
            page: any(named: 'page'),
            size: any(named: 'size'),
            includeEnded: any(named: 'includeEnded'),
            genres: any(named: 'genres'),
            regions: any(named: 'regions'),
            ageRestrictions: any(named: 'ageRestrictions'),
          )).thenAnswer((_) async {
        final c = callCount++;
        if (c == 0) return _page(5);
        if (c == 1) throw Exception('error');
        return _page(5);
      });

      final notifier = await make();
      await notifier.refresh(force: true); // 실패 → refreshError 설정
      expect(notifier.refreshError, isNotNull);

      await notifier.refresh(force: true); // 성공 → refreshError 초기화
      expect(notifier.refreshError, isNull);
    });

    test('아이템 없을 때 에러 → error 설정', () async {
      stubFetchThrow();

      final notifier = await make();

      expect(notifier.error, isNotNull);
    });
  });

  // ───────────────────────────────────────────────────
  // D. refresh
  // ───────────────────────────────────────────────────
  group('D. refresh', () {
    test('force=false이면 신선한 데이터 있을 때 skip', () async {
      stubFetch(_page(5));

      final notifier = await make();
      await notifier.refresh(); // force=false, 5분 이내

      // 생성자 1회 + refresh 0회 = 1회
      verify(() => mockService.fetchPreviews(
            page: any(named: 'page'),
            size: any(named: 'size'),
            includeEnded: any(named: 'includeEnded'),
            genres: any(named: 'genres'),
            regions: any(named: 'regions'),
            ageRestrictions: any(named: 'ageRestrictions'),
          )).called(1);
    });

    test('force=true이면 항상 재요청', () async {
      stubFetch(_page(5));

      final notifier = await make();
      await notifier.refresh(force: true);

      verify(() => mockService.fetchPreviews(
            page: any(named: 'page'),
            size: any(named: 'size'),
            includeEnded: any(named: 'includeEnded'),
            genres: any(named: 'genres'),
            regions: any(named: 'regions'),
            ageRestrictions: any(named: 'ageRestrictions'),
          )).called(2);
    });
  });

  // ───────────────────────────────────────────────────
  // E. 필터
  // ───────────────────────────────────────────────────
  group('E. 필터', () {
    test('toggleGenre로 장르 추가/제거', () async {
      stubFetch(_page(0));

      final notifier = await make();

      notifier.toggleGenre('록');
      expect(notifier.selectedGenres, contains('록'));

      notifier.toggleGenre('록');
      expect(notifier.selectedGenres, isEmpty);
    });

    test('toggleRegion으로 지역 추가', () async {
      stubFetch(_page(0));

      final notifier = await make();

      notifier.toggleRegion('서울');
      expect(notifier.selectedRegions, contains('서울'));
    });

    test('toggleAgeRestriction으로 연령 제한 추가', () async {
      stubFetch(_page(0));

      final notifier = await make();

      notifier.toggleAgeRestriction('전체');
      expect(notifier.selectedAgeRestrictions, contains('전체'));
    });

    test('여러 장르 동시 선택 가능', () async {
      stubFetch(_page(0));

      final notifier = await make();

      notifier.toggleGenre('록');
      notifier.toggleGenre('팝');

      expect(notifier.selectedGenres, containsAll(['록', '팝']));
    });

    test('clearFilters로 모든 필터 초기화', () async {
      stubFetch(_page(0));

      final notifier = await make();

      notifier.toggleGenre('록');
      notifier.toggleRegion('서울');
      notifier.toggleAgeRestriction('전체');
      notifier.clearFilters();

      expect(notifier.selectedGenres, isEmpty);
      expect(notifier.selectedRegions, isEmpty);
      expect(notifier.selectedAgeRestrictions, isEmpty);
    });

    test('필터 변경 후 debounce 경과하면 API 재호출', () async {
      stubFetch(_page(0));

      final notifier = await make();
      clearInteractions(mockService);

      notifier.toggleGenre('록');
      await Future.delayed(const Duration(milliseconds: 450)); // debounce(400ms) 경과

      verify(() => mockService.fetchPreviews(
            page: any(named: 'page'),
            size: any(named: 'size'),
            includeEnded: any(named: 'includeEnded'),
            genres: any(named: 'genres'),
            regions: any(named: 'regions'),
            ageRestrictions: any(named: 'ageRestrictions'),
          )).called(1);
    });

    test('debounce 내 연속 변경 → API 1회만 호출', () async {
      stubFetch(_page(0));

      final notifier = await make();
      clearInteractions(mockService);

      notifier.toggleGenre('록');
      notifier.toggleRegion('서울');
      notifier.toggleAgeRestriction('전체');
      await Future.delayed(const Duration(milliseconds: 450));

      verify(() => mockService.fetchPreviews(
            page: any(named: 'page'),
            size: any(named: 'size'),
            includeEnded: any(named: 'includeEnded'),
            genres: any(named: 'genres'),
            regions: any(named: 'regions'),
            ageRestrictions: any(named: 'ageRestrictions'),
          )).called(1);
    });

    test('진행 중인 요청 응답보다 필터 변경이 먼저 끝나도 필터 결과가 최종 반영됨', () async {
      // 첫 fetchNext(생성자 refresh)는 느리게, 필터 변경 후 fetchNext는 빠르게 응답
      var callCount = 0;
      when(() => mockService.fetchPreviews(
            page: any(named: 'page'),
            size: any(named: 'size'),
            includeEnded: any(named: 'includeEnded'),
            genres: any(named: 'genres'),
            regions: any(named: 'regions'),
            ageRestrictions: any(named: 'ageRestrictions'),
          )).thenAnswer((invocation) async {
        final isFirstCall = callCount++ == 0;
        if (isFirstCall) {
          await Future.delayed(const Duration(milliseconds: 500));
          return _page(3); // 필터 적용 전(느리게 도착)
        }
        return FestivalPreviewPage(items: [_preview(99)], hasMore: false); // 필터 적용 후(빠르게 도착)
      });

      final provider = FestivalPreviewProvider(mockService);
      // 생성자의 첫 fetchNext가 아직 진행 중일 때 필터 변경
      await Future.delayed(const Duration(milliseconds: 10));
      provider.toggleGenre('록');
      await Future.delayed(const Duration(milliseconds: 450)); // debounce + 필터 응답 완료
      await Future.delayed(const Duration(milliseconds: 200)); // 느린 첫 응답도 도착

      // 필터 응답(1개, id=99)이 최종 반영되어야 하고, 느리게 도착한 첫 응답(3개)에 덮어써지면 안 됨
      expect(provider.items.length, 1);
      expect(provider.items.first.id, 99);
    });
  });

  // ───────────────────────────────────────────────────
  // G. 새로고침과 더 불러오기가 겹치거나 실패할 때
  // ───────────────────────────────────────────────────
  group('G. 새로고침·더 불러오기 경합과 실패', () {
    late List<int> requestedPages;

    void stubPages(Future<FestivalPreviewPage> Function(int page) fn) {
      requestedPages = [];
      when(() => mockService.fetchPreviews(
            page: any(named: 'page'),
            size: any(named: 'size'),
            includeEnded: any(named: 'includeEnded'),
            genres: any(named: 'genres'),
            regions: any(named: 'regions'),
            ageRestrictions: any(named: 'ageRestrictions'),
          )).thenAnswer((invocation) {
        final page = invocation.namedArguments[#page] as int;
        requestedPages.add(page);
        return fn(page);
      });
    }

    /// 페이지마다 2개씩: 0쪽은 1·2, 1쪽은 3·4 …
    FestivalPreviewPage pageOf(int page) => FestivalPreviewPage(
          items: [_preview(page * 2 + 1), _preview(page * 2 + 2)],
          hasMore: true,
        );

    List<int> ids(FestivalPreviewProvider p) =>
        p.items.map((f) => f.id).toList();

    test('더 불러오는 중에 새로고침하면 첫 페이지를 받고, 늦은 응답은 붙지 않는다', () async {
      final slowPage1 = Completer<FestivalPreviewPage>();
      stubPages((page) async => page == 1 ? slowPage1.future : pageOf(page));
      final provider = await make();

      final loadingMore = provider.fetchNext();
      await provider.refresh(force: true);
      slowPage1.complete(pageOf(1));
      await loadingMore;

      expect(requestedPages, [0, 1, 0]);
      expect(ids(provider), [1, 2]);
      expect(provider.isLoadingMore, isFalse);
    });

    test('새로고침이 실패해도 다음 페이지를 이어서 불러온다', () async {
      var failing = false;
      stubPages((page) async => failing ? throw Exception('offline') : pageOf(page));
      final provider = await make();
      await provider.fetchNext();

      failing = true;
      await provider.refresh(force: true);
      expect(ids(provider), [1, 2, 3, 4]);

      failing = false;
      await provider.fetchNext();
      expect(ids(provider), [1, 2, 3, 4, 5, 6]);
    });

    test('더 불러오기가 실패하면 자동 로드를 멈추고, 다시 시도해 성공하면 재개한다', () async {
      var failing = false;
      stubPages((page) async => failing ? throw Exception('offline') : pageOf(page));
      final provider = await make();
      expect(provider.canAutoLoadMore, isTrue);

      failing = true;
      await provider.fetchNext();
      expect(provider.canAutoLoadMore, isFalse);
      expect(provider.loadMoreError, isNotNull);

      failing = false;
      await provider.fetchNext();
      expect(ids(provider), [1, 2, 3, 4]);
      expect(provider.canAutoLoadMore, isTrue);
      expect(provider.loadMoreError, isNull);
    });

    test('페이지 경계가 밀려 다시 온 항목은 한 번만 보여준다', () async {
      stubPages((page) async => page == 0
          ? pageOf(0)
          : FestivalPreviewPage(items: [_preview(2), _preview(3)], hasMore: false));
      final provider = await make();

      await provider.fetchNext();

      expect(ids(provider), [1, 2, 3]);
    });

    test('첫 로딩만 캐시를 쓰고, 새로고침과 더 불러오기는 서버에 묻는다', () async {
      final forced = <bool>[];
      stubPages((page) async {
        forced.add(isForcedRefreshZone);
        return pageOf(page);
      });
      final provider = await make();
      await provider.fetchNext();
      await provider.refresh(force: true);

      expect(forced, [false, true, true]);
    });

    test('목록이 비어 있어도 당겨서 새로고침하면 서버에 묻는다', () async {
      final forced = <bool>[];
      stubPages((_) async {
        forced.add(isForcedRefreshZone);
        return const FestivalPreviewPage(items: [], hasMore: false);
      });
      final provider = await make();
      await provider.refresh(force: true);

      expect(forced, [false, true]);
    });

    test('오프라인이라 저장된 목록으로 대신했으면 화면 복귀 때 다시 불러온다', () async {
      stubPages((page) async => FestivalPreviewPage(
            items: [_preview(1)],
            hasMore: false,
            isStaleFallback: requestedPages.length == 1,
          ));
      final provider = await make();

      await provider.refresh();
      expect(requestedPages, [0, 0]);

      await provider.refresh(); // 이번엔 서버에서 막 받은 목록이라 건너뛴다
      expect(requestedPages, [0, 0]);
    });
  });

  // ───────────────────────────────────────────────────
  // F. dispose
  // ───────────────────────────────────────────────────
  group('F. dispose', () {
    test('dispose 후 safeNotify가 예외 없이 동작', () async {
      stubFetch(_page(0));

      final notifier = await make();
      notifier.dispose();

      expect(notifier.isDisposed, true);
      // dispose 후 메서드 호출해도 크래시 없음
      notifier.toggleGenre('록');
    });
  });
}
