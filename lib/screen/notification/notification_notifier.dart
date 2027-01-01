import 'dart:async';
import 'dart:collection';
import 'dart:math';

import 'package:easy_localization/easy_localization.dart';
import 'package:feple/common/constant/api_constants.dart';
import 'package:feple/common/safe_change_notifier.dart';
import 'package:feple/common/stale_tracker.dart';
import 'package:feple/common/util/forced_refresh.dart';
import 'package:feple/injection.dart';
import 'package:feple/model/notification_model.dart';
import 'package:feple/model/notification_page.dart';
import 'package:feple/service/notification_feedable.dart';
import 'package:flutter/foundation.dart';

export 'package:feple/service/notification_feedable.dart'
    show NotificationFilter;

class NotificationNotifier extends SafeChangeNotifier {
  final _service = sl<NotificationFeedable>();

  List<NotificationModel> _items = [];
  bool isLoading = true;
  bool hasError = false;
  Object? error;
  bool isLoadingMore = false;
  bool _hasMore = true;
  int _page = 0;
  NotificationFilter filter = NotificationFilter.all;

  // 필터 변경·새로고침이 앞선 조회보다 먼저 끝나면, 늦게 도착한 이전 응답이 다른
  // 필터의 알림으로 목록을 덮어쓴다 — 세대 번호가 바뀐 응답은 버린다.
  int _fetchGeneration = 0;

  // 마지막 조회 뒤 서버에서 지운 개수. 지운 만큼 서버의 페이지가 앞으로 당겨지므로
  // 그대로 다음 페이지를 부르면 그 수만큼 건너뛰게 된다.
  int _deletedSinceFetch = 0;

  // 삭제 요청과 다음 페이지 조회가 겹치면 어느 쪽이 먼저 반영됐는지 알 수 없다 —
  // 조회는 진행 중인 삭제를 기다리고, 조회 중에 삭제가 시작됐으면 다시 받는다.
  Future<void> _deletesInFlight = Future.value();
  int _deleteRequestCount = 0;

  // 마지막으로 받은 페이지의 끝 알림 — 밀린 페이지에서 이어받을 위치를 찾는다
  int? _lastFetchedId;

  // 이보다 적게 남으면 화면을 못 채워 스크롤로는 다음 페이지를 부를 수 없다.
  static const _refillThreshold = 10;

  // 원위치 복원용: id → 제거 당시 인덱스와 필터
  final Map<int, ({int index, NotificationFilter filter})> _savedPositions = {};

  // 전체 삭제 실행취소용: 삭제 직전 목록과 당시 필터
  ({List<NotificationModel> items, NotificationFilter filter})? _savedAll;

  // confirmDismiss/confirmDeleteAll의 서버 삭제가 실패했을 때 설정 — UI가
  // snackbar로 표시 후 clearDeleteError() 호출 (일회성)
  String? _deleteError;
  String? get deleteError => _deleteError;
  void clearDeleteError() => _deleteError = null;

  final _staleness = StaleTracker(const Duration(minutes: 3));

  // 화면 재진입 시 새 Notifier 인스턴스가 만들어지므로, 서버 삭제가 아직
  // 확정되지 않은(실행취소 대기 중인) 항목은 인스턴스가 아닌 클래스 레벨로
  // 추적해야 재조회 목록에서도 계속 숨길 수 있다.
  static final Set<int> _pendingDeleteIds = {};

  // 전체 삭제의 실행취소를 기다리는 중. 불러오지 않은 알림까지 지워질 예정이라
  // id로는 다 가릴 수 없어, 이 동안 조회한 알림은 모두 숨긴다.
  static bool _isDeleteAllPending = false;

  @visibleForTesting
  static void resetPendingDeletesForTest() {
    _pendingDeleteIds.clear();
    _isDeleteAllPending = false;
  }

  // UnmodifiableListView는 복사가 아니라 래퍼라 build마다 만들어도 O(1)이다
  // (List.unmodifiable은 매번 알림 수만큼 복사본을 만든다).
  List<NotificationModel> get items => UnmodifiableListView(_items);
  bool get hasUnread => _items.any((n) => !n.read);

