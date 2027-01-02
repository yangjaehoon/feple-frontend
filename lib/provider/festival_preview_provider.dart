import 'package:dio/dio.dart' show CancelToken;
import 'package:feple/common/constant/api_constants.dart';
import 'package:feple/common/constant/app_dimensions.dart';
import 'package:feple/common/safe_change_notifier.dart';
import 'package:feple/common/stale_tracker.dart';
import 'package:feple/common/util/debouncer.dart';
import 'package:feple/common/util/dio_error_helper.dart';
import 'package:feple/common/util/forced_refresh.dart';
import 'package:feple/common/util/request_scope.dart';
import 'package:feple/model/festival_preview_page.dart';
import 'package:feple/service/festival_service.dart';
import 'package:flutter/material.dart';

import '../model/festival_preview.dart';

class FestivalPreviewProvider extends SafeChangeNotifier {
  FestivalPreviewProvider(this._service) {
    refresh();
  }

  final FestivalService _service;

  final List<FestivalPreview> _items = [];
  List<FestivalPreview> _cachedItems = const [];
  // context.select 비교가 참조 동등성을 사용하므로, items 내용이 바뀔 때만 새 참조 생성
  List<FestivalPreview> get items => _cachedItems;

  // 불변 Set으로 유지 — 참조가 바뀔 때만 context.select가 재빌드하도록
  Set<String> _selectedGenres = const {};
  Set<String> _selectedRegions = const {};
  Set<String> _selectedAgeRestrictions = const {};
  Set<String> get selectedGenres => _selectedGenres;
  Set<String> get selectedRegions => _selectedRegions;
  Set<String> get selectedAgeRestrictions => _selectedAgeRestrictions;
  bool get hasActiveFilters =>
      _selectedGenres.isNotEmpty ||
      _selectedRegions.isNotEmpty ||
      _selectedAgeRestrictions.isNotEmpty;

  bool _isLoading = false;
  bool get isLoading => _isLoading;
  bool _isLoadingMore = false;
  bool get isLoadingMore => _isLoadingMore;
  Object? _error;
  Object? get error => _error;
  // page 0 refresh 실패 + 기존 아이템 있을 때 설정 — UI가 snackbar로 표시 후 clearRefreshError() 호출
  String? _refreshError;
  String? get refreshError => _refreshError;

  void clearRefreshError() => _refreshError = null;

  // 마지막 "더 불러오기"의 실패 원인. 다음 요청을 시작할 때 비운다.
  Object? _loadMoreError;
  Object? get loadMoreError => _loadMoreError;

  /// 스크롤 등으로 다음 페이지를 자동으로 불러와도 되는지. 실패한 뒤에는 사용자가 다시
  /// 시도할 때까지 멈춘다 — 아니면 오프라인에서 요청과 오류 안내가 끝없이 반복된다.
  bool get canAutoLoadMore => _hasMore && !_isFetching && _loadMoreError == null;

  // 다음에 받을 페이지 번호
  int _page = 0;
  static const _size = ApiConstants.defaultPageSize;
  bool _hasMore = true;
  bool get hasMore => _hasMore;

  final _staleness = StaleTracker(const Duration(minutes: 5));

  // 연속 필터 변경 시 마지막 변경 후 debounceFilter(400ms) 뒤에만 API 호출
  final _filterDebounce = Debouncer(AppDimens.debounceFilter);

  // 새 요청(새로고침·필터 변경)이 시작되면 앞선 요청의 늦은 응답이 결과를 덮어쓰지
  // 않도록 가드. (mock 기반 단위 테스트처럼 취소를 존중하지 않는 fetch 경로에서도 동작)
  int _requestId = 0;
  bool _isFetching = false;
  bool _isFetchingFirstPage = false;

  // 대체된 요청은 결과를 무시할 뿐 아니라 실제 네트워크 요청도 중단한다.
  CancelToken _fetchToken = CancelToken();

  void _toggleInSet(
    Set<String> current,
    String value,
    void Function(Set<String>) assign,
  ) {
    final updated = current.contains(value)
        ? current.where((e) => e != value).toSet()
        : {...current, value};
    assign(Set.unmodifiable(updated));
    _scheduleFetch();
  }

  void toggleGenre(String genre) =>
      _toggleInSet(_selectedGenres, genre, (s) => _selectedGenres = s);
  void toggleRegion(String region) =>
      _toggleInSet(_selectedRegions, region, (s) => _selectedRegions = s);
  void toggleAgeRestriction(String ageRestriction) => _toggleInSet(
    _selectedAgeRestrictions,
    ageRestriction,
    (s) => _selectedAgeRestrictions = s,
  );

  void clearFilters() {
    _selectedGenres = const {};
    _selectedRegions = const {};
    _selectedAgeRestrictions = const {};
    _scheduleFetch();
  }

