import 'package:feple/common/common.dart';
import 'package:feple/provider/user_provider.dart';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

// 등록 요청 동시 실행 상한. 선택분을 전부 병렬로 쏘면 같은 유저의 다중 INSERT가
// 서버에서 겹쳐 MySQL 갭 락 데드락이 나므로 소수로 제한한다. 순수 순차보다 다수
// 선택 시 지연이 작고, 첫 실패 후엔 다음 묶음을 시작하지 않아 서버 장애 시 대기
// 시간도 짧다. (백엔드도 갭 락 회피가 적용돼 있어 3 동시는 안전하다.)
const _submitConcurrency = 3;

/// 아티스트/페스티벌 선택 화면이 함께 쓰는 선택·등록 상태.
/// 이미 팔로우·찜한 항목은 [addedIds]에 담아 다시 고르지 못하게 한다.
mixin PickSubmission<T extends StatefulWidget> on State<T> {
  final Set<int> selectedIds = {};
  Set<int> addedIds = const {};
  bool isSubmitting = false;
  // 앞선 시도에서 일부만 성공했어도 완료 시점에 알려야 하므로 시도 사이에 유지한다.
  bool _hasAdded = false;

  Future<Set<int>> fetchAddedIds(int userId);

  /// 항목 하나를 등록한다. 재시도로 다시 불려도 등록이 취소되지 않아야 한다.
  Future<void> addItem(int id);

  /// 새로 등록된 항목이 있음을 다른 화면에 알린다.
  void notifyAdded();

  String get addFailedMessageKey;

  Future<void> completePick(bool hasAdded);

  @override
  void initState() {
    super.initState();
    unawaited(loadAddedIds());
  }

  /// 표시용이라 실패해도 선택은 막지 않는다 — 중복 등록은 [addItem]이 안전하게 처리한다.
  Future<void> loadAddedIds() async {
    final userId = context.read<UserProvider>().currentUserId;
    if (userId == null) return;
    try {
      final ids = await fetchAddedIds(userId);
      if (mounted) setState(() => _markAdded(ids));
    } catch (e) {
      debugPrint('[PickSubmission] 등록된 항목 조회 실패: $e');
    }
  }

  void _markAdded(Set<int> ids) {
    addedIds = {...addedIds, ...ids};
    selectedIds.removeAll(ids);
  }

  /// 카드의 탭 콜백. 이미 등록했거나 등록 중이면 null이라 선택을 바꿀 수 없다.
  VoidCallback? toggleCallbackFor(int id) {
    if (isSubmitting || addedIds.contains(id)) return null;
    return () => setState(() {
          if (!selectedIds.remove(id)) selectedIds.add(id);
        });
  }

  Future<void> submit() async {
    if (isSubmitting) return;
    setState(() => isSubmitting = true);
    final result = await _addAll(selectedIds.toList());
    if (result.added.isNotEmpty) {
      _hasAdded = true;
      notifyAdded();
    }
    if (!mounted) return;
    setState(() => _markAdded(result.added));
    if (result.hasFailure) {
      setState(() => isSubmitting = false);
      context.showErrorSnackbar(addFailedMessageKey.tr());
      return;
    }
    try {
      await completePick(_hasAdded);
    } catch (e) {
      debugPrint('[PickSubmission] 완료 처리 실패: $e');
      if (mounted) setState(() => isSubmitting = false);
    }
  }

  /// [_submitConcurrency]개씩 묶어 등록하고 성공한 id를 돌려준다. 실패하거나 화면이
  /// 닫히면 다음 묶음은 시작하지 않는다 — 나머지는 재시도로 커버된다.
  Future<({Set<int> added, bool hasFailure})> _addAll(List<int> targets) async {
    final added = <int>{};
    var hasFailure = false;
    for (var i = 0;
        i < targets.length && !hasFailure && mounted;
        i += _submitConcurrency) {
      final chunk = targets.skip(i).take(_submitConcurrency);
      await Future.wait(chunk.map((id) async {
        try {
          await addItem(id);
          added.add(id);
        } catch (e) {
          hasFailure = true;
          debugPrint('[PickSubmission] 등록 실패 ($id): $e');
        }
      }));
    }
    return (added: added, hasFailure: hasFailure);
  }
}
