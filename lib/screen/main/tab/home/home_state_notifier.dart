import 'package:feple/common/data/preference/item/preference_item.dart';
import 'package:feple/common/data/preference/prefs.dart';
import 'package:feple/common/safe_change_notifier.dart';
import 'package:feple/common/stale_tracker.dart';
import 'package:feple/common/util/dio_error_helper.dart';
import 'package:feple/common/util/forced_refresh.dart';
import 'package:feple/injection.dart';
import 'package:feple/model/favorite_board.dart';
import 'package:feple/model/followed_artist.dart';
import 'package:feple/model/festival_model.dart';
import 'package:feple/model/order_utils.dart';
import 'package:feple/service/cache_prefetch_service.dart';
import 'package:feple/service/festival_cache_service.dart';
import 'package:feple/service/user_service.dart';
import 'package:flutter/foundation.dart';

class HomeStateNotifier extends SafeChangeNotifier {
  final _userService = sl<UserService>();
  final _cacheService = sl<FestivalCacheService>();
  final _prefetchService = sl<CachePrefetchService>();

  // 아티스트/페스티벌 섹션 각각의 좋아요·팔로우 토글·정렬 변경을 이 두 Listenable로만
  // 알려서, 홈 화면이 두 섹션을 별도 ListenableBuilder로 감쌀 수 있게 한다 — 하나만
  // 바뀌어도 전체(this)가 notifyListeners()하면 두 섹션이 다 리빌드되는 문제를 피함.
  // 전체 로드(init/loadData/retry)는 기존대로 this(top-level)로만 알림 — 화면 전체를
  // 다시 그려야 하는 시점이라 굳이 나눌 필요 없음.
  final artistsChanges = ChangeNotifier();
  final festivalsChanges = ChangeNotifier();

  final _artists = _LatestList<FollowedArtist>();
  final _festivals = _LatestList<FestivalModel>();

  List<FollowedArtist>? get artists => _artists.items;
  List<FestivalModel>? get festivals => _festivals.items;

  /// 아티스트와 페스티벌을 모두 받은 뒤에만 채워진다 — 한쪽만으로 만들면 빠진 쪽
  /// 게시판이 나중에 "새 게시판"으로 잡혀, 사용자가 꺼 둔 것까지 다시 선택된다.
  List<FavoriteBoard>? boards;

  /// 아직 못 받은 데이터가 있을 때의 실패 원인. 데이터가 이미 있는 섹션은 이 값이
  /// 있어도 데이터를 보여줘야 한다.
  Object? error;
  bool get hasError => error != null;

  bool get _isLoaded => artists != null && festivals != null;

  /// 겹친 loadData 중 마지막 것만 error를 세우게 한다.
  int _latestLoadId = 0;

  /// 진행 중인 강제 새로고침 수.
  int _forcedLoadsInFlight = 0;

  // 이미 표시 중인 데이터가 있어 화면을 에러로 덮지 않는 경우에도 갱신 실패는
  // 알려야 한다 — UI가 스낵바로 표시한 뒤 clearRefreshError()로 비우는 일회성 값.
  String? _refreshError;
  String? get refreshError => _refreshError;
  void clearRefreshError() => _refreshError = null;

  final _staleness = StaleTracker(const Duration(minutes: 5));

  List<int> artistOrder = [];
  List<int> festivalOrder = [];

  int? userId;

  String get _artistOrderKey => 'artist_order_$userId';
  String get _festivalOrderKey => 'festival_order_$userId';

  @override
  void dispose() {
    artistsChanges.dispose();
    festivalsChanges.dispose();
    super.dispose();
  }

  Future<void> init(int newUserId) async {
    userId = newUserId;
    _resetData();

    // 온보딩 직후처럼 캐시 우선 렌더를 건너뛰고 강제로 최신을 받아야 하는
    // 1회용 신호 — 읽는 즉시 해제한다. (온보딩 중에는 홈이 없어 좋아요/팔로우
    // 이벤트를 못 듣고, 스플래시가 저장한 낡은 스냅샷을 먼저 렌더하게 됨)
    final forceFlag = Prefs.pendingHomeForceRefreshFor(newUserId);
    final force = forceFlag.get();
    if (force) {
      try {
        await forceFlag.set(false);
      } catch (e) {
        // 해제 실패 시 다음 실행에서 한 번 더 강제 새로고침될 뿐 — 무해
        debugPrint('[Home] 강제 새로고침 플래그 해제 실패: $e');
      }
    }

    safeNotify();
    // 온보딩 직후엔 스냅샷 선렌더까지 건너뛴다 — 스플래시가 저장한 스냅샷이
    // 좋아요/팔로우 이전 상태라 낡았음.
    await (force
        ? loadData(skipCachedRender: true, forceNetwork: true)
        : loadData());
  }