  void _scheduleFetch() {
    _filterDebounce.run(_clearAndFetch);
    safeNotify(); // 칩 상태 즉시 반영
  }

  // 필터 변경 확정 후: 즉시 목록 비우고 재요청
  void _clearAndFetch() {
    _items.clear();
    _cachedItems = const [];
    _page = 0;
    _hasMore = true;
    _load(firstPage: true);
  }

  /// [force] true면 항상 재요청. false면 첫 페이지를 받는 중이거나 5분 이내 데이터가
  /// 있으면 skip. 당겨서 새로고침은 force: true, 화면 복귀 후 자동 호출은 force: false.
  Future<void> refresh({bool force = false}) async {
    if (!force &&
        (_isFetchingFirstPage || (_items.isNotEmpty && !_staleness.isStale))) {
      return;
    }
    await _load(firstPage: true, force: force);
  }

  /// 다음 페이지를 이어 받는다. 아직 받은 페이지가 없으면 첫 페이지를 받는다.
  Future<void> fetchNext() async {
    if (_isFetching || !_hasMore) return;
    await _load(firstPage: _page == 0);
  }

  /// 진행 중이던 요청을 대체해 한 페이지를 받는다. 목록과 [_page]는 성공했을 때만
  /// 바꾼다 — 새로고침이 실패해도 보던 목록에서 그대로 이어 불러올 수 있어야 한다.
  Future<void> _load({required bool firstPage, bool force = false}) async {
    final requestId = ++_requestId;
    _fetchToken.cancel();
    final token = _fetchToken = CancelToken();
    _isFetching = true;
    _isFetchingFirstPage = firstPage;
    // 아이템이 없을 때만 전체 로딩 스피너 표시 (items가 있으면 기존 데이터 유지)
    _isLoading = firstPage && _items.isEmpty;
    _isLoadingMore = !firstPage;
    _error = null;
    _loadMoreError = null;
    safeNotify();

    try {
      final result = await withCancelScope(
        token,
        () => _fetchPage(
          firstPage ? 0 : _page,
          skipCache: force || _items.isNotEmpty,
        ),
      );
      if (requestId != _requestId) return;
      _applyPage(result, firstPage: firstPage);
    } catch (e) {
      if (isRequestCancelled(e) || requestId != _requestId) return;
      debugPrint('festival preview error: $e');
      _applyFailure(e, firstPage: firstPage);
    } finally {
      // 대체됐다면 로딩 상태는 새 요청이 소유한다.
      if (requestId == _requestId) {
        _isFetching = false;
        _isFetchingFirstPage = false;
        _isLoading = false;
        _isLoadingMore = false;
        safeNotify();
      }
    }
  }

  /// 보여줄 목록이 이미 있으면 [skipCache]로 부른다 — 새로고침에 옛 목록이 오거나,
  /// 새로 받은 첫 페이지 뒤에 예전에 저장된 페이지가 붙어 항목이 빠지거나 겹친다.
  Future<FestivalPreviewPage> _fetchPage(int page, {required bool skipCache}) {
    Future<FestivalPreviewPage> fetch() => _service.fetchPreviews(
          page: page,
          size: _size,
          includeEnded: true,
          genres: _selectedGenres.toList(),
          regions: _selectedRegions.toList(),
          ageRestrictions: _selectedAgeRestrictions.toList(),
        );
    return skipCache ? withForcedRefresh(fetch) : fetch();
  }

  void _applyPage(FestivalPreviewPage result, {required bool firstPage}) {
    if (firstPage) {
      _items.clear();
      _page = 0;
      // 연결이 돌아온 뒤 화면 복귀 때 다시 받도록, 대신 쓴 옛 목록은 최신으로 치지 않는다
      if (!result.isStaleFallback) _staleness.markLoaded();
    }
    // 그사이 페스티벌이 등록되면 페이지 경계가 밀려 이미 받은 항목이 다시 온다
    final shownIds = _items.map((f) => f.id).toSet();
    _items.addAll(result.items.where((f) => !shownIds.contains(f.id)));
    _cachedItems = List.unmodifiable(_items);
    _hasMore = result.hasMore;
    _page += 1;
    _refreshError = null;
  }

  void _applyFailure(Object e, {required bool firstPage}) {
    if (_items.isEmpty) {
      _error = e;
      return;
    }
    if (!firstPage) _loadMoreError = e;
    // 기존 데이터 유지, 새로고침/더 불러오기 실패 알림 (snackbar용 일회성 플래그)
    // — 항상 알려야 "더 불러오기"만 조용히 실패하는 비대칭을 피할 수 있음
    _refreshError = fetchFailureText(e);
  }

  @override
  void dispose() {
    _filterDebounce.dispose();
    _fetchToken.cancel();
    super.dispose();
  }
}
