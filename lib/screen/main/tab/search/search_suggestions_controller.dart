import 'package:dio/dio.dart' show CancelToken;
import 'package:feple/common/constant/app_dimensions.dart';
import 'package:feple/common/util/debouncer.dart';
import 'package:feple/common/util/request_scope.dart';
import 'package:feple/service/search_service.dart';
import 'package:flutter/foundation.dart';

/// 입력이 잠시 멈추면 자동완성을 조회해 [value]에 담는다.
/// 키 입력마다 바뀌는 값이라 화면 전체가 아니라 본문만 이 Listenable을 구독한다.
class SearchSuggestionsController extends ValueNotifier<List<SearchSuggestion>> {
  SearchSuggestionsController(this._searchService) : super(const []);

  final SearchService _searchService;
  final _debounce = Debouncer(AppDimens.debounceSearch);

  // 응답이 늦게 도착했을 때 이미 지나간 키워드로 최신 결과를 덮어쓰지 않도록 가드
  // (mock 기반 위젯 테스트처럼 취소를 존중하지 않는 경로에서도 동작)
  int _requestId = 0;
  // 새 요청이 이전 요청을 대체할 때 진행 중이던 실제 네트워크 요청을 중단한다.
  CancelToken _token = CancelToken();

  void schedule(String keyword) => _debounce.run(() => _fetch(keyword));

  /// 예약·진행 중인 조회를 멈춘다. 보이는 목록은 그대로 둔다.
  void cancel() {
    _debounce.cancel();
    _token.cancel();
    _requestId++;
  }

  void clear() {
    cancel();
    value = const [];
  }

  Future<void> _fetch(String keyword) async {
    final requestId = ++_requestId;
    _token.cancel();
    final token = _token = CancelToken();
    try {
      final results = await withCancelScope(
        token,
        () => _searchService.suggestions(keyword),
      );
      if (requestId == _requestId) value = results;
    } catch (e) {
      if (isRequestCancelled(e)) return;
      debugPrint('[Search] 자동완성 로드 실패: $e');
    }
  }

  @override
  void dispose() {
    cancel();
    super.dispose();
  }
}
