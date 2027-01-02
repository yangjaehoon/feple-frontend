/// 겹친 조회 중 가장 최근에 출발한 응답이 남도록 하는 목록.
/// 나중 조회가 실패하면 먼저 출발한 응답이라도 반영한다.
class LatestList<T> {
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
