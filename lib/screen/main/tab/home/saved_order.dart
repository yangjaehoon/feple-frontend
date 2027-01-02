import 'package:feple/common/data/preference/item/preference_item.dart';
import 'package:feple/model/order_utils.dart';
import 'package:flutter/foundation.dart';

/// 사용자가 정한 목록 순서를 기기에 저장하고 목록에 적용한다.
class SavedOrder<T> {
  SavedOrder(this._idOf, {List<T> Function(List<T> ordered)? regroup})
      : _regroup = regroup;

  final int Function(T) _idOf;

  /// 저장된 순서를 적용한 뒤 한 번 더 묶을 때 쓴다.
  final List<T> Function(List<T> ordered)? _regroup;

  List<int> ids = [];

  // 목록과 순서의 레퍼런스가 그대로면 다시 계산하지 않는다 — 게시판 섹션이 두 목록의
  // 변경을 모두 구독해, 한쪽만 바뀌어도 양쪽 [arrange]가 다시 불린다.
  List<T>? _source;
  List<int>? _appliedIds;
  List<T>? _result;

  List<T>? arrange(List<T>? source) {
    if (source == null) return null;
    if (identical(_source, source) && identical(_appliedIds, ids)) {
      return _result;
    }
    _source = source;
    _appliedIds = ids;
    final ordered = reorderById(source, ids, _idOf);
    return _result = _regroup?.call(ordered) ?? ordered;
  }

  void load(String key) {
    // 저장값이 손상됐을 수 있으므로 파싱 불가 항목은 조용히 스킵 —
    // int.parse는 던져서 홈 로드 전체(네트워크 로드 포함)를 실패시킴
    ids = StringListPreferenceItem(key, const [])
        .get()
        .map(int.tryParse)
        .whereType<int>()
        .toList();
  }

  Future<void> persist(String key) async {
    try {
      await StringListPreferenceItem(key, const [])
          .set(ids.map((id) => id.toString()).toList());
    } catch (e) {
      // 화면에 반영된 순서는 이미 유효하므로 재로드 전까지는 문제없음 —
      // 다음 실행 시 순서가 저장 전으로 되돌아갈 수 있음을 로그로만 남김
      debugPrint('order persist error ($key): $e');
    }
  }
}
