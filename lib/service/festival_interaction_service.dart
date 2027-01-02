import 'package:dio/dio.dart' show Options;
import 'package:feple/common/util/response_parsing.dart';
import 'package:feple/network/api_cache_store.dart';
import 'package:feple/network/dio_client.dart';

class FestivalInteractionService {
  Future<bool> isLiked(int festivalId) =>
      _fetchBool('/festivals/$festivalId/liked');

  Future<void> toggleLike(int festivalId) =>
      DioClient.dio.post('/festivals/$festivalId/like');

  /// 찜한 상태로 만든다. 서버에는 상태를 뒤집는 요청([toggleLike])만 있어, 이미
  /// 찜했는지 먼저 확인하지 않으면 찜이 취소된다. 저장된 옛 응답을 믿어도 마찬가지라
  /// 확인은 캐시 없이 한다.
  Future<void> like(int festivalId) async {
    final alreadyLiked = await _fetchBool(
      '/festivals/$festivalId/liked',
      options: Options(extra: const {skipCacheExtraKey: true}),
    );
    if (!alreadyLiked) await toggleLike(festivalId);
  }

  Future<bool> isAttending(int festivalId) =>
      _fetchBool('/festivals/$festivalId/attending');

  Future<void> toggleAttending(int festivalId) =>
      DioClient.dio.post('/festivals/$festivalId/attending');

  Future<bool> _fetchBool(String endpoint, {Options? options}) async {
    final response = await DioClient.dio.get(endpoint, options: options);
    return parseBoolBody(response.data);
  }
}
