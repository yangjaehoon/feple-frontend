import 'package:feple/common/app_events.dart';
import 'package:feple/common/dart/extension/datetime_extension.dart';
import 'package:feple/common/safe_change_notifier.dart';
import 'package:feple/common/util/dio_error_helper.dart';
import 'package:feple/model/timetable_entry.dart';
import 'package:feple/service/artist_follow_service.dart';
import 'package:feple/service/festival_timetable_fetcher.dart';
import 'package:flutter/foundation.dart';

class TimetableNotifier extends SafeChangeNotifier {
  final int festivalId;
  int? userId;
  final FestivalTimetableFetcher _festivalService;
  final ArtistFollowService _followService;

  List<TimetableEntry> entries = [];
  Set<String> followedNames = {};
  bool isLoading = true;
  Object? error;
  bool _hasLoaded = false;

  // refresh() 실패 시 설정 — UI가 snackbar로 표시 후 clearRefreshError() 호출 (일회성)
  String? refreshError;
  void clearRefreshError() => refreshError = null;

  List<String> dates = [];
  String? selectedDate;

  TimetableRange? _cachedRange;
  TimetableRange get range =>
      _cachedRange ??= computeTimetableRange(entries, selectedDate);

  bool get hasEntries => range.filtered.isNotEmpty;
  List<String> get stages => range.stages;
  List<TimetableEntry> get filteredEntries => range.filtered;
  int get startHour => range.startHour;
  int get endHour => range.endHour;

  TimetableNotifier({
    required this.festivalId,
    this.userId,
    required String startDate,
    required String endDate,
    required FestivalTimetableFetcher festivalService,
    required ArtistFollowService followService,
  }) : _festivalService = festivalService,
       _followService = followService {
    _buildDates(startDate, endDate);
    AppEvents.artistFollowChanged.addListener(_onFollowChanged);
  }

  @override
  void dispose() {
    AppEvents.artistFollowChanged.removeListener(_onFollowChanged);
    super.dispose();
  }

  /// 화면을 연 뒤 로그인하는 등 계정이 바뀌면 팔로우 하이라이트를 그 계정 기준으로 바꾼다.
  Future<void> updateUser(int? newUserId) async {
    if (newUserId == userId) return;
    userId = newUserId;
    // 새 계정의 목록을 못 불러와도 이전 계정의 팔로우 표시가 남지 않게 먼저 비운다
    followedNames = {};
    await _refreshFollowedNames();
  }

  // 다른 화면에서 팔로우 상태가 바뀌면 타임테이블의 팔로우 하이라이트도 갱신 —
  // 전체 타임테이블을 다시 불러올 필요 없이 팔로우 이름 목록만 재조회.
  void _onFollowChanged() {
    if (userId == null) return;
    _refreshFollowedNames();
  }

  Future<void> _refreshFollowedNames() async {
    final requestedFor = userId;
    final followed = await _tryFetchFollowedNames();
    if (followed == null || requestedFor != userId) return;
    followedNames = followed;
    // range는 entries/selectedDate만으로 계산되므로 followedNames 변경으로
    // 다시 만들 필요가 없다 — 하이라이트는 화면이 followedNames를 직접 본다
    safeNotify();
  }

  void _buildDates(String startDate, String endDate) {
    if (startDate.isEmpty) return;
    try {
      final start = DateTime.parse(startDate);
      final end = endDate.isNotEmpty ? DateTime.parse(endDate) : start;
      for (var d = start; !d.isAfter(end); d = d.add(const Duration(days: 1))) {
        dates.add(d.toYMD);
      }
      if (dates.isNotEmpty) {
        final today = DateTime.now().toYMD;
        selectedDate = dates.contains(today) ? today : dates.first;
      }
    } catch (e) {
      // dates가 비어 hasEntries가 false가 되면 화면은 "일정 없음"으로 보이는데,
      // 실제로는 날짜 파싱 오류다 — error를 남겨 fetch() 실패와 동일하게 구분되게 한다
      debugPrint('[Timetable] date parse failed: $e');
      error = e;
    }
  }

  Future<void> fetch() async {
    try {
      await _fetchAndApply();
      safeNotify();
    } catch (e) {
      debugPrint('timetable fetch error: $e');
      error = e;
      isLoading = false;
      safeNotify();
    }
  }

  /// Pull-to-refresh용 — 실패해도 이미 보이는 일정은 지우지 않고, 실패 사실만
  /// refreshError로 알려 UI가 snackbar를 띄울 수 있게 한다.
  Future<void> refresh() async {
    try {
      await _fetchAndApply();
    } catch (e) {
      debugPrint('timetable refresh error: $e');
      if (!_hasLoaded) {
        error = e;
        isLoading = false;
      }
      refreshError = fetchFailureText(e);
    }
    safeNotify();
  }

  Future<void> _fetchAndApply() async {
    final requestedFor = userId;
    // record의 .wait는 원본 예외를 ParallelWaitError로 감싸 연결 오류를 구분할 수 없게
    // 한다 — 던지지 않는 팔로우 조회를 먼저 시작해 두고 차례로 기다린다
    final followedFuture = _tryFetchFollowedNames();
    final list = await _festivalService.fetchTimetable(festivalId);
    final followed = await followedFuture;

    entries = list;
    // 팔로우 조회가 실패했거나 기다리는 사이 계정이 바뀌었으면 이미 가진 것을 쓴다
    if (followed != null && requestedFor == userId) followedNames = followed;
    isLoading = false;
    _hasLoaded = true;
    error = null; // _buildDates 실패로 남아있었을 수 있는 이전 에러 상태 정리
    _cachedRange = computeTimetableRange(entries, selectedDate);
  }

  /// 팔로우 목록은 하이라이트용 부가 정보라, 실패해도 던지지 않고 null을 돌려준다.
  Future<Set<String>?> _tryFetchFollowedNames() async {
    if (userId == null) return {};
    try {
      return await _followService.fetchFollowedArtistNames(userId!);
    } catch (e) {
      debugPrint('[Timetable] fetchFollowedArtists failed: $e');
      return null;
    }
  }

  void selectDate(String? date) {
    selectedDate = date;
    _cachedRange = computeTimetableRange(entries, selectedDate);
    safeNotify();
  }

  Future<void> retry() async {
    error = null;
    isLoading = true;
    safeNotify();
    await fetch();
  }

  // FestivalTimetable의 startDate/endDate가 뒤늦게(상위 화면의 상세 재조회로)
  // 갱신되면 날짜 탭도 다시 계산해야 한다 — entries 자체는 festivalId만으로
  // 조회되므로 재조회는 불필요, 날짜 목록만 다시 만든다.
  void updateDateRange(String startDate, String endDate) {
    final previousSelected = selectedDate;
    dates = [];
    error = null;
    _buildDates(startDate, endDate);
    if (previousSelected != null && dates.contains(previousSelected)) {
      selectedDate = previousSelected;
    }
    _cachedRange = null;
    safeNotify();
  }
}