  // AppBar의 "모두 읽음" 아이콘·필터 칩 선택 상태는 리스트 전체와 무관하게
  // 독립적으로 구독되도록 ValueNotifier로 분리 — ValueNotifier는 실제 값이
  // 바뀔 때만 notify하므로, 알림 하나를 읽음 처리해도(다른 안 읽은 알림이
  // 남아있는 한 hasUnread는 안 바뀜) AppBar·필터 칩까지 매번 리빌드되지 않음.
  final hasUnreadNotifier = ValueNotifier<bool>(false);
  final filterNotifier = ValueNotifier<NotificationFilter>(NotificationFilter.all);

  @override
  void dispose() {
    hasUnreadNotifier.dispose();
    filterNotifier.dispose();
    super.dispose();
  }

  void _notify() {
    // isDisposed 체크: 위젯이 이미 dispose된 뒤 markRead 등의 async 콜백이
    // 늦게 완료되면 hasUnreadNotifier/filterNotifier(일반 ValueNotifier,
    // safeNotify 아님)에 값을 대입하다 "used after being disposed" 예외가 날 수 있음
    if (!isDisposed) {
      hasUnreadNotifier.value = hasUnread;
      filterNotifier.value = filter;
    }
    safeNotify();
  }

  Future<void> load() async {
    final generation = _startFetch();
    final deletedBefore = _deletedSinceFetch;
    isLoading = true;
    hasError = false;
    _hasMore = true;
    _items = [];
    _notify();
    try {
      final result = await _service.fetchPage(0, filter: filter);
      if (generation != _fetchGeneration) return;
      _applyFirstPage(result, deletedBefore);
    } catch (e) {
      if (generation != _fetchGeneration) return;
      hasError = true;
      error = e;
    }
    isLoading = false;
    _notify();
  }

  /// 실패 시 예외를 그대로 던진다 — 당겨서 새로고침 호출부가 스낵바로 알린다.
  /// 반면 앱 복귀 같은 자동 갱신 경로는 [refreshSilently]를 써야 한다.
  Future<void> refresh({bool force = false}) async {
    // 첫 조회가 도는 중이면 그 결과를 버리는 대신 처음부터 다시 받는다 —
    // 로딩 표시와 실패 화면은 load()가 맡는다.
    if (isLoading) return load();
    if (!force && _items.isNotEmpty && !_staleness.isStale) return;
    final generation = _startFetch();
    final deletedBefore = _deletedSinceFetch;
    try {
      final result = await _service.fetchPage(0, filter: filter);
      if (generation != _fetchGeneration) return;
      _applyFirstPage(result, deletedBefore);
      _notify();
    } catch (_) {
      // 그 사이 다른 조회가 시작됐으면 이 실패는 알릴 필요가 없다
      if (generation != _fetchGeneration) return;
      _notify(); // 이 조회가 중단시킨 추가 로드의 로딩 표시를 지운다
      rethrow;
    }
  }

  /// 사용자가 요청하지 않은 자동 갱신용 — 실패해도 기존 목록을 그대로 두고
  /// 조용히 넘어간다. 그냥 refresh()를 부르면 예외가 리스너 콜백 밖으로
  /// 빠져나가 unhandled async error가 된다.
  Future<void> refreshSilently({bool force = false}) async {
    try {
      await refresh(force: force);
    } catch (e) {
      debugPrint('[Notification] 자동 갱신 실패: $e');
    }
  }

  /// 새 목록 조회를 시작한다 — 진행 중이던 조회와 추가 로드의 결과는 버려진다.
  int _startFetch() {
    isLoadingMore = false;
    return ++_fetchGeneration;
  }

  void _applyFirstPage(NotificationPage result, int deletedBefore) {
    _items = _excludePendingDeletes(result.items);
    _hasMore = result.hasMore;
    _page = 1;
    _lastFetchedId = result.items.lastOrNull?.id;
    // 조회 중에 지운 것은 응답에 반영됐는지 알 수 없어 남겨 둔다 — 많이 세면
    // 이미 받은 페이지를 한 번 더 확인할 뿐이지만, 적게 세면 알림을 건너뛴다.
    _deletedSinceFetch -= deletedBefore;
    hasError = false;
    _staleness.markLoaded();
  }