  /// [skipCachedRender] true면 스냅샷 선렌더(_showFromCacheIfAvailable)를 건너뛰고
  /// 네트워크 결과를 기다린다. [forceNetwork] true면 유저 데이터 fetch만 SWR
  /// 메모리 캐시를 건너뛰고 실제 네트워크로 나간다 — 프리패치·스냅샷 저장 등
  /// 부수 호출까지 강제되지 않도록 강제 스코프를 fetch 구간으로만 한정한다.
  /// 실패 원인을 돌려준다(성공이면 null) — refresh()가 "화면은 그대로 두되 실패는
  /// 알릴지"를 판단하는 데 쓴다(실패해도 표시 중인 데이터가 있으면 error를 세우지
  /// 않으므로 상태 필드만으로는 구분할 수 없다).
  Future<Object?> loadData({
    bool skipCachedRender = false,
    bool forceNetwork = false,
  }) async {
    final id = userId;
    if (id == null) return null;
    final loadId = ++_latestLoadId;

    final (artistOrd, festivalOrd) = await (
      _loadOrder(_artistOrderKey),
      _loadOrder(_festivalOrderKey),
    ).wait;
    artistOrder = artistOrd;
    festivalOrder = festivalOrd;

    // 1단계: 캐시가 있으면 즉시 표시 (스플래시 프리패치 활용).
    if (!skipCachedRender) {
      await _showFromCacheIfAvailable(id);
    }

    // 2단계: 네트워크에서 최신 데이터 갱신
    try {
      final artistsRequest = _artists.startRequest();
      final festivalsRequest = _festivals.startRequest();
      final (fetchedArtists, fetchedFestivals) = await (forceNetwork
          ? _fetchForced(id)
          : _fetchUserData(id));
      // 비동기 완료 시점에 userId가 바뀌었으면 다른 init() 호출 중 — 결과 버림
      if (userId != id) return null;
      _applyArtists(id, artistsRequest, fetchedArtists);
      _applyFestivals(id, festivalsRequest, fetchedFestivals);
      _staleness.markLoaded();
      // ignore: unawaited_futures
      _prefetchService.prefetchForFestivals(fetchedFestivals);
    } catch (e) {
      if (userId != id) return null;
      debugPrint('[Home] 데이터 로드 실패: $e');
      // 이미 표시 중이면 화면을 에러로 덮지 않는다. 이 경우의 실패 알림은
      // refresh()가 담당한다 — 사용자가 직접 당긴 새로고침일 때만 알려야 해서.
      if (!_isLoaded && loadId == _latestLoadId) error = e;
      safeNotify();
      return e;
    }
    safeNotify();
    return null;
  }

  Future<(List<FollowedArtist>, List<FestivalModel>)> _fetchForced(
    int id,
  ) async {
    _forcedLoadsInFlight++;
    try {
      return await withForcedRefresh(() => _fetchUserData(id));
    } finally {
      _forcedLoadsInFlight--;
    }
  }

  void _resetData() {
    _artists.reset();
    _festivals.reset();
    boards = null;
    error = null;
  }

  // 겹친 요청 중 더 최근 것이 이미 반영됐으면 버린다 — 팔로우·찜 직전에 출발한 조회가
  // 늦게 와서 방금 추가한 항목을 지우면 안 된다. 스냅샷도 함께 저장해야 다음 실행에서
  // 옛 목록이 먼저 보이지 않는다.
  void _applyArtists(int id, int request, List<FollowedArtist> fetched) {
    if (!_artists.apply(request, fetched)) return;
    _onDataApplied();
    // ignore: unawaited_futures
    _cacheService.saveHomeArtists(id, fetched);
  }

  void _applyFestivals(int id, int request, List<FestivalModel> fetched) {
    if (!_festivals.apply(request, fetched)) return;
    _onDataApplied();
    // ignore: unawaited_futures
    _cacheService.saveHomeFestivals(id, fetched);
  }

  void _onDataApplied() {
    if (!_isLoaded) return;
    boards = _buildBoards(artists!, festivals!);
    error = null;
  }

