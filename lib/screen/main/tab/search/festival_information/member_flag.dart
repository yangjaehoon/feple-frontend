/// 좋아요·참석처럼 계정마다 다른 on/off 값 하나와 그 조회 상태.
///
/// 서버의 토글 API는 "지금 값의 반대로" 바꾸므로, 값을 모르는 채로(게스트로 연 화면,
/// 조회 실패, 조회 중) 요청하면 이미 켜 둔 것을 꺼 버린다. 토글하기 전에
/// [ensureLoaded]로 실제 값을 확인한다.
class MemberFlag {
  MemberFlag(this._fetch);

  final Future<bool> Function() _fetch;

  bool _value = false;
  bool _loaded = false;
  Future<void>? _loading;

  // 값이 바뀌면 올린다 — 그 전에 출발한 조회의 응답은 이미 낡았으므로 버린다.
  int _revision = 0;

  bool get value => _value;

  /// 사용자의 토글로 값을 바꾼다.
  void set(bool value) {
    _value = value;
    discardPendingLoad();
  }

  /// 진행 중인 조회의 결과를 버린다.
  void discardPendingLoad() {
    _revision++;
    _loading = null;
  }

  /// 계정이 바뀌었을 때 — 다시 조회하기 전까지 값을 모르는 상태로 돌린다.
  void reset() {
    set(false);
    _loaded = false;
  }

  Future<void> load() {
    late final Future<void> loading;
    loading = _load().whenComplete(() {
      if (identical(_loading, loading)) _loading = null;
    });
    return _loading = loading;
  }

  Future<void> _load() async {
    final revision = _revision;
    final fetched = await _fetch();
    if (revision != _revision) return;
    _value = fetched;
    _loaded = true;
  }

  /// 실제 값을 알고 있으면 true. 모르면 조회하고(진행 중인 조회가 있으면 함께 기다린다),
  /// 끝내 알아내지 못하면 false.
  Future<bool> ensureLoaded() async {
    if (_loaded) return true;
    try {
      await (_loading ?? load());
    } catch (_) {
      return false;
    }
    return _loaded;
  }
}
