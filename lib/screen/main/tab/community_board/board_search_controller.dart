import 'package:feple/common/constant/app_dimensions.dart';
import 'package:feple/common/safe_change_notifier.dart';
import 'package:feple/common/util/debouncer.dart';
import 'package:feple/common/util/forced_refresh.dart';
import 'package:feple/model/post_model.dart';
import 'package:feple/service/post_service.dart';
import 'package:flutter/foundation.dart';

/// 게시판 검색바의 디바운스·race-guard·결과 상태를 담당.
/// [CommunityPost] 위젯 State에 직접 있던 검색 로직을 분리했다.
class BoardSearchController extends SafeChangeNotifier {
  final PostService postService;
  final String boardType;

  BoardSearchController({required this.postService, required this.boardType});

  bool _isSearching = false;
  List<Post>? _results;
  Object? _error;
  String _keyword = '';
  final _debounce = Debouncer(AppDimens.debounceSearch);
  // 응답이 늦게 도착했을 때 이미 지나간 키워드로 최신 결과를 덮어쓰지 않도록 가드
  // (submit이 디바운스를 우회해 즉시 호출되면서 이전 요청과 겹칠 수 있음)
  int _requestId = 0;

  bool get isSearching => _isSearching;
  List<Post>? get results => _results;

  /// 마지막 검색이 실패했으면 그 오류
  Object? get error => _error;

  /// 검색어가 입력된 상태(빈 문자열로 초기화되지 않은 상태)인지
  bool get isActive => _results != null;

  void schedule(String keyword) {
    // 디바운스 중에 재시도·새로고침해도 방금 입력한 검색어로 찾도록 먼저 기억한다
    _keyword = keyword.trim();
    _debounce.run(() => search(keyword));
  }

  Future<void> search(String keyword) async {
    _debounce.cancel();
    final requestId = ++_requestId;
    _keyword = keyword.trim();
    _error = null;
    if (_keyword.isEmpty) {
      // 검색 중(_isSearching=true)에 키보드로 검색어를 전부 지우면 여기로 들어온다.
      // 이 플래그를 내리지 않으면 목록이 스켈레톤에 갇힌 채 복구되지 않는다
      // (앞선 요청이 도착해도 requestId가 달라 무시되므로).
      _results = null;
      _isSearching = false;
      safeNotify();
      return;
    }
    _isSearching = true;
    safeNotify();
    try {
      final results = await postService.searchInBoard(_keyword, boardType);
      if (requestId != _requestId) return;
      _results = results;
      _isSearching = false;
      safeNotify();
    } catch (e) {
      debugPrint('[BoardSearchController] 검색 실패: $e');
      if (requestId != _requestId) return;
      // 이전 검색어의 결과를 남기면 지금 검색어의 결과처럼 보인다
      _results = null;
      _error = e;
      _isSearching = false;
      safeNotify();
    }
  }

  Future<void> retry() => search(_keyword);

  /// 보고 있는 결과를 조용히 최신화한다(글이 바뀌거나 상세에서 돌아온 뒤).
  /// 실패하면 기존 결과를 유지하고 false를 돌려준다.
  Future<bool> refresh() async {
    if (_isSearching) {
      // 진행 중인 응답은 글이 바뀌기 전 상태일 수 있어 다시 검색한다
      await search(_keyword);
      return true;
    }
    if (_results == null || _keyword.isEmpty) return true;
    final requestId = ++_requestId;
    try {
      final results = await withForcedRefresh(
        () => postService.searchInBoard(_keyword, boardType),
      );
      if (requestId != _requestId) return true;
      _results = results;
      safeNotify();
      return true;
    } catch (e) {
      debugPrint('[BoardSearchController] 결과 갱신 실패: $e');
      return requestId != _requestId;
    }
  }

  void clear() {
    _debounce.cancel();
    _requestId++; // 진행 중인 검색이 늦게 끝나 지운 결과를 되살리지 않도록
    _keyword = '';
    _error = null;
    _results = null;
    _isSearching = false;
    safeNotify();
  }

  @override
  void dispose() {
    _debounce.dispose();
    super.dispose();
  }
}