  // 프리패치된 캐시가 있으면 즉시 렌더링 후 notify. 이미 표시 중인 데이터는 스냅샷보다
  // 최신이므로 아직 비어 있는 쪽만 채운다.
  Future<void> _showFromCacheIfAvailable(int id) async {
    if (_isLoaded) return;
    final (cachedFestivals, cachedArtists) = await (
      _cacheService.loadHomeFestivals(id),
      _cacheService.loadHomeArtists(id),
    ).wait;
    if (userId != id) return;
    if (cachedFestivals == null || cachedArtists == null) return;
    _festivals.fillIfEmpty(cachedFestivals);
    _artists.fillIfEmpty(cachedArtists);
    _onDataApplied();
    safeNotify();
  }

  /// [force] true면 항상 재요청. false면 5분 이내 로드된 데이터가 있으면 skip.
  /// force 새로고침은 Dio SWR 캐시도 건너뛴다 (당겨서 새로고침 = 실제 네트워크).
  Future<void> refresh({bool force = false}) async {
    if (!force && !_staleness.isStale && _isLoaded) return;
    // 자동 갱신은 캐시로 바로 응답받을 수 있다 — 진행 중인 강제 새로고침보다 나중에
    // 출발하면 옛 캐시가 "더 최근 조회"가 되어 서버 응답을 버리게 된다
    if (!force && _forcedLoadsInFlight > 0) return;
    Object? failure;
    try {
      failure = await loadData(forceNetwork: force);
    } catch (e) {
      // loadData의 try는 네트워크 fetch 구간만 감싸므로 순서 로드·캐시 조회
      // (SharedPreferences)에서 난 예외는 여기까지 올라온다.
      debugPrint('[Home] 새로고침 실패: $e');
      failure = e;
    }
    // 화면이 이미 데이터를 보여주고 있어 에러로 덮지 않은 실패는, 사용자가 직접
    // 당긴 새로고침(force)일 때만 스낵바로 알린다 — 앱 복귀 시 자동 갱신은 홈이
    // 보이지 않는 탭일 수도 있어 엉뚱한 화면 위에 스낵바가 뜬다.
    if (force && failure != null && !hasError) {
      _refreshError = fetchFailureText(failure);
      safeNotify();
    }
  }

  Future<void> refreshFestivals() async {
    final id = userId;
    if (id == null) return;
    // 기존 festivals 유지 — 네트워크 응답이 올 때 교체
    try {
      final request = _festivals.startRequest();
      final fetched = await _fetchFestivals(id);
      if (userId != id) return;
      _applyFestivals(id, request, fetched);
    } catch (e) {
      debugPrint('[Home] 페스티벌 갱신 실패: $e');
    }
    // isDisposed 체크: 위젯이 이미 dispose된 뒤 이 async 콜백이 늦게 완료되면
    // festivalsChanges(일반 ChangeNotifier, safeNotify 아님)에 notify가 걸려
    // "used after being disposed" 예외가 날 수 있음
    if (userId == id && !isDisposed) festivalsChanges.notifyListeners();
  }

  Future<void> refreshArtists() async {
    final id = userId;
    if (id == null) return;
    // 기존 artists 유지 — 네트워크 응답이 올 때 교체
    try {
      final request = _artists.startRequest();
      final fetched = await _fetchArtists(id);
      if (userId != id) return;
      _applyArtists(id, request, fetched);
    } catch (e) {
      debugPrint('[Home] 아티스트 갱신 실패: $e');
    }
    if (userId == id && !isDisposed) artistsChanges.notifyListeners();
  }

  // 한쪽 섹션만 실패해 있을 수 있으므로 이미 표시 중인 목록은 지우지 않는다
  Future<void> retry() async {
    error = null;
    safeNotify();
    await loadData(forceNetwork: true);
  }

  Future<void> saveArtistOrder(List<int> order) async {
    artistOrder = order;
    await _persistOrder(_artistOrderKey, order, artistsChanges.notifyListeners);
  }

  Future<void> saveFestivalOrder(List<int> order) async {
    festivalOrder = order;
    await _persistOrder(_festivalOrderKey, order, festivalsChanges.notifyListeners);
  }

  Future<void> _persistOrder(String key, List<int> order, VoidCallback notify) async {
    notify();
    try {
      await StringListPreferenceItem(
        key,
        const [],
      ).set(order.map((e) => e.toString()).toList());
    } catch (e) {
      // 화면에 반영된 순서는 이미 유효하므로 재로드 전까지는 문제없음 —
      // 다음 실행 시 순서가 저장 전으로 되돌아갈 수 있음을 로그로만 남김
      debugPrint('order persist error ($key): $e');
    }
  }

