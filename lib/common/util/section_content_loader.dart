import 'dart:async';

import 'package:dio/dio.dart' show CancelToken;
import 'package:feple/common/util/forced_refresh.dart';
import 'package:feple/common/util/refresh_coordinator.dart';
import 'package:feple/common/util/request_scope.dart';
import 'package:flutter/widgets.dart';

/// 한 번 보여준 내용을 유지하면서 새로고침하는 섹션.
///
/// 앱 복귀·탭 진입처럼 사용자가 요청하지 않은 새로고침이 잦은 화면에서 쓴다 —
/// 새로고침 중에는 로딩 모양으로 바꾸지 않고, 실패해도 보던 내용을 오류로 덮지 않는다.
///
/// 처음에는 캐시로 빠르게 채운 뒤 서버에서 한 번 더 읽는다. 승인 상태처럼 서버에서만
/// 바뀌는 값이 캐시 유지 시간 동안 옛 값으로 보이지 않게 하기 위해서다.
mixin SectionContentLoader<D extends Object, T extends StatefulWidget>
    on RefreshableSection<T> {
  final CancelToken _cancelToken = CancelToken();
  int _latestStarted = 0;
  int _latestApplied = 0;

  /// 마지막으로 성공한 조회 결과. 아직 없으면 null.
  D? content;

  /// 보여줄 내용이 없을 때의 조회 실패. 내용이 있으면 항상 null.
  Object? loadError;

  bool get isFirstLoading => content == null && loadError == null;

  Future<D> fetchContent();

  @override
  void initState() {
    super.initState();
    unawaited(_loadInitial());
  }

  Future<void> _loadInitial() async {
    try {
      await _load(fetchContent);
      if (mounted) await refreshSection();
    } catch (_) {
      // _load가 기록하고 화면 상태에 반영했다
    }
  }

  @override
  Future<void> refreshSection() =>
      _load(() => withForcedRefresh(fetchContent));

  /// 오류 화면의 재시도 버튼용 — 로딩 모양으로 되돌린 뒤 다시 읽는다.
  Future<void> retry() async {
    setState(() => loadError = null);
    try {
      await refreshSection();
    } catch (_) {
      // _load가 기록하고 화면 상태에 반영했다
    }
  }

  /// 겹쳐 호출되면 먼저 온 성공은 그대로 반영하고, 더 나중에 시작한 조회가 이미
  /// 반영된 뒤에 도착한 결과만 버린다. 뒤에 시작한 조회는 실패할 수도 있다.
  Future<void> _load(Future<D> Function() fetch) async {
    final request = ++_latestStarted;
    bool isOutdated() => !mounted || request < _latestApplied;
    try {
      final next = await withCancelScope(_cancelToken, fetch);
      if (isOutdated()) return;
      _latestApplied = request;
      setState(() {
        content = next;
        loadError = null;
      });
    } catch (e) {
      if (isOutdated()) return;
      debugPrint('[$T] 섹션 로드 실패: $e');
      // 더 나중에 시작한 조회가 진행 중이면 오류 화면은 그 결과를 보고 정한다
      if (content == null && request == _latestStarted) {
        setState(() => loadError = e);
      }
      rethrow;
    }
  }

  @override
  void dispose() {
    if (!_cancelToken.isCancelled) _cancelToken.cancel('widget disposed');
    super.dispose();
  }
}
