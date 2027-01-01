import 'package:dio/dio.dart' show CancelToken;
import 'package:feple/common/common.dart';
import 'package:feple/common/util/dio_error_helper.dart';
import 'package:feple/common/util/forced_refresh.dart';
import 'package:feple/common/util/request_scope.dart';
import 'package:feple/common/widget/w_error_state.dart';
import 'package:feple/common/widget/w_refreshable_center.dart';
import 'package:flutter/material.dart';

/// 한 번에 전부 받아 오는 목록 화면의 불러오기·당겨서 새로고침과
/// 로딩·에러·빈 상태 분기를 공통 처리한다. 화면은 [fetchItems]만 구현하고
/// 스켈레톤·빈 상태·항목은 각자 그린다.
mixin RefreshableListState<T, W extends StatefulWidget> on State<W> {
  Future<List<T>> fetchItems();

  List<T> items = [];
  bool isLoadingItems = true;

  /// 보여줄 목록이 없을 때의 조회 실패. 목록이 있으면 항상 null.
  Object? loadError;

  final CancelToken _cancelToken = CancelToken();
  int _latestStarted = 0;
  int _latestApplied = 0;

  @override
  void dispose() {
    if (!_cancelToken.isCancelled) _cancelToken.cancel('widget disposed');
    super.dispose();
  }

  /// 처음 진입·재시도용 — 스켈레톤을 보여주고 불러온다.
  Future<void> loadItems() {
    setState(() {
      isLoadingItems = true;
      loadError = null;
    });
    return _fetchAndApply(onError: (_) {});
  }

  /// 보던 목록을 유지한 채 다시 불러온다. 실패해도 목록은 그대로 두고 알리기만 한다.
  /// [silent]는 사용자가 요청하지 않은 새로고침용 — 실패를 알리지 않는다.
  Future<void> refreshItems({bool silent = false}) => _fetchAndApply(
        onError: (e) {
          if (!silent) context.showErrorSnackbar(fetchFailureText(e));
        },
      );

  /// 겹쳐 호출되면 먼저 온 성공은 반영하고, 더 나중에 시작한 조회가 이미 반영된
  /// 뒤에 도착한 옛 결과만 버린다.
  Future<void> _fetchAndApply({
    required void Function(Object error) onError,
  }) async {
    final request = ++_latestStarted;
    try {
      final list = await withCancelScope(_cancelToken, fetchItems);
      if (!mounted || request < _latestApplied) return;
      _latestApplied = request;
      setState(() {
        items = list;
        isLoadingItems = false;
        loadError = null;
      });
    } catch (e) {
      // 더 나중에 시작한 조회가 있으면 화면 상태는 그 결과를 보고 정한다
      if (!mounted || request != _latestStarted) return;
      debugPrint('[$W] 목록 로드 실패: $e');
      if (isLoadingItems || loadError != null) {
        setState(() {
          isLoadingItems = false;
          loadError = e;
        });
      }
      onError(e);
    }
  }

  Widget buildRefreshableBody({
    required AbstractThemeColors colors,
    required List<T> displayedItems,
    required Widget skeleton,
    required Widget emptyState,
    required Widget Function(List<T> items) listBuilder,
  }) {
    return RefreshIndicator(
      onRefresh: () => withForcedRefresh(refreshItems),
      color: colors.activate,
      child: _buildContent(displayedItems, skeleton, emptyState, listBuilder),
    );
  }

  Widget _buildContent(
    List<T> displayedItems,
    Widget skeleton,
    Widget emptyState,
    Widget Function(List<T> items) listBuilder,
  ) {
    if (isLoadingItems) return skeleton;
    final error = loadError;
    if (error != null) {
      return RefreshableCenter(
        child: ErrorState.network(error, onRetry: loadItems),
      );
    }
    if (displayedItems.isEmpty) return RefreshableCenter(child: emptyState);
    return listBuilder(displayedItems);
  }
}