  // artists/artistOrder(또는 festivals/festivalOrder) 레퍼런스가 바뀔 때만 재계산.
  // boards 섹션이 두 Listenable을 merge해서 구독하므로, 한쪽만 바뀌어도 이 getter가
  // 둘 다 다시 호출될 수 있어 불필요한 재계산을 막기 위한 캐싱.
  final _artistOrderCache = _OrderCache<FollowedArtist>();
  final _festivalOrderCache = _OrderCache<FestivalModel>();

  List<FollowedArtist>? get orderedArtists {
    final source = artists;
    if (source == null) return null;
    return _artistOrderCache.resolve(
      source,
      artistOrder,
      () => applyOrder(source, artistOrder, (x) => x.id),
    );
  }

  List<FestivalModel>? get orderedFestivals {
    final source = festivals;
    if (source == null) return null;
    return _festivalOrderCache.resolve(source, festivalOrder, () {
      final ordered = applyOrder(source, festivalOrder, (x) => x.id);
      return [
        ...ordered.where((f) => !f.isEnded),
        ...ordered.where((f) => f.isEnded),
      ];
    });
  }

  @visibleForTesting
  List<T> applyOrder<T>(List<T> items, List<int> order, int Function(T) getId) =>
      reorderById(items, order, getId);

  Future<List<int>> _loadOrder(String key) async {
    // 저장값이 손상됐을 수 있으므로 파싱 불가 항목은 조용히 스킵 —
    // int.parse는 던져서 loadData 전체(네트워크 로드 포함)를 실패시킴
    final saved = StringListPreferenceItem(key, const []).get();
    return saved
        .map(int.tryParse)
        .whereType<int>()
        .toList();
  }

  // record의 .wait는 원본 예외를 ParallelWaitError로 감싸 연결 오류를 구분할 수 없게
  // 한다 — Future.wait는 원본을 그대로 던진다
  Future<(List<FollowedArtist>, List<FestivalModel>)> _fetchUserData(
    int userId,
  ) async {
    final artistsFuture = _fetchArtists(userId);
    final festivalsFuture = _fetchFestivals(userId);
    await Future.wait([artistsFuture, festivalsFuture]);
    return (await artistsFuture, await festivalsFuture);
  }

  Future<List<FollowedArtist>> _fetchArtists(int userId) async =>
      _userService.fetchFollowingArtists(userId);

  Future<List<FestivalModel>> _fetchFestivals(int userId) async =>
      _userService.fetchLikedFestivals(userId);

  List<FavoriteBoard> _buildBoards(
    List<FollowedArtist> artists,
    List<FestivalModel> festivals,
  ) {
    return [
      ...artists.map(
        (artist) => FavoriteBoard(
          boardId: 'artist_${artist.id}',
          type: FavoriteBoardType.artist,
          entityId: artist.id,
          entityName: artist.name,
          entityNameEn: artist.nameEn,
          imageUrl: artist.profileImageUrl,
        ),
      ),
      ...festivals.map(
        (festival) => FavoriteBoard(
          boardId: 'festival_${festival.id}',
          type: FavoriteBoardType.festival,
          entityId: festival.id,
          entityName: festival.title,
          entityNameEn: festival.titleEn,
          imageUrl: festival.posterUrl,
        ),
      ),
    ];
  }
}

/// 겹친 조회 중 가장 최근에 출발한 응답이 남도록 하는 목록.
/// 나중 조회가 실패하면 먼저 출발한 응답이라도 반영한다.
class _LatestList<T> {
  List<T>? items;
  int _lastRequest = 0;
  int _appliedRequest = 0;

  int startRequest() => ++_lastRequest;

  /// 더 최근에 출발한 응답이 이미 반영돼 있으면 버리고 false를 돌려준다.
  bool apply(int request, List<T> fetched) {
    if (request <= _appliedRequest) return false;
    _appliedRequest = request;
    items = fetched;
    return true;
  }

  void fillIfEmpty(List<T> cached) => items ??= cached;

  /// 비우고, 이미 출발한 조회의 응답도 받지 않는다.
  void reset() {
    items = null;
    _appliedRequest = _lastRequest;
  }
}

/// source/order 레퍼런스가 이전과 동일하면 재계산 없이 캐시된 결과를 반환.
/// [HomeStateNotifier.orderedArtists]/[orderedFestivals]에서 공용으로 사용.
class _OrderCache<T> {
  List<T>? _source;
  List<int>? _order;
  List<T>? _result;

  List<T> resolve(List<T> source, List<int> order, List<T> Function() compute) {
    if (identical(_source, source) && identical(_order, order)) {
      return _result!;
    }
    _source = source;
    _order = order;
    return _result = compute();
  }
}