  Future<void> loadMore() async {
    if (isLoadingMore || !_hasMore || isLoading || _isDeleteAllPending) return;
    final generation = _fetchGeneration;
    isLoadingMore = true;
    _notify();
    try {
      // 이미 받은 알림뿐인 페이지면 이어서 다음 페이지를 확인한다
      var isDone = false;
      while (!isDone && generation == _fetchGeneration) {
        isDone = await _appendNextPage(generation);
      }
    } catch (e) {
      // 추가 로드 실패는 무시 — 다음 스크롤 시 재시도
      debugPrint('notification loadMore error: $e');
    } finally {
      if (generation == _fetchGeneration) {
        isLoadingMore = false;
        _notify();
      }
    }
  }

  /// 다음 페이지를 붙인다. 새 알림이 생겼거나 더 받을 것이 없으면 true.
  Future<bool> _appendNextPage(int generation) async {
    await _deletesInFlight;
    if (generation != _fetchGeneration) return true;
    const size = ApiConstants.defaultPageSize;
    final requestsBefore = _deleteRequestCount;
    final deletedBefore = _deletedSinceFetch;
    final page = max(0, _page * size - deletedBefore) ~/ size;
    // 전에 저장된 페이지를 받으면 그 뒤 도착한 알림 수만큼 목록이 어긋난다
    final result = await withForcedRefresh(
        () => _service.fetchPage(page, filter: filter));
    if (generation != _fetchGeneration) return true;
    if (requestsBefore != _deleteRequestCount) return false;
    _deletedSinceFetch -= deletedBefore;
    _page = page + 1;
    _hasMore = result.hasMore;
    final added = _excludePendingDeletes(_itemsAfterLoaded(result.items));
    _items = [..._items, ...added];
    _lastFetchedId = result.items.lastOrNull?.id ?? _lastFetchedId;
    return added.isNotEmpty || !_hasMore;
  }

  /// [fetched]에서 이미 받은 알림 뒤에 이어지는 부분만 남긴다. 앞쪽에 섞인 새 알림은
  /// 목록 끝에 붙으면 순서가 틀어지므로 다음 새로고침에 맡긴다.
  List<NotificationModel> _itemsAfterLoaded(List<NotificationModel> fetched) {
    final loadedIds = _items.map((n) => n.id).toSet();
    final lastIndex = fetched.indexWhere((n) => n.id == _lastFetchedId);
    return fetched
        .skip(lastIndex + 1)
        .where((n) => !loadedIds.contains(n.id))
        .toList();
  }

  void setFilter(NotificationFilter filter) {
    if (this.filter == filter) return;
    this.filter = filter;
    unawaited(load());
  }

  Future<void> markRead(NotificationModel item) async {
    final index = _items.indexWhere((n) => n.id == item.id);
    if (index < 0 || item.read) return;
    _items[index] = item.copyWithRead();
    _notify();
    try {
      await _service.markRead(item.id);
    } catch (e) {
      debugPrint('markRead error: $e');
      final rollbackIndex = _items.indexWhere((n) => n.id == item.id);
      if (rollbackIndex >= 0) {
        _items[rollbackIndex] = item;
        _notify();
      }
    }
  }

  /// 필터와 상관없이 모든 알림을 읽음 처리한다. 저장에 실패하면 false.
  Future<bool> markAllRead() async {
    final unreadItems = {
      for (final n in _items)
        if (!n.read) n.id: n,
    };
    if (unreadItems.isEmpty) return true;
    _items = _items.map((n) => n.read ? n : n.copyWithRead()).toList();
    _notify();
    try {
      await _service.markAllRead();
      return true;
    } catch (e) {
      debugPrint('[Notification] markAllRead error: $e');
      // 그 사이 필터가 바뀌었을 수 있어 목록을 통째로 되돌리지 않는다
      _items = _items.map((n) => unreadItems[n.id] ?? n).toList();
      _notify();
      return false;
    }
  }

  List<NotificationModel> _excludePendingDeletes(List<NotificationModel> items) {
    if (_isDeleteAllPending) return [];
    if (_pendingDeleteIds.isEmpty) return items;
    return items.where((n) => !_pendingDeleteIds.contains(n.id)).toList();
  }

  /// 실행취소를 누를 수 있는 삭제가 남아 있는지 — 이때 다른 스낵바를 띄우면
  /// 실행취소 스낵바가 닫히면서 삭제가 확정된다.
  bool get hasUndoableDelete => _savedPositions.isNotEmpty || _savedAll != null;

  // 실행취소 지원: 로컬에서 제거하고 원래 인덱스 저장
  void removeLocally(NotificationModel item) {
    final index = _items.indexWhere((n) => n.id == item.id);
    if (index < 0) return;
    _savedPositions[item.id] = (index: index, filter: filter);
    _pendingDeleteIds.add(item.id);
    _items.removeAt(index);
    _notify();
    if (_items.length < _refillThreshold) unawaited(loadMore());
  }

  void undoDismiss(NotificationModel item) {
    if (_items.any((n) => n.id == item.id)) return;
    _pendingDeleteIds.remove(item.id);
    _restore(item);
    _notify();
  }

  /// 지웠던 알림을 제자리에 되돌린다. 그 사이 필터를 바꿨으면 지금 목록에 속하는
  /// 알림인지 알 수 없어 목록을 다시 받는다.
  void _restore(NotificationModel item) {
    final saved = _savedPositions.remove(item.id);
    final index = saved?.index ?? 0;
    if (_isDeleteAllPending) {
      // 지금 목록은 비어 있어야 한다 — 전체 삭제를 취소할 때 함께 되돌아오게 한다
      final all = _savedAll?.items;
      all?.insert(index <= all.length ? index : 0, item);
      return;
    }
    if (saved != null && saved.filter != filter) {
      if (!isDisposed) unawaited(refreshSilently(force: true));
      return;
    }
    if (_items.any((n) => n.id == item.id)) return;
    _items.insert(index <= _items.length ? index : 0, item);
  }

  Future<void> confirmDismiss(NotificationModel item) async {
    try {
      _deleteRequestCount++;
      final request =
          _service.delete(item.id).then((_) => _deletedSinceFetch++);
      _deletesInFlight = Future.wait([
        _deletesInFlight,
        request.then((_) {}, onError: (Object _) {}),
      ]);
      await request;
      _savedPositions.remove(item.id);
    } catch (e) {
      debugPrint('[Notification] delete 실패: $e');
      // 서버 삭제가 실패했는데 로컬에서만 지워진 채로 두면, pendingDeleteIds가
      // finally에서 정리되므로 다음 재조회 때 서버에 남아있던 항목이 예고 없이
      // 다시 나타난다 — 실패 시 즉시 화면에 복원하고 사용자에게 알린다
      _pendingDeleteIds.remove(item.id);
      _restore(item);
      _deleteError = 'delete_failed'.tr();
    } finally {
      _pendingDeleteIds.remove(item.id);
      _notify();
    }
  }

  // 실행취소 지원: 개별 삭제(removeLocally/undoDismiss/confirmDismiss)와
  // 동일하게 로컬에서 먼저 비우고, 실행취소 스낵바가 끝난 뒤에만 서버에서
  // 실제 삭제를 확정한다 — 전체 삭제는 개별 삭제보다 되돌릴 수 없는 피해가
  // 크므로 같은 안전장치를 반드시 제공해야 함
  void removeAllLocally() {
    _startFetch();
    _savedAll = (items: List.of(_items), filter: filter);
    _isDeleteAllPending = true;
    _items = [];
    _notify();
  }

  void undoDeleteAll() {
    if (_savedAll == null) return;
    _isDeleteAllPending = false;
    _restoreAll();
    _notify();
  }

  void _restoreAll() {
    final saved = _savedAll;
    _savedAll = null;
    if (saved == null) return;
    if (saved.filter == filter) {
      _items = saved.items;
      hasError = false;
    } else if (!isDisposed) {
      unawaited(load());
    }
  }

  Future<void> confirmDeleteAll() async {
    try {
      await _service.deleteAll();
      _isDeleteAllPending = false;
      _savedAll = null;
      _hasMore = false;
      // 삭제 전에 출발한 조회가 지운 알림을 들고 돌아올 수 있다
      if (isLoading && !isDisposed) {
        unawaited(load());
      } else {
        _startFetch();
      }
    } catch (e) {
      debugPrint('[Notification] deleteAll 실패: $e');
      // 전체 삭제가 서버에서 실패했는데 로컬은 이미 비어있는 채로 두면, 다음
      // 재조회 때 서버에 남아있던 항목들이 예고 없이 다시 나타난다 — 실패 시
      // 즉시 화면에 복원하고 사용자에게 알린다
      _isDeleteAllPending = false;
      _restoreAll();
      _deleteError = 'delete_failed'.tr();
    }
    _notify();
  }
}
